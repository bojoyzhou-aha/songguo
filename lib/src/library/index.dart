import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../playback/source.dart';
import '../rust/api.dart';
import 'demo.dart';
import 'feeds.dart';
import 'remote.dart';

String normalize(String input) =>
    input.trim().toLowerCase().replaceAll(RegExp(r'[\s._·-]+'), '');
bool isMovie(String name) => RegExp(
  r'\.(mp4|mkv|avi|m4v|ts|mov|webm|m2ts|flv)$',
  caseSensitive: false,
).hasMatch(name);
bool isSubtitle(String name) =>
    RegExp(r'\.(srt|vtt|ass|ssa)$', caseSensitive: false).hasMatch(name);

class Entry {
  Entry(
    this.id,
    this.source,
    this.label, {
    this.aliases = const [],
    this.kind = '电影',
    this.open,
    this.access = Access.play,
    this.link,
    this.station,
  });
  final String id, source, kind;
  final FileLabel label;
  final List<String> aliases;
  final Future<PlaybackSource> Function()? open;
  final Access access;
  final Uri? link;
  final Station? station;
  bool get series => label.episode > 0 || kind == '剧集';
  String get type => station != null
      ? '直播'
      : series
      ? '剧集'
      : kind;
  String get group => jsonEncode([normalize(label.title), label.year, type]);
  String get part => series ? '第${label.season}季 第${label.episode}集' : '';
  String get detail => [
    type,
    label.year,
    part,
    label.edition,
    source,
  ].where((s) => s.isNotEmpty).join(' · ');
  bool matches(String term) {
    final text = normalize(
      [label.title, ...aliases, detail, series ? '电视剧' : ''].join(' '),
    );
    return term
        .trim()
        .split(RegExp(r'\s+'))
        .every(
          (word) =>
              text.contains(normalize(word)) ||
              (station?.matches(word) ?? false),
        );
  }
}

Entry feedEntry(Json row, String source, Uri? subtitles) {
  final title = textField(row, 'title');
  if (title.isEmpty) throw const FormatException('片名为空');
  final year = textField(row, 'year');
  final episode = row['episode'] as int? ?? 0;
  final season = row['season'] as int? ?? (episode > 0 ? 1 : 0);
  if (season < 0 || episode < 0) throw const FormatException();
  final label = FileLabel(
    title: title,
    year: year,
    season: season,
    episode: episode,
    edition: textField(row, 'version'),
  );
  final key = textField(row, 'id');
  final id = mediaId(
    jsonEncode([
      source,
      key.isEmpty ? row['url'] ?? row['link'] : key,
      title,
      year,
      season,
      episode,
      label.edition,
    ]),
  );
  var access =
      Access.values.where((a) => a.name == row['access']).firstOrNull ??
      Access.clue;
  final link = row['link'] == null
      ? null
      : webUri(textField(row, 'link'), external: true);
  final allowed =
      access == Access.play && row['authorized'] == true && row['url'] != null;
  if (!allowed && access == Access.play) access = Access.clue;
  final uri = allowed ? webUri(textField(row, 'url')) : null;
  final captions = <Caption>[];
  for (final c in (row['captions'] as List? ?? []).cast<Json>()) {
    if ((c['season'] ?? season) != season ||
        (c['episode'] ?? episode) != episode)
      continue;
    final url = webUri(textField(c, 'url'));
    captions.add(
      Caption(
        textField(c, 'name'),
        () => fetch(url),
        language: textField(c, 'language'),
      ),
    );
  }
  return Entry(
    id,
    source,
    label,
    access: access,
    link: link,
    kind: textField(row, 'kind', '电影'),
    aliases: List<String>.from(row['aliases'] as List? ?? []),
    open: uri == null
        ? null
        : () async => PlaybackSource.video(
            title,
            uri.toString(),
            id: id,
            label: label,
            captions: captions,
            subtitleService: subtitles,
          ),
  );
}

