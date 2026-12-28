import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

import 'remote.dart';

typedef Json = Map<String, dynamic>;

String textField(Json row, String key, [String otherwise = '']) {
  final value = row[key] ?? otherwise;
  if (value is! String ||
      value.length > 4096 ||
      value.contains(RegExp(r'[\x00\r\n]')))
    throw const FormatException('字段错误');
  return value.trim();
}

Uri webUri(String url, {bool external = false}) {
  final u = Uri.parse(url);
  final ip = InternetAddress.tryParse(u.host);
  final private =
      ip != null &&
      (ip.isLoopback ||
          (ip.type == InternetAddressType.IPv4 &&
              (ip.rawAddress[0] == 10 ||
                  (ip.rawAddress[0] == 172 &&
                      ip.rawAddress[1] >= 16 &&
                      ip.rawAddress[1] <= 31) ||
                  (ip.rawAddress[0] == 192 && ip.rawAddress[1] == 168))));
  if (u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasFragment ||
      (u.scheme != 'https' && !(u.scheme == 'http' && private && !external))) {
    throw const FormatException('请使用 HTTPS 或内网 IP 地址');
  }
  return u;
}

class FeedError implements Exception {
  const FeedError(this.message);
  final String message;
}

Future<String> fetch(Uri uri, {int limit = 4194304}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final request = await client.getUrl(webUri(uri.toString()));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode == 401 || response.statusCode == 403)
      throw const FeedError('没有访问权限，请重新授权');
    if (response.statusCode != 200) throw const FeedError('来源响应异常，请检查地址');
    return await bytesLimited(
      response,
      limit,
    ).timeout(const Duration(seconds: 20));
  } finally {
    client.close(force: true);
  }
}

class Programme {
  const Programme(this.start, this.end, this.title);
  final DateTime start, end;
  final String title;
  String get time => '${beijing(start)} – ${beijing(end)}';
}

