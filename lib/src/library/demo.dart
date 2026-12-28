import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'feeds.dart';
import 'remote.dart';

/// An opt-in local fixture. The only media is the bundled silent S0 clip.
class DemoFeed {
  DemoFeed._(this.server, this.clip);
  final HttpServer server;
  final Uint8List clip;
  String get base => 'http://127.0.0.1:${server.port}';

  static Future<DemoFeed> start() async {
    final bytes = await rootBundle.load('assets/samples/sg-smoke.mp4');
    final feed = DemoFeed._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    feed.server.listen(feed._handle);
    return feed;
  }

  Future<void> close() async {
    await server.close(force: true);
  }

  Json _video(
    String id,
    String title, {
    int season = 0,
    int episode = 0,
    String version = '测试版',
  }) => {
    'id': id,
    'title': title,
    'year': '2025',
    'episode': episode,
    'season': season,
    'version': version,
    'url': '$base/s0.mp4',
    'authorized': true,
    'access': 'play',
    'source': '演示片库',
    if (title == '海岸来信') 'aliases': ['海边来信'],
    if (episode == 1)
      'captions': [
        {'name': '中英双语.srt', 'url': '$base/fixture.srt'},
      ],
  };
  FeedConfig get config => FeedConfig.parse(
    jsonEncode({
      'sites': [
        {'name': '测试站甲', 'endpoint': '$base/a'},
        {'name': '测试站乙', 'endpoint': '$base/b'},
      ],
      'subtitles': '$base/subtitles',
      'm3u': '$base/list',
      'xmltv': '$base/guide',
      'library': [
        _video('movie', '海岸来信'),
        for (final s in [1, 2])
          for (final e in [1, 2])
            for (final edition in ['高清', '导演剪辑版'])
              _video(
                's${s}e$e$edition',
                '海岸来信',
                season: s,
                episode: e,
                version: edition,
              ),
        _video('stars', '星海以外'),
        _video('snow', '雪线之上'),
      ],
    }),
  );
  static const names = ['CCTV-1', 'CCTV-5', 'CCTV-8', '湖南卫视', '浙江卫视', '东方卫视'];
  String _schedule() {
    final now = DateTime.now().toUtc();
    String stamp(int delta) =>
        now
            .add(Duration(hours: delta))
            .toIso8601String()
            .substring(0, 19)
            .replaceAll(RegExp('[^0-9]'), '') +
        ' +0000';
    return '<tv>${[
      for (final (id, _) in names.indexed)
        for (final i in [0, 1, 2]) '<programme channel="$id" start="${stamp(i - 1)}" stop="${stamp(i)}"><title>测试节目 ${i + 1}</title></programme>',
    ].join()}</tv>';
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final params = req.uri.queryParameters;
      switch (req.uri.path) {
        case '/s0.mp4':
          final range = byteRange(req.headers.value('range'), clip.length);
          if (range == null) {
            res.statusCode = 416;
            return;
          }
          final (a, b) = range;
          res.headers.set('Accept-Ranges', 'bytes');
          res.headers.contentType = ContentType('video', 'mp4');
          if (req.headers.value('range') != null) {
            res.statusCode = 206;
            res.headers.set(
              'Content-Range',
              'bytes $a-${b - 1}/${clip.length}',
            );
          }
          res.contentLength = b - a;
          if (req.method == 'GET') res.add(Uint8List.sublistView(clip, a, b));
        case '/list':
          res.add(
            utf8.encode(
              '#EXTM3U\n${[for (final (id, name) in names.indexed) '#EXTINF:-1 tvg-id="$id" group-title="模拟频道",测试 · $name\n$base/s0.mp4?ch=$id\n#EXTINF:-1 tvg-id="$id",测试 · $name\n$base/s0.mp4?backup=$id'].join('\n')}',
            ),
          );
        case '/guide':
          res.add(utf8.encode(_schedule()));
        case '/fixture.srt':
          res.add(
            utf8.encode(
              '1\n00:00:00,050 --> 00:00:11,900\n松果字幕测试\nSongguo subtitle test\n\n',
            ),
          );
        case '/subtitles':
          res.add(
            utf8.encode(
              jsonEncode({
                'items': [
                  if (params['title'] == '海岸来信')
                    {
                      'name': '测试简体.srt',
                      'language': '简体中文',
                      'source': '模拟字幕服务',
                      'version': 'S0',
                      'reason': '片名与集号匹配',
                      'episode': int.parse(params['episode']!),
                      'season': int.parse(params['season']!),
                      'url': '$base/fixture.srt',
                    },
                ],
              }),
            ),
          );
        case '/a':
        case '/b':
          final first = req.uri.path == '/a';
          final q = params['q'] ?? '';
          if (!first)
            await Future<void>.delayed(const Duration(milliseconds: 360));
          final titles = ['海岸来信', '星海以外', '雪线之上'];
          res.add(
            utf8.encode(
              jsonEncode({
                'items': [
                  for (final (i, name) in titles.indexed)
                    if (name.contains(q))
                      {
                        ..._video('online-$i', name),
                        'access': first
                            ? 'play'
                            : ['vip', 'login', 'preview'][i],
                      },
                ],
              }),
            ),
          );
        default:
          res.statusCode = 404;
      }
    } catch (_) {
      try {
        res.statusCode = 500;
      } catch (_) {}
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }
}