bool adjacent(String video, String sub) {
  if (!isSubtitle(sub)) return false;
  final stem = video.substring(0, video.lastIndexOf('.')).toLowerCase();
  final other = sub.substring(0, sub.lastIndexOf('.')).toLowerCase();
  if (!other.startsWith(stem)) return false;
  final suffix = other.substring(stem.length);
  return RegExp(
    r'^(?:[ ._\-\[\]]+(?:chs|cht|chi|zho|zh|cn|tw|hk|hans|hant|en|eng|chinese|简中|简体|繁中|繁体|中英|双语|forced|default|sdh))*\]?$',
  ).hasMatch(suffix);
}

class SharedFolder {
  SharedFolder(this.share, {this.connect = Remote.connect});
  final Share share;
  final Future<Remote> Function(Share) connect;
  List<Entry> items = [];
  bool offline = false;
  bool scanning = false;
  int revision = 0;
  void cancel() {
    revision++;
    scanning = false;
  }

  Future<void> refresh(Uri? subtitles) async {
    final ticket = ++revision;
    scanning = true;
    Remote? remote;
    final found = <String, Entry>{};
    try {
      remote = await connect(share).timeout(const Duration(seconds: 15));
      final seekable = await remote.canSeek();
      final pending = [share.root];
      final visited = <String>{};
      while (pending.isNotEmpty) {
        if (ticket != revision) return;
        final path = pending.removeLast();
        if (!visited.add(path)) continue;
        if (visited.length > 2048 || found.length > 30000)
          throw const FormatException('请缩小目录范围');
        final files = await remote
            .list(path)
            .timeout(const Duration(seconds: 20));
        pending.addAll(files.where((f) => f.directory).map((f) => f.path));
        final videos = files
            .where((f) => !f.directory && isMovie(f.name) && f.size > 0)
            .toList();
        final sidecars = files
            .where(
              (f) =>
                  !f.directory &&
                  isSubtitle(f.name) &&
                  f.size > 0 &&
                  f.size <= 4194304,
            )
            .toList();
        if (videos.isEmpty) continue;
        final labels = await describeFiles(
          names: videos.map((f) => f.name).toList(),
        );
        for (var i = 0; i < videos.length; i++) {
          final video = videos[i];
          final label = labels[i];
          final id = mediaId(jsonEncode([share.key, video.path, video.size]));
          final captions = <Caption>[
            for (final sub in sidecars)
              if (adjacent(video.name, sub.name))
                Caption(sub.name, () async {
                  final session = await connect(share);
                  try {
                    return await bytesLimited(
                      session.read(sub, 0, sub.size),
                      4194304,
                    );
                  } finally {
                    await session.close();
                  }
                }),
          ];
          found[id] = Entry(
            id,
            '${share.protocol.name.toUpperCase()} · ${share.host}',
            label,
            aliases: [video.name],
            open: () async {
              if (offline || !items.any((item) => item.id == id))
                throw const FeedError('共享已失效，请重新连接');
              final lease = await ReadLease.open(
                video,
                () => connect(share),
                seekable: seekable,
              );
              return PlaybackSource.video(
                label.title,
                lease.uri,
                id: id,
                label: label,
                seekable: seekable,
                captions: captions,
                onClose: lease.close,
                subtitleService: subtitles,
              );
            },
          );
        }
      }
      if (ticket != revision) return;
      items = found.values.toList()
        ..sort((a, b) => a.label.title.compareTo(b.label.title));
      offline = false;
    } catch (_) {
      if (ticket == revision) {
        offline = true;
        items = [];
        rethrow;
      }
    } finally {
      if (ticket == revision) scanning = false;
      try {
        await remote?.close();
      } catch (_) {}
    }
  }
}

class Library extends ChangeNotifier {
  FeedConfig config = const FeedConfig();
  List<Entry> imported = [];
  List<Station> stations = [];
  final folders = <String, SharedFolder>{};
  String? guideError;
  DemoFeed? _demo;
  bool get demo => _demo != null;

  Future<void> startDemo() async {
    final demo = await DemoFeed.start();
    if (_disposed) {
      await demo.close();
      return;
    }
    try {
      await apply(demo.config, fixture: demo);
    } finally {
      if (_demo != demo) await demo.close();
    }
  }