String beijing(DateTime time) {
  final t = time.toUtc().add(const Duration(hours: 8));
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

DateTime? xmlTime(String? input) {
  final match = RegExp(r'^(\d{12})(\d\d)?\s*([+-]\d{4}|Z)?$')
      .firstMatch(input?.trim() ?? '');
  if (match == null) return null;
  final stamp = match[1]!;
  return DateTime.tryParse(
    '${stamp.substring(0, 8)}T${stamp.substring(8)}${match[2] ?? '00'}${match[3] ?? '+0800'}',
  )?.toUtc();
}

Map<String, List<Programme>> parseGuide(String xml) {
  if (xml.toLowerCase().contains('<!entity')) throw const FormatException();
  final guide = <String, List<Programme>>{};
  for (final item in XmlDocument.parse(xml).findAllElements('programme')) {
    final start = xmlTime(item.getAttribute('start'));
    final end = xmlTime(item.getAttribute('stop'));
    final channel = item.getAttribute('channel');
    final title = item.getElement('title')?.innerText.trim();
    if (start == null ||
        end == null ||
        !end.isAfter(start) ||
        channel == null ||
        title == null ||
        title.isEmpty)
      continue;
    (guide[channel] ??= []).add(Programme(start, end, title));
  }
  for (final list in guide.values) {
    list.sort((a, b) => a.start.compareTo(b.start));
  }
  return guide;
}

class Station {
  Station(this.id, this.name, this.group);
  final String id, name, group;
  final lines = <Uri>[];
  List<Programme> programmes = [];
  Programme? now(DateTime t) => programmes
      .where((p) => !p.start.isAfter(t) && p.end.isAfter(t))
      .firstOrNull;
  Programme? next(DateTime t) =>
      programmes.where((p) => p.start.isAfter(t)).firstOrNull;
  bool matches(String q) {
    String normal(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\-套]'), '')
        .replaceAll('央视', 'cctv')
        .replaceFirstMapped(
          RegExp('cctv([一二三四五六七八九])\$'),
          (m) => 'cctv${'一二三四五六七八九'.indexOf(m[1]!) + 1}',
        );
    return normal('$name $group').contains(normal(q)) ||
        normal(id).contains(normal(q));
  }
}

List<Station> parsePlaylist(String playlist, {Uri? base}) {
  final channels = <String, Station>{};
  String? title;
  String id = '', group = '';
  for (final raw in const LineSplitter().convert(playlist)) {
    final line = raw.trim();
    if (line.startsWith('#EXTINF:')) {
      String attr(String key) =>
          RegExp('$key="([^"]*)"').firstMatch(line)?[1] ?? '';
      id = attr('tvg-id');
      group = attr('group-title');
      title = line.contains(',')
          ? line.substring(line.lastIndexOf(',') + 1).trim()
          : attr('tvg-name');
    } else if (line.isNotEmpty &&
        !line.startsWith('#') &&
        title != null &&
        title.isNotEmpty) {
      final key = id.isEmpty ? title : id;
      final channel = channels.putIfAbsent(
        key,
        () => Station(key, title!, group),
      );
      final url = webUri(base?.resolve(line).toString() ?? line);
      if (!channel.lines.contains(url)) channel.lines.add(url);
      title = null;
    }
  }
  if (channels.isEmpty) throw const FormatException('没有可用的 M3U 频道');
  return channels.values.toList();
}

class Lineup {
  Lineup(this.channels, this.index);
  final List<Station> channels;
  int index;
  int? previous;
  int line = 0;
  Station get current => channels[index];
  Uri get uri => current.lines[line];
  void select(int i) {
    final target = i % channels.length;
    if (index == target) return;
    previous = index;
    index = target;
    line = 0;
  }

  bool backup() {
    if (line + 1 >= current.lines.length) return false;
    line++;
    return true;
  }
}

class Site {
  const Site(this.name, this.endpoint);
  final String name;
  final Uri endpoint;
  Future<List<Json>> search(String q) async {
    final data = jsonDecode(
      await fetch(
        endpoint.replace(
          queryParameters: {...endpoint.queryParameters, 'q': q},
        ),
      ),
    );
    return (data['items'] as List).take(100).cast<Json>().toList();
  }
}

class FeedConfig {
  const FeedConfig({
    this.sites = const [],
    this.playlist,
    this.guide,
    this.subtitles,
    this.library = const [],
  });
  final List<Site> sites;
  final Uri? playlist, guide, subtitles;
  final List<Json> library;
  factory FeedConfig.parse(String json) {
    final data = jsonDecode(json) as Json;
    Uri? endpoint(String key) =>
        data[key] == null ? null : webUri(textField(data, key));
    final sites = <Site>[];
    for (final row in (data['sites'] ?? []) as List) {
      final name = textField(row, 'name');
      if (name.isEmpty ||
          sites.any((s) => s.name == name) ||
          sites.length >= 10)
        throw const FormatException('请检查站点名称和数量');
      sites.add(Site(name, webUri(textField(row, 'endpoint'))));
    }
    final cfg = FeedConfig(
      sites: sites,
      playlist: endpoint('m3u'),
      guide: endpoint('xmltv'),
      subtitles: endpoint('subtitles'),
      library: ((data['library'] ?? []) as List).cast<Json>(),
    );
    if (cfg.library.isEmpty &&
        cfg.sites.isEmpty &&
        cfg.playlist == null &&
        cfg.subtitles == null)
      throw const FormatException('空配置');
    return cfg;
  }
}

enum Access {
  play('可播放'),
  login('需登录'),
  vip('会员限定'),
  external('打开平台'),
  preview('预告或解说'),
  clue('仅线索');

  const Access(this.label);
  final String label;
}

class Caption {
  Caption(this.name, this.load, {this.reason = '', this.language = ''});
  final String name, reason, language;
  final Future<String> Function() load;
  int get rank => subtitleRank('$language $name');
}

int subtitleRank(String name) {
  final s = name.toLowerCase();
  if (RegExp('双语|中英|英中|bilingual|chs[&.+_-]?eng?|zh[&.+_-]?en').hasMatch(s))
    return 0;
  if (RegExp('繁|cht|hant|zh[-_]?(tw|hk)').hasMatch(s)) return 2;
  if (RegExp('简|中文|汉语|chs|hans|chinese|chi|zho|zh').hasMatch(s)) return 1;
  return 3;
}

Future<List<Caption>> searchCaptions(
  Uri service,
  String title,
  String year,
  int season,
  int episode,
) async {
  if (title.isEmpty || title.contains(RegExp(r'[/\\\x00\r\n]')))
    throw const FormatException();
  final query = {
    'title': title,
    'year': year,
    'season': '$season',
    'episode': '$episode',
  };
  final result = jsonDecode(
    await fetch(
      service.replace(queryParameters: {...service.queryParameters, ...query}),
    ),
  );
  final captions = <Caption>[];
  for (final row in (result['items'] as List).take(50).cast<Json>()) {
    if ((row['season'] ?? 0) != season || (row['episode'] ?? 0) != episode)
      continue;
    final url = webUri(textField(row, 'url'));
    final source = textField(row, 'source', service.host);
    final version = textField(row, 'version', '未知版本');
    final language = textField(row, 'language', '未知语言');
    final reason = textField(row, 'reason', '需手选确认');
    captions.add(
      Caption(
        textField(row, 'name'),
        () => fetch(url),
        language: language,
        reason: '$source · $language · $version · $reason',
      ),
    );
  }
  return captions..sort((a, b) => a.rank.compareTo(b.rank));
}
