import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:songguo/src/library/assistant.dart';
import 'package:songguo/src/library/feeds.dart';
import 'package:songguo/src/library/index.dart';

/// Exercise the opt-in fixture with actual requests, bypassing the widget
/// binding's synthetic HTTP 400. All addresses come from DemoFeed on loopback.
class _Loopback extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (uri) {
          if (uri.host != '127.0.0.1') throw StateError('Unexpected endpoint');
          return 'DIRECT';
        };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled test feed, two sites, season ambiguity, denial, captions and teardown', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final lib = Library();
      final results = Results(lib);
      try {
        await lib.startDemo();
        expect(lib.local, hasLength(17));
        expect(lib.stations, hasLength(6));
        expect(
          lib.stations.where((s) => s.matches('央视五套')).single.name,
          contains('CCTV-5'),
        );
        for (final channel in lib.stations) {
          expect(channel.lines, hasLength(2));
          expect(channel.now(DateTime.now())?.title, '测试节目 2');
          expect(channel.next(DateTime.now())?.title, '测试节目 3');
        }
        final agent = Assistant();
        results.search(agent.submit('找海岸来信', lib.local).term);
        expect(results.items, hasLength(9));
        for (var i = 0; i < 300 && results.pending.isNotEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(results.pending, isEmpty);
        expect(results.failures, isEmpty);
        expect(results.items, hasLength(11));
        final first = results.items.singleWhere((e) => e.source == '测试站甲');
        final second = results.items.singleWhere((e) => e.source == '测试站乙');
        expect(first.open, isNotNull);
        expect(second.access, Access.vip);
        expect(second.open, isNull);
        var rows = results.items;
        for (final phrase in ['电视剧那个', '第二集', '第二个']) {
          final cmd = agent.submit(phrase, rows, visible: groupRows(rows));
          expect(cmd.intent, AgentIntent.refine);
          rows = cmd.rows;
        }
        expect(rows.map((e) => e.label.edition), ['高清', '导演剪辑版']);
        expect(
          rows.every((e) => e.label.episode == 2 && e.label.season == 2),
          isTrue,
        );
        expect(agent.submit('别播放', rows).intent, AgentIntent.cancel);
        expect(agent.submit('播放', rows).intent, AgentIntent.refine);
        final play = agent.submit('播放第二个', rows);
        expect(play.intent, AgentIntent.play);
        final source = await play.rows.single.open!();
        final service = source.subtitleService!;
        expect(await searchCaptions(service, '未收录', '', 0, 0), isEmpty);
        final captions = await searchCaptions(service, '海岸来信', '2025', 2, 2);
        expect(captions.single.reason, contains('简体中文'));
        expect(await captions.single.load(), contains('Songguo subtitle test'));
        await source.release();
        lib.clear();
        expect(lib.local, isEmpty);
        expect(lib.demo, isFalse);
        await expectLater(fetch(service), throwsA(isA<SocketException>()));
      } finally {
        results.dispose();
        lib.dispose();
      }
    }, _Loopback());
  });

  test('bad guide leaves a live channel, invalid replacement preserves it', () async {
    final lib = Library();
    const list =
        '#EXTM3U\n#EXTINF:-1 tvg-id="1",测试卫视\nhttps://test.example.invalid/live.m3u8';
    await lib.apply(const FeedConfig(), playlist: list, xml: '<invalid');
    expect(lib.guideError, isNotNull);
    expect(lib.local.single.open, isNotNull);
    await expectLater(
      lib.apply(const FeedConfig(), playlist: 'invalid'),
      throwsFormatException,
    );
    expect(lib.stations.single.name, '测试卫视');
    lib.dispose();
  });

  test('published configuration, access examples, M3U and XMLTV agree with the client', () async {
    final doc = await File('docs/sources.md').readAsString();
    List<String> samples(String lang) =>
        RegExp('```$lang\\n([\\s\\S]+?)\\n```')
            .allMatches(doc)
            .map((m) => m[1]!)
            .toList();
    final json = samples('json');
    final cfg = FeedConfig.parse(json.first);
    expect(cfg.sites, hasLength(2));
    final lib = Library();
    await lib.apply(
      cfg,
      playlist: samples('m3u').single,
      xml: samples('xml').single,
    );
    expect(lib.imported.single.label.episode, 1);
    expect(lib.imported.single.open, isNotNull);
    expect(lib.stations.single.lines, hasLength(2));
    expect(lib.stations.single.programmes.single.time, '23:45 – 00:15');
    for (final row in jsonDecode(json[1])['items']) {
      expect(feedEntry(row, 'A', null).open, isNull);
    }
    expect(jsonDecode(json.last)['items'].single['season'], 2);
    lib.dispose();
  });
}
