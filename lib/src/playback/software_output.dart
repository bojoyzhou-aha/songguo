import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// Android libmpv software fallback. No video buffers cross the channel.
class SoftwareOutput {
  static const _channel = MethodChannel('songguo/software');

  const SoftwareOutput(this.id, this.aspectRatio);

  final int id;
  final double aspectRatio;

  static (int, int) dimensions(VideoParams params) {
    var w = params.dw ?? 0;
    var h = params.dh ?? 0;
    if (w <= 0 || h <= 0) return (1280, 720);
    if (params.rotate == 90 || params.rotate == 270) (w, h) = (h, w);
    // Bound CPU conversion and the size of the texture queue.
    final scale = math.min(1.0, 1280 / math.max(w, h));
    return (math.max(1, (w * scale).round()), math.max(1, (h * scale).round()));
  }

  static Future<SoftwareOutput> create(
    Player player,
    VideoParams params,
  ) async {
    final (width, height) = dimensions(params);
    final engine = player.platform as NativePlayer;
    final handle = await player.handle;
    if (engine.disposed) throw StateError('播放器已关闭');
    final id = await _channel.invokeMethod<int>('create', {
      'player': handle,
      'width': width,
      'height': height,
    });
    if (id == null) throw StateError('未取得软件输出纹理');
    Future<void> release() => _channel.invokeMethod<void>('release', id);
    if (engine.disposed) {
      await release();
      throw StateError('播放器已关闭');
    }
    engine.release.add(release);
    await engine.setProperty('hwdec', 'no');
    await engine.setProperty('vo', 'libmpv');
    await engine.setProperty('vid', 'auto');
    return SoftwareOutput(id, width / height);
  }

  Future<void> waitForFrame(bool Function() active) async {
    for (var i = 0; i < 100 && active(); i++) {
      final frames = await _channel.invokeMethod<int>('frames', id);
      if (frames == null || frames < 0) throw StateError('软件画面输出中断');
      if (frames > 0) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (active()) throw StateError('软件输出没有画面');
  }
}
