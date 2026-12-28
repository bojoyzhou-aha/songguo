import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:songguo/src/playback/controls.dart';
import 'package:songguo/src/playback/software_output.dart';
import 'package:songguo/src/playback/source.dart';

String? decodeFailure(String prefix, String level, String message) {
  if (level != 'error' && level != 'fatal') return null;
  if (prefix == 'vd' && message.contains('Could not open codec')) {
    return '解码器未能启动';
  }
  if (prefix == 'ffmpeg/video' &&
      message.contains('_mediacodec:') &&
      message.contains('Failed to dequeue output buffer')) {
    return 'MediaCodec 输出失败';
  }
  if (prefix == 'cplayer' &&
      message.contains('Could not initialize video chain')) {
    return '视频输出初始化失败';
  }
  return null;
}

Future<void> openMpvProbe(BuildContext context, PlaybackSource source) async {
  Future<void>? closing;
  final route = MaterialPageRoute<void>(
    builder: (_) =>
        _MpvProbe(source: source, onClosing: (future) => closing = future),
  );
  await Navigator.push<void>(context, route);
  // A pop starts the exit animation. Keep file access until the player stops.
  await route.completed;
  await closing;
}

// Android may report a surface resize before real video becomes visible.
// No decoded frames or audio buffers cross the Dart/Rust bridge.
class _MpvProbe extends StatefulWidget {
  const _MpvProbe({required this.source, required this.onClosing});

  final PlaybackSource source;
  final ValueChanged<Future<void>> onClosing;

  @override
  State<_MpvProbe> createState() => _MpvProbeState();
}

class _MpvProbeState extends State<_MpvProbe> with WidgetsBindingObserver {
  Future<void>? _closing;
  Player? _player;
  VideoController? _video;
  SoftwareOutput? _output;
  StreamSubscription<String>? _errors;
  StreamSubscription<PlayerLog>? _logs;
  String? _cause;
  String _status = '正在等待视频开始播放';
  bool _failed = false;
  bool _ready = false;

  String get _playError => widget.source.local
      ? '视频不可读或格式不支持，请返回重新选择文件并允许访问。'
      : '播放失败，请检查样片和设备支持情况。';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _release() {
    final player = _player;
    if (player == null) return _closing ?? Future.value();
    final errors = _errors;
    final logs = _logs;
    _logs = null;
    _player = null;
    _errors = null;
    _ready = false;
    Future<void> close() async {
      try {
        await logs?.cancel();
        await errors?.cancel();
      } finally {
        await player.dispose();
      }
    }

    return _closing = close();
  }

  void _fail(String reason) {
    if (!mounted || _failed) return;
    setState(() {
      _failed = true;
      _status = _cause == null ? reason : '$_cause，软件回退失败。$reason';
      _video = null;
      _output = null;
    });
    unawaited(_release());
  }

  Future<void> _fallback(String reason) async {
    final params = _player!.state.videoParams;
    final position = _player!.state.position;
    final playing = _player!.state.playing;
    setState(() {
      _video = null;
      _output = null;
      _cause = reason;
      _status = '$reason，正在尝试软件解码';
    });
    try {
      await _release();
      if (!mounted) return;
      await widget.source.rewind();
      if (!mounted) return;
      await _start(fallback: params);
      if (!mounted || !_ready) return;
      if (position > const Duration(seconds: 1)) {
        await _control((p) => p.seek(position));
        if (!playing) await _control((p) => p.pause());
      }
    } catch (_) {
      _fail('无法切换解码方式，请返回后重试。');
    }
  }

  Future<void> _start({VideoParams? fallback}) async {
    Player? attempt;
    try {
      MediaKit.ensureInitialized();
      final player = Player();
      attempt = _player = player;
      await _open(player, fallback);
    } on TimeoutException {
      if (_player == attempt) _fail('打开视频或等待播放进度超时，请返回后重试。');
    } catch (_) {
      if (_player == attempt) _fail(_playError);
    }
  }