  late final resume = ResumeStore(SharedPreferencesAsync());
  int _load = 0;
  bool _disposed = false;

  List<Entry> get local => [
    ...imported,
    for (final folder in folders.values) ...folder.items,
    for (final (i, c) in stations.indexed)
      Entry(
        'live:${c.id}',
        c.group,
        FileLabel(title: c.name, year: '', season: 0, episode: 0, edition: ''),
        station: c,
        open: () async => PlaybackSource.live(Lineup(stations, i)),
      ),
  ];
  void changed() {
    if (!_disposed) notifyListeners();
  }

  void cancelLoad() {
    _load++;
  }

  Future<void> apply(
    FeedConfig next, {
    String? playlist,
    String? xml,
    DemoFeed? fixture,
  }) async {
    final load = ++_load;
    final entries = next.library
        .map(
          (row) =>
              feedEntry(row, textField(row, 'source', '我的片库'), next.subtitles),
        )
        .toList();
    final text =
        playlist ??
        (next.playlist == null ? null : await fetch(next.playlist!));
    final channels = text == null
        ? <Station>[]
        : parsePlaylist(text, base: next.playlist);
    String? error;
    try {
      final guide =
          xml ??
          (next.guide == null
              ? null
              : await fetch(next.guide!, limit: 16777216));
      if (guide != null) {
        final schedule = parseGuide(guide);
        for (final c in channels) {
          c.programmes = schedule[c.id] ?? [];
        }
      }
    } catch (_) {
      error = '节目单加载失败，可以继续看直播';
    }
    if (_load != load || _disposed) return;
    unawaited(_demo?.close());
    _demo = fixture;
    config = next;
    imported = {for (final e in entries) e.id: e}.values.toList();
    stations = channels;
    guideError = error;
    changed();
  }

  Future<void> scan(SharedFolder folder) async {
    final id = folder.share.key;
    final old = folders[id];
    if (old != null && old != folder) {
      old.cancel();
      old.offline = true;
      old.items = [];
    }
    folders[id] = folder;
    final task = folder.refresh(config.subtitles);
    changed();
    try {
      await task;
    } finally {
      changed();
    }
  }

  void remove(SharedFolder folder) {
    folder.cancel();
    folder.offline = true;
    folder.items = [];
    folders.remove(folder.share.key);
    changed();
  }

  void clear() {
    cancelLoad();
    for (final folder in folders.values.toList()) {
      remove(folder);
    }
    unawaited(_demo?.close());
    _demo = null;
    config = const FeedConfig();
    imported = [];
    stations = [];
    guideError = null;
    changed();
  }

  @override
  void dispose() {
    _disposed = true;
    clear();
    super.dispose();
  }
}

/// Append once per source. A later search or an explicit selection freezes old work.
class Results extends ChangeNotifier {
  Results(this.library);
  final Library library;
  List<Entry> items = [];
  final failures = <Site>{};
  final pending = <Site>{};
  int _epoch = 0;
  String query = '';
  void freeze() {
    _epoch++;
    pending.clear();
    failures.clear();
  }

  void select(List<Entry> rows) {
    freeze();
    items = rows.toList();
    notifyListeners();
  }

  void search(String term, {bool online = true}) {
    freeze();
    query = term.trim();
    items = library.local.where((e) => e.matches(query)).toList();
    notifyListeners();
    if (online && query.isNotEmpty) {
      for (final site in library.config.sites) {
        unawaited(retry(site));
      }
    }
  }

  Future<void> retry(Site site) async {
    if (!pending.add(site)) return;
    final token = _epoch;
    failures.remove(site);
    notifyListeners();
    try {
      final rows = await site.search(query);
      if (token != _epoch) return;
      final next = rows
          .map((row) => feedEntry(row, site.name, library.config.subtitles))
          .toList();
      final seen = items.map((e) => e.id).toSet();
      items = [...items, ...next.where((e) => seen.add(e.id))];
    } catch (_) {
      if (token == _epoch) failures.add(site);
    } finally {
      if (token == _epoch) {
        pending.remove(site);
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    freeze();
    super.dispose();
  }
}
