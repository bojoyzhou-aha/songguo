import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

Future<void> openMpvProbe(BuildContext context, String asset) async {
  await Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _MpvProbe(asset: asset)),
  );
}

// Android may report a surface resize before real video becomes visible.
// No decoded frames or audio buffers cross the Dart/Rust bridge.
class _MpvProbe extends StatefulWidget {
  const _MpvProbe({required this.asset});

  final String asset;

  @override
  State<_MpvProbe> createState() => _MpvProbeState();
}

class _MpvProbeState extends State<_MpvProbe> {
  Player? _player;
  VideoController? _video;
  StreamSubscription<String>? _errors;
  String _status = '正在等待视频开始播放';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _release() async {
    final player = _player;
    final errors = _errors;
    _player = null;
    _errors = null;
    await errors?.cancel();
    await player?.dispose();
  }

  void _fail(String reason) {
    if (!mounted || _failed) return;
    setState(() {
      _failed = true;
      _status = reason;
      _video = null;
    });
    unawaited(_release());
  }

  Future<void> _fallback() async {
    setState(() {
      _video = null;
      _status = '设备解码器启动失败，正在尝试软件解码';
    });
    try {
      await _release();
      if (mounted) await _start(software: true);
    } catch (_) {
      _fail('无法切换解码方式，请返回后重试。');
    }
  }

  Future<void> _start({bool software = false}) async {
    Player? attempt;
    try {
      MediaKit.ensureInitialized();
      final player = Player();
      attempt = _player = player;
      await _open(player, software: software);
    } on TimeoutException {
      if (_player == attempt) _fail('打开样片或等待播放进度超时，请返回后重试。');
    } catch (_) {
      if (_player == attempt) _fail('播放失败，请检查样片和设备支持情况。');
    }
  }

  Future<void> _open(Player player, {required bool software}) async {
    final controller = VideoController(
      player,
      configuration: !Platform.isAndroid
          ? const VideoControllerConfiguration()
          : software
          ? const VideoControllerConfiguration(vo: 'gpu', hwdec: 'no')
          : const VideoControllerConfiguration(
              vo: 'mediacodec_embed',
              hwdec: 'mediacodec',
            ),
    );
    setState(() => _video = controller);
    // A resize and position update may arrive before the codec reports failure.
    _errors = player.stream.error.listen((message) {
      if (!mounted || _player != player) return;
      if (Platform.isAndroid &&
          !software &&
          message.contains('Could not open codec')) {
        unawaited(_fallback());
      } else {
        _fail('播放失败，请检查样片和设备支持情况。');
      }
    });
    final timer = Stopwatch()..start();
    await Future.wait<void>([
      controller.waitUntilFirstFrameRendered,
      player.stream.position
          .firstWhere((position) => position > Duration.zero)
          .then((_) => timer.stop()),
      player.open(Media('asset:///${widget.asset}')),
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
      final mode = software ? '软件回退 · ' : '';
      setState(
        () => _status =
            '${mode}进度启动 ${timer.elapsedMilliseconds} ms　hwdec-current = $decoder',
      );
    }
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('libmpv · ${widget.asset.split('/').last}')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: _video != null && !_failed
                ? Video(key: ObjectKey(_video), controller: _video!)
                : Center(child: Text(_failed ? '无法播放' : '正在打开样片')),
          ),
          Padding(padding: const EdgeInsets.all(16), child: Text(_status)),
        ],
      ),
    ),
  );
}
