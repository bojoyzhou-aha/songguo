import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songguo/src/playback/samples.dart';

void main() {
  test('probe only lists top-level local MP4 and MKV files', () {
    expect(
      sampleAssets([
        'assets/samples/demo.MKV',
        'assets/sg3/sg3-icon.png',
        'assets/samples/README.txt',
        'assets/samples/sub/demo.mp4',
        'assets/samples/clip.mp4',
        'https://invalid.example/movie.mp4',
      ]),
      ['assets/samples/clip.mp4', 'assets/samples/demo.MKV'],
    );
  });

  testWidgets('probe opens without a player or microphone', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SamplesPage()));
    await tester.pumpAndSettle();
    expect(find.text('本地样片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  const channel = MethodChannel('songguo/document');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets(
    'cancel, denied, invalid and unavailable leave samples accessible',
    (tester) async {
      var opens = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SamplesPage(
            open: (_, source) async {
              expect(source.local, isFalse);
              expect(source.uri, 'asset:///assets/samples/sg-smoke.mp4');
              opens++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> pick() async {
        await tester.tap(find.text('打开本地视频'));
        await tester.pumpAndSettle();
      }

      messenger.setMockMethodCallHandler(channel, (_) async => null);
      await pick();
      expect(find.textContaining('重新选择'), findsNothing);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'denied'),
      );
      await pick();
      expect(find.textContaining('允许访问'), findsOneWidget);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => 'https://invalid.example/private',
      );
      await pick();
      expect(find.textContaining('文件不可用'), findsOneWidget);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'unavailable'),
      );
      await pick();
      expect(find.textContaining('没有文件选择器'), findsOneWidget);
      expect(opens, 0);
      await tester.tap(find.text('sg-smoke.mp4'));
      await tester.pumpAndSettle();
      expect(opens, 1);
    },
  );

  for (final uri in ['fd://74', 'file:///movies/a%20b.mp4']) {
    testWidgets('one local session, release on return for $uri', (
      tester,
    ) async {
      final done = Completer<void>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'pick') return uri;
        expect(call.arguments, uri);
        return null;
      });
      await tester.pumpWidget(
        MaterialApp(
          home: SamplesPage(
            open: (_, source) async {
              expect(source.uri, uri);
              expect(source.title, '本地视频');
              await source.rewind();
              await done.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开本地视频'));
      await tester.tap(find.text('打开本地视频'));
      await tester.pumpAndSettle();
      final expected = ['pick', if (uri.startsWith('fd:')) 'rewind'];
      expect(calls, expected);
      done.complete();
      await tester.pumpAndSettle();
      expect(calls, [...expected, 'release']);
    });
  }

  testWidgets('late picker result releases access without opening a page', (
    tester,
  ) async {
    final selection = Completer<String>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'pick') return selection.future;
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: SamplesPage(
          open: (_, _) async {
            calls.add('open');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开本地视频'));
    await tester.pumpWidget(const SizedBox());
    selection.complete('fd://77');
    await tester.pumpAndSettle();
    expect(calls, ['pick', 'release']);
  });
}
