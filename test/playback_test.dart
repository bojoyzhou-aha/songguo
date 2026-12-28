import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:songguo/src/playback/controls.dart';
import 'package:songguo/src/playback/mpv_probe.dart';
import 'package:songguo/src/playback/software_output.dart';

void main() {
  test('Android codec start, dequeue and output failures have distinct causes', () {
    expect(decodeFailure('vd', 'error', 'Could not open codec.'), '解码器未能启动');
    const failed =
        'h264_mediacodec: Failed to dequeue output buffer (status=-542398533)';
    expect(decodeFailure('ffmpeg/video', 'error', failed), 'MediaCodec 输出失败');
    expect(
      decodeFailure('cplayer', 'fatal', 'Could not initialize video chain.'),
      '视频输出初始化失败',
    );
    expect(decodeFailure('ffmpeg/video', 'warn', failed), isNull);
    expect(decodeFailure('ffmpeg/audio', 'error', failed), isNull);
    expect(decodeFailure('file', 'error', 'Permission denied'), isNull);
  });

  test('software fallback bounds resolution and accounts for rotation', () {
    expect(SoftwareOutput.dimensions(const VideoParams()), (1280, 720));
    expect(SoftwareOutput.dimensions(const VideoParams(dw: 640, dh: 360)), (
      640,
      360,
    ));
    expect(
      SoftwareOutput.dimensions(
        const VideoParams(dw: 3840, dh: 2160, rotate: 90),
      ),
      (720, 1280),
    );
    expect(SoftwareOutput.dimensions(const VideoParams(dw: 5000, dh: 1)), (
      1280,
      1,
    ));
  });

  test('seek clamps to video bounds and time labels support long videos', () {
    const total = Duration(seconds: 12);
    expect(seekTarget(const Duration(seconds: 3), total, -10), Duration.zero);
    expect(seekTarget(const Duration(seconds: 3), total, 10), total);
    expect(playbackTime(total), '00:12');
    expect(playbackTime(const Duration(seconds: 3601)), '1:00:01');
  });

  testWidgets('remote and keyboard playback shortcuts', (tester) async {
    var toggles = 0;
    final skips = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: PlaybackKeys(
          toggle: () => toggles++,
          skip: skips.add,
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.select,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
    ]) {
      await tester.sendKeyEvent(key);
    }
    expect(toggles, 4);
    expect(skips, [-10, 10]);
  });
}