  Future<void> _open(Player player, VideoParams? fallback) async {
    final software = fallback != null;
    final Future<void> ready;
    if (fallback != null) {
      final output = await SoftwareOutput.create(player, fallback);
      if (!mounted || _player != player) return;
      setState(() => _output = output);
      ready = output.waitForFrame(() => mounted && _player == player);
    } else {
      final controller = VideoController(
        player,
        configuration: Platform.isAndroid
            ? const VideoControllerConfiguration(
                vo: 'mediacodec_embed',
                hwdec: 'mediacodec',
              )
            : const VideoControllerConfiguration(),
      );
      setState(() => _video = controller);
      ready = controller.waitUntilFirstFrameRendered;
    }
    // A resize and position update may arrive before the codec reports failure.
    if (Platform.isAndroid && !software) {
      // Some MediaCodec failures are fatal log messages, absent from stream.error.
      _logs = player.stream.log.listen((event) {
        if (!mounted || _player != player) return;
        final reason = decodeFailure(event.prefix, event.level, event.text);
        if (reason != null) unawaited(_fallback(reason));
      });
    }
    _errors = player.stream.error.listen((message) {
      if (!mounted || _player != player) return;
      if (Platform.isAndroid &&
          !software &&
          message.contains('Could not open codec')) {
        unawaited(_fallback('解码器未能启动'));
      } else {
        _fail(_playError);
      }
    });
    final timer = Stopwatch()..start();
    await Future.wait<void>([
      ready,
      player.stream.position
          .firstWhere((position) => position > Duration.zero)
          .then((_) => timer.stop()),
      player.open(Media(widget.source.uri)),
    ]).timeout(const Duration(seconds: 15));
    if (!mounted || _player != player) return;
    var decoder = '未知';
    final engine = player.platform;
    if (engine is NativePlayer) {
      try {
        final active = await engine
            .getProperty('hwdec-current')
            .timeout(const Duration(seconds: 2));
        if (active.isNotEmpty) decoder = active;
      } catch (_) {
        // Some builds don't expose this property. Keep playback available.
      }
    }
    if (mounted && _player == player) {
      _ready = true;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null) didChangeAppLifecycleState(lifecycle);
      final mode = software ? '$_cause · 软件回退 · ' : '';
      setState(
        () => _status =
            '${mode}进度启动 ${timer.elapsedMilliseconds} ms　hwdec-current = $decoder',
      );
    }
  }

  Future<void> _control(Future<void> Function(Player) action) async {
    final player = _player;
    if (!_ready || player == null) return;
    try {
      await action(player);
    } catch (_) {
      if (_player == player) _fail(_playError);
    }
  }

  void _toggle() => unawaited(_control((p) => p.playOrPause()));
  void _seek(Duration position) => unawaited(_control((p) => p.seek(position)));
  void _skip(int seconds) {
    final state = _player?.state;
    if (state == null || state.duration <= Duration.zero) return;
    _seek(seekTarget(state.position, state.duration, seconds));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_control((p) => p.pause()));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.onClosing(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PlaybackKeys(
    toggle: _toggle,
    skip: _skip,
    child: Scaffold(
      appBar: AppBar(title: Text('libmpv · ${widget.source.title}')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _output != null
                  ? Center(
                      child: AspectRatio(
                        aspectRatio: _output!.aspectRatio,
                        child: Texture(textureId: _output!.id),
                      ),
                    )
                  : _video != null && !_failed
                  ? Video(
                      key: ObjectKey(_video),
                      controller: _video!,
                      controls: NoVideoControls,
                    )
                  : Center(child: Text(_failed ? '无法播放' : '正在打开视频')),
            ),
            if (_ready && _player != null)
              PlaybackControls(player: _player!, toggle: _toggle, seek: _seek),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Text(_status),
            ),
          ],
        ),
      ),
    ),
  );
}
