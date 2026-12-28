import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songguo/src/library/assistant.dart';
import 'package:songguo/src/library/feeds.dart';
import 'package:songguo/src/library/voice.dart';
import 'package:songguo/src/playback/controls.dart';
import 'package:songguo/src/playback/panels.dart';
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
  await source.prepare();
  if (!context.mounted) return;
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

  int _generation = 0;
  Duration _resumeAt = Duration.zero;
  Timer? _saveTimer;
  Timer? _hide;
  bool _overlay = true;
  bool _tracksTouched = false;
  double _delay = 0;
  bool _background = false;
  bool _dialog = false;
  Future<void> _saving = Future.value();
  late final _store = ResumeStore(SharedPreferencesAsync());
  Lineup? get _live => widget.source.lineup;
  String get _playError => widget.source.local
      ? '视频不可读或格式不支持，请返回重新选择文件并允许访问。'
      : '播放失败，请检查样片和设备支持情况。';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_begin());
    });
  }

  Future<void> _begin() async {
    final key = widget.source.id;
    if (key != null && widget.source.seekable) {
      try {
        _resumeAt = Duration(milliseconds: await _store.read(key));
      } catch (_) {}
      if (!mounted) return;
      _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _save());
    }
    if (_live != null) _showOverlay();
    if (mounted) await _start();
  }

  void _save() {
    final state = _player?.state;
    final key = widget.source.id;
    if (!_ready ||
        key == null ||
        !widget.source.seekable ||
        state == null ||
        state.duration <= Duration.zero)
      return;
    _saving = _saving
        .then(
          (_) => _store.write(
            key,
            state.position,
            state.duration,
            completed: state.completed,
          ),
        )
        .catchError((_) {});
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
    if (_live?.backup() == true) {
      unawaited(_reload());
      return;
    }
    setState(() {
      _failed = true;
      _status = _cause == null ? reason : '$_cause，软件回退失败。$reason';
      _video = null;
      _output = null;
    });
    unawaited(_release());
  }

  Future<void> _fallback(String reason) async {
    final token = _generation;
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
      if (!mounted || token != _generation) return;
      await widget.source.rewind();
      if (!mounted || token != _generation) return;
      await _start(fallback: params);
      if (!mounted || !_ready || token != _generation) return;
      if (widget.source.seekable && position > const Duration(seconds: 1)) {
        await _control((p) => p.seek(position));
        if (!playing) await _control((p) => p.pause());
      }
    } catch (_) {
      if (token == _generation) _fail('无法切换解码方式，请返回后重试。');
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
      player.open(
        Media(
          _live?.uri.toString() ?? widget.source.uri,
          start: _resumeAt == Duration.zero ? null : _resumeAt,
        ),
      ),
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
      if (_background) unawaited(_control((p) => p.pause()));
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null) didChangeAppLifecycleState(lifecycle);
      unawaited(_autoCaption(player));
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
  void _seek(Duration position) {
    if (!widget.source.seekable) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('该来源不支持定位。')));
      return;
    }
    unawaited(_control((p) => p.seek(position)));
  }

  void _skip(int seconds) {
    final state = _player?.state;
    if (state == null || state.duration <= Duration.zero) return;
    _seek(seekTarget(state.position, state.duration, seconds));
  }

  Future<void> _autoCaption(Player player) async {
    try {
      final choices = subtitleChoices(
        player.state.tracks,
        widget.source.captions,
      );
      if (choices.isEmpty || choices.first.rank >= 3 || _tracksTouched) return;
      final track = await choices.first.track;
      if (mounted && player == _player && !_tracksTouched)
        await player.setSubtitleTrack(track);
    } catch (_) {
      if (mounted && player == _player)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('字幕加载失败，可手动更换。')));
    }
  }

  Future<void> _tracks() async {
    final p = _player;
    if (!_ready || p == null || _dialog) return;
    _tracksTouched = true;
    _dialog = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => TrackPanel(
          player: p,
          source: widget.source,
          status: _status,
          delay: _delay,
          changed: (value) => _delay = value,
        ),
      );
    } finally {
      _dialog = false;
    }
  }

  void _showOverlay() {
    _hide?.cancel();
    if (!mounted) return;
    setState(() => _overlay = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _overlay = false);
    });
  }

  Future<void> _reload() async {
    final token = ++_generation;
    _showOverlay();
    setState(() {
      _video = null;
      _output = null;
      _failed = false;
      _cause = null;
      _tracksTouched = false;
      _delay = 0;
      _status = '正在连接第 ${_live!.line + 1} 条线路';
    });
    try {
      await _release();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (mounted && token == _generation) await _start();
    } catch (_) {
      if (mounted && token == _generation) _fail('无法连接，请更换线路。');
    }
  }

  void _change(int step) {
    final live = _live;
    if (live == null || _dialog) return;
    final index = step == 0 ? live.previous : live.index + step;
    if (index == null) return;
    live.select(index);
    unawaited(_reload());
  }

  Future<void> _guide({bool lines = false}) async {
    if (_live == null || _dialog) return;
    _dialog = true;
    Object? choice;
    try {
      choice = await channelMenu(context, _live!, lines: lines);
    } finally {
      _dialog = false;
    }
    if (!mounted) return;
    if (choice == ChannelTool.voice) return _voice();
    if (choice == ChannelTool.tracks) return _tracks();
    if (choice is! int) return;
    if (lines) {
      _live!.line = choice;
    } else {
      _live!.select(choice);
    }
    unawaited(_reload());
  }

  Future<void> _voice() async {
    if (_dialog) return;
    final session = _player;
    _dialog = true;
    String? phrase;
    try {
      phrase = await VoiceDialog.ask(context, playing: true);
    } finally {
      _dialog = false;
    }
    if (phrase == null || !mounted || session != _player) return;
    final command = Assistant().submit(phrase, [], playing: true);
    switch (command.intent) {
      case AgentIntent.pause:
        await _control((p) => p.pause());
      case AgentIntent.resume:
        await _control((p) => p.play());
      case AgentIntent.previous:
        _change(-1);
      case AgentIntent.next:
        _change(1);
      case AgentIntent.guide:
        await _guide();
      case AgentIntent.stop:
        await Navigator.maybePop(context);
      default:
        if (command.note.isNotEmpty)
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(command.note)));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _background = false;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _background = true;
      _save();
      unawaited(_control((p) => p.pause()));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _saveTimer?.cancel();
    _hide?.cancel();
    _save();
    widget.onClosing(_release().whenComplete(() => _saving));
    super.dispose();
  }

  Widget _surface() {
    final player = _player;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_output != null)
          Center(
            child: AspectRatio(
              aspectRatio: _output!.aspectRatio,
              child: Texture(textureId: _output!.id),
            ),
          )
        else if (_video != null && !_failed)
          Video(
            key: ObjectKey(_video),
            controller: _video!,
            controls: NoVideoControls,
            subtitleViewConfiguration: const SubtitleViewConfiguration(
              visible: false,
            ),
          )
        else
          Center(child: Text(_failed ? '无法播放' : '正在打开视频')),
        if (player != null) Captions(player, key: ObjectKey(player)),
      ],
    );
  }

  Widget _television(Lineup live) {
    final channel = live.current;
    final now = DateTime.now();
    final current = channel.now(now);
    final next = channel.next(now);
    return Scaffold(
      backgroundColor: const Color(0xff000000),
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _showOverlay,
            child: _surface(),
          ),
          if (_overlay || _failed)
            SafeArea(
              child: Column(
                children: [
                  ColoredBox(
                    color: const Color(0xd0000000),
                    child: Row(
                      children: [
                        const BackButton(),
                        Expanded(
                          child: Text(
                            channel.name,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: '语音控制',
                          onPressed: _voice,
                          icon: const Icon(Icons.mic),
                        ),
                        IconButton(
                          tooltip: '音轨与字幕',
                          onPressed: _tracks,
                          icon: const Icon(Icons.subtitles),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  ColoredBox(
                    color: const Color(0xd0000000),
                    child: Column(
                      children: [
                        Text(
                          '正在播  ${current?.title ?? '暂无节目单'}    接下来  ${next?.title ?? '待更新'}',
                        ),
                        Text(_status, maxLines: 2),
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            if (_failed)
                              TextButton(
                                onPressed: _reload,
                                child: const Text('重试'),
                              ),
                            IconButton(
                              tooltip: '上一台',
                              onPressed: () => _change(-1),
                              icon: const Icon(Icons.skip_previous),
                            ),
                            IconButton(
                              tooltip: '播放暂停',
                              onPressed: _toggle,
                              icon: const Icon(Icons.pause_circle_outline),
                            ),
                            IconButton(
                              tooltip: '下一台',
                              onPressed: () => _change(1),
                              icon: const Icon(Icons.skip_next),
                            ),
                            TextButton(
                              onPressed: _guide,
                              child: const Text('节目单'),
                            ),
                            TextButton(
                              onPressed: () => _guide(lines: true),
                              child: const Text('线路'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PlaybackKeys(
    toggle: _toggle,
    skip: _skip,
    tracks: _tracks,
    voice: _voice,
    change: _live == null ? null : _change,
    guide: _live == null ? null : () => _guide(),
    options: _live == null ? null : () => _guide(lines: true),
    child: _live != null
        ? _television(_live!)
        : Scaffold(
            appBar: AppBar(
              title: Text('libmpv · ${widget.source.title}'),
              actions: [
                IconButton(
                  tooltip: '语音控制',
                  onPressed: _voice,
                  icon: const Icon(Icons.mic),
                ),
                IconButton(
                  tooltip: '音轨与字幕',
                  onPressed: _tracks,
                  icon: const Icon(Icons.subtitles),
                ),
              ],
            ),
            body: SafeArea(
              child: Column(
                children: [
                  Expanded(child: _surface()),
                  if (_ready && _player != null)
                    PlaybackControls(
                      player: _player!,
                      toggle: _toggle,
                      seek: _seek,
                      seekable: widget.source.seekable,
                    ),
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
