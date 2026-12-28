import 'package:flutter/services.dart';

class PlaybackSource {
  PlaybackSource.asset(String path)
    : title = path.split('/').last,
      uri = 'asset:///$path',
      local = false;

  PlaybackSource._selected(this.uri) : title = '本地视频', local = true;

  static const _channel = MethodChannel('songguo/document');
  final String title;
  final String uri;
  final bool local;

  static Future<PlaybackSource?> pick() async {
    final uri = await _channel.invokeMethod<String>('pick');
    if (uri == null) return null;
    if (!RegExp(r'^fd://[0-9]+$').hasMatch(uri) &&
        !(uri.startsWith('file:///') && uri.length > 8)) {
      throw const FormatException('所选文件不可用');
    }
    return PlaybackSource._selected(uri);
  }

  Future<void> rewind() async {
    if (uri.startsWith('fd://')) {
      await _channel.invokeMethod<void>('rewind', uri);
    }
  }

  Future<void> release() async {
    if (local) await _channel.invokeMethod<void>('release', uri);
  }
}
