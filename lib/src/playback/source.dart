import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songguo/src/library/feeds.dart';
import 'package:songguo/src/rust/api.dart';

String mediaId(String value) => sha256.convert(utf8.encode(value)).toString();

class ResumeStore {
  ResumeStore(this._prefs);
  final SharedPreferencesAsync _prefs;
  Future<Set<String>> keys() async => (await _prefs.getKeys())
      .where((k) => k.startsWith('resume.'))
      .map((k) => k.substring(7))
      .toSet();
  Future<int> read(String key) async => await _prefs.getInt('resume.$key') ?? 0;
  Future<void> write(
    String key,
    Duration position,
    Duration duration, {
    bool completed = false,
  }) async {
    if (duration <= Duration.zero) return;
    if (completed || duration - position <= const Duration(milliseconds: 500)) {
      await _prefs.remove('resume.$key');
    } else {
      await _prefs.setInt(
        'resume.$key',
        position.inMilliseconds.clamp(0, duration.inMilliseconds),
      );
    }
  }
}

class PlaybackSource {
  PlaybackSource.asset(String path)
    : title = path.split('/').last,
      uri = 'asset:///$path',
      local = false;

  PlaybackSource._selected(this.uri) : title = '本地视频', local = true;

  PlaybackSource.video(
    this.title,
    this.uri, {
    this.id,
    this.label,
    this.captions = const [],
    this.seekable = true,
    this.onClose,
    this.subtitleService,
  }) : local = false;
  PlaybackSource.live(Lineup channels)
    : lineup = channels,
      title = channels.current.name,
      uri = channels.uri.toString(),
      local = false,
      seekable = false;

  Lineup? lineup;
  String? id;
  FileLabel? label;
  List<Caption> captions = const [];
  Uri? subtitleService;
  bool seekable = true;
  Future<void> Function()? onClose;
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
    final selected = PlaybackSource._selected(uri);
    if (uri.startsWith('file:')) selected.id = mediaId(uri);
    return selected;
  }

  Future<void> prepare() async {
    if (!local) return;
    try {
      String? name;
      if (uri.startsWith('fd:')) {
        final info = await _channel.invokeMapMethod<String, String>(
          'info',
          uri,
        );
        if (info != null) {
          id = mediaId(info['id']!);
          name = info['name'];
        }
      } else {
        name = Uri.parse(uri).pathSegments.last;
      }
      if (name != null && name.isNotEmpty)
        label = (await describeFiles(names: [name])).single;
    } catch (_) {
      /* Providers without metadata can still play. */
    }
  }

  Future<void> rewind() async {
    if (uri.startsWith('fd://')) {
      await _channel.invokeMethod<void>('rewind', uri);
    }
  }

  Future<void> release() async {
    await onClose?.call();
    if (local) await _channel.invokeMethod<void>('release', uri);
  }
}
