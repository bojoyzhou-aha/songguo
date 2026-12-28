import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

class PlaybackKeys extends StatelessWidget {
  const PlaybackKeys({
    super.key,
    required this.toggle,
    required this.skip,
    required this.child,
    this.change,
    this.guide,
    this.options,
    this.tracks,
    this.voice,
  });
  final VoidCallback toggle;
  final ValueChanged<int> skip;
  final Widget child;
  final ValueChanged<int>? change;
  final VoidCallback? guide, options, tracks, voice;

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final key in [
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.mediaPlayPause,
        if (guide == null) LogicalKeyboardKey.select,
        if (guide == null) LogicalKeyboardKey.enter,
      ])
        SingleActivator(key, includeRepeats: false): toggle,
      if (guide != null) ...{
        const SingleActivator(LogicalKeyboardKey.select, includeRepeats: false):
            guide!,
        const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
            guide!,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => change!(1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => change!(-1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => change!(0),
        const SingleActivator(LogicalKeyboardKey.arrowRight): options!,
      } else ...{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => skip(-10),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => skip(10),
        if (tracks != null)
          const SingleActivator(LogicalKeyboardKey.arrowUp): tracks!,
        if (voice != null)
          const SingleActivator(LogicalKeyboardKey.arrowDown): voice!,
      },
      if (tracks != null)
        const SingleActivator(LogicalKeyboardKey.contextMenu): tracks!,
      if (voice != null) const SingleActivator(LogicalKeyboardKey.keyV): voice!,
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.maybePop(context),
    },
    child: Focus(autofocus: true, child: child),
  );
}

Duration seekTarget(Duration current, Duration duration, int seconds) =>
    Duration(
      milliseconds: (current.inMilliseconds + seconds * 1000).clamp(
        0,
        duration.inMilliseconds,
      ),
    );

String playbackTime(Duration value) {
  final hours = value.inHours;
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return "${hours > 0 ? '$hours:' : ''}$minutes:$seconds";
}

class PlaybackControls extends StatefulWidget {
  const PlaybackControls({
    super.key,
    required this.player,
    required this.toggle,
    required this.seek,
    this.seekable = true,
  });
  final Player player;
  final VoidCallback toggle;
  final ValueChanged<Duration> seek;
  final bool seekable;

  @override
  State<PlaybackControls> createState() => _PlaybackControlsState();
}

class _PlaybackControlsState extends State<PlaybackControls> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    return Row(
      children: [
        StreamBuilder<bool>(
          stream: player.stream.playing,
          initialData: player.state.playing,
          builder: (_, snapshot) {
            final playing = snapshot.data == true;
            return IconButton(
              tooltip: playing ? '暂停' : '播放',
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              onPressed: widget.toggle,
            );
          },
        ),
        Expanded(
          child: StreamBuilder<Duration>(
            stream: player.stream.position,
            initialData: player.state.position,
            builder: (_, snapshot) {
              final duration = player.state.duration;
              final max = duration.inMilliseconds.toDouble();
              final position =
                  (_drag ?? snapshot.requireData.inMilliseconds.toDouble())
                      .clamp(0.0, max);
              return Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: position,
                      max: max,
                      onChanged: !widget.seekable || max == 0
                          ? null
                          : (v) => setState(() => _drag = v),
                      onChangeEnd: (v) {
                        setState(() => _drag = null);
                        widget.seek(Duration(milliseconds: v.round()));
                      },
                    ),
                  ),
                  Text(
                    '${playbackTime(Duration(milliseconds: position.round()))} / ${playbackTime(duration)}',
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(width: 12),
      ],
    );
  }
}
