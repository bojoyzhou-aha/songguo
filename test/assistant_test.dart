import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show Tracks, SubtitleTrack;
import 'package:songguo/src/library/browse.dart';
import 'package:songguo/src/library/feeds.dart';
import 'package:songguo/src/library/index.dart';
import 'package:songguo/src/playback/panels.dart';

Entry sample(int episode, String edition) => feedEntry(
  {
    'title': '海岸来信',
    'year': '2025',
    'episode': episode,
    'version': edition,
    'authorized': true,
    'access': 'play',
    'url': 'https://example.invalid/$episode/$edition',
  },
  '片库',
  null,
);

void main() {
  test('mpv attached captions do not reappear as embedded tracks', () {
    final choices = subtitleChoices(
      Tracks(
        subtitle: [
          const SubtitleTrack('1', '外挂 · 英语.srt', 'en'),
          const SubtitleTrack('2', '中文字幕', 'zh'),
        ],
      ),
      [Caption('英语.srt', () async => '')],
    );
    expect(choices.map((c) => c.title), ['内嵌 · 中文字幕 #2', '外挂 · 英语.srt']);
  });

  testWidgets(
    'TV voice correction, guided selection, cancellation and explicit play',
    (tester) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
      final messenger = tester.binding.defaultBinaryMessenger;
      var permission = false;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'initialize' => permission,
          'locales' => ['zh_CN:普通话'],
          'listen' => true,
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final library = Library()
        ..imported = [
          sample(0, '电影版'),
          sample(1, '高清'),
          sample(2, '高清'),
          sample(2, '导演剪辑版'),
        ];
      addTearDown(library.dispose);
      final played = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: LibraryPage(
            library,
            voice: true,
            play: (_, source) async {
              played.add(source.id!);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> submit(String command) async {
        if (find.byType(AlertDialog).evaluate().isEmpty) {
          await tap(find.byTooltip('松果助手'));
        }
        await tester.enterText(find.byType(TextField).last, command);
        await tester.pumpAndSettle();
        await tap(find.text('确认指令'));
      }

      await tap(find.text('开始说话'));
      expect(find.textContaining('麦克风权限不可用'), findsOneWidget);
      await submit('找海岸来信');
      expect(find.textContaining('电影版'), findsOneWidget);
      await tap(find.byTooltip('松果助手'));
      permission = true;
      await tap(find.text('开始说话'));
      expect(calls, contains('listen'));
      Future<void> recognition(String words, int type) async {
        final result = jsonEncode({
          'alternates': [
            {'recognizedWords': words, 'confidence': 0.9},
          ],
          'resultType': type,
        });
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('textRecognition', result)),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      await recognition('播放', 0);
      await recognition('播放电影那个', 2);
      expect(find.text('播放电影那个'), findsOneWidget);
      expect(played, isEmpty);
      await submit('电视剧那个');
      expect(find.textContaining('电影版'), findsNothing);
      await submit('第二集');
      expect(find.textContaining('导演剪辑版'), findsOneWidget);
      await submit('第二个');
      expect(find.textContaining('高清'), findsNothing);
      await submit('别播放');
      expect(find.textContaining('已取消'), findsOneWidget);
      expect(played, isEmpty);
      await submit('播放');
      expect(played, [library.imported.last.id]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.textContaining('高清'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
