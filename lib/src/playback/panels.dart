import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import '../library/feeds.dart';
import 'source.dart';

class CaptionOption {
  CaptionOption(this.title, this.rank, {this.embedded, this.caption});
  final String title;
  final int rank;
  final SubtitleTrack? embedded;
  final Caption? caption;
  Future<SubtitleTrack> get track async {
    if (embedded != null) return embedded!;
    final data = await caption!.load();
    if (data.trim().isEmpty ||
        data.length > 4194304 ||
        !RegExp(r'-->|Dialogue:').hasMatch(data))
      throw const FormatException();
    return SubtitleTrack.data(
      data,
      title: '外挂 · ${caption!.name}',
      language: caption!.language,
    );
  }
}

List<CaptionOption> subtitleChoices(Tracks tracks, List<Caption> external) {
  final choices = <CaptionOption>[
    for (final t in tracks.subtitle)
      if (t.id != 'no' &&
          t.id != 'auto' &&
          !t.data &&
          !t.uri &&
          !(t.title ?? '').startsWith('外挂 · '))
        CaptionOption(
          '内嵌 · ${t.title ?? t.language ?? '未知语言'} #${t.id}',
          subtitleRank('${t.language} ${t.title}'),
          embedded: t,
        ),
    for (final c in external)
      CaptionOption('外挂 · ${c.name}', c.rank, caption: c),
  ];
  choices.sort((a, b) => a.rank.compareTo(b.rank));
  return choices;
}

class TrackPanel extends StatefulWidget {
  const TrackPanel({
    super.key,
    required this.player,
    required this.source,
    required this.status,
    required this.delay,
    required this.changed,
  });
  final Player player;
  final PlaybackSource source;
  final String status;
  final double delay;
  final ValueChanged<double> changed;
  @override
  State<TrackPanel> createState() => _TrackPanelState();
}

class _TrackPanelState extends State<TrackPanel> {
  late double delay = widget.delay;
  late final name = TextEditingController(
    text: widget.source.label?.title ?? '',
  );
  late final year = TextEditingController(
    text: widget.source.label?.year ?? '',
  );
  late final season = TextEditingController(
    text: '${widget.source.label?.season ?? 0}',
  );
  late final episode = TextEditingController(
    text: '${widget.source.label?.episode ?? 0}',
  );
  List<Caption> online = [];
  bool loading = false;
  String note = '';
  Player get player => widget.player;
  @override
  void dispose() {
    for (final c in [name, year, season, episode]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (loading) return;
    setState(() {
      loading = true;
      note = '';
    });
    try {
      await operation();
    } catch (e) {
      if (mounted)
        setState(
          () => note = e is FeedError
              ? e.message
              : e is FormatException
              ? '内容格式错误，请核对文件和季集。'
              : '加载失败，请检查网络和文件权限。',
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _sub(CaptionOption choice) => _run(() async {
    final t = await choice.track;
    if (!mounted) return;
    await player.setSubtitleTrack(t);
    if (mounted) Navigator.pop(context);
  });
  Future<void> _offset(double d) => _run(() async {
    final value = double.parse(d.clamp(-20, 20).toStringAsFixed(1));
    await (player.platform as NativePlayer).setProperty('sub-delay', '$value');
    if (mounted) {
      delay = value;
      widget.changed(value);
    }
  });

  Future<void> _file() => _run(() async {
    final file = await openFile();
    if (file == null || !mounted) return;
    if (await file.length() > 4194304) throw const FormatException();
    final option = CaptionOption(
      file.name,
      3,
      caption: Caption(
        file.name,
        () async => utf8.decode(await file.readAsBytes()),
      ),
    );
    final t = await option.track;
    if (!mounted) return;
    await player.setSubtitleTrack(t);
    if (mounted) Navigator.pop(context);
  });

  Future<void> _search() => _run(() async {
    online = [];
    final s = int.parse(season.text);
    final e = int.parse(episode.text);
    if (s < 0 || e < 0) throw const FormatException();
    final list = await searchCaptions(
      widget.source.subtitleService!,
      name.text.trim(),
      year.text.trim(),
      s,
      e,
    );
    if (mounted) {
      online = list;
      note = list.isEmpty ? '没有匹配的字幕，请核对片名或季集。' : '请选择对应的版本，选中后下载。';
    }
  });
  @override
  Widget build(BuildContext context) {
    final state = player.state;
    final choices = subtitleChoices(state.tracks, widget.source.captions);
    return AlertDialog(
      title: const Text('音轨与字幕'),
      scrollable: true,
      content: SizedBox(
        width: 510,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${state.width ?? '—'} × ${state.height ?? '—'} · ${state.track.video.codec ?? state.tracks.video.where((t) => t.codec != null).firstOrNull?.codec ?? '未知编码'}\n${widget.status}',
            ),
            if (!widget.source.seekable && widget.source.lineup == null)
              const Text('此来源不支持拖动定位和续播。'),
            const Divider(),
            Text('音轨', style: Theme.of(context).textTheme.titleMedium),
            for (final t in state.tracks.audio.where((t) => t.id != 'no'))
              ListTile(
                selected: state.track.audio == t,
                title: Text(
                  t.id == 'auto'
                      ? '自动选择音轨'
                      : '${t.title ?? t.language ?? '音轨'} · ${t.codec ?? '未知编码'} #${t.id}',
                ),
                onTap: () => _run(() async {
                  await player.setAudioTrack(t);
                  if (context.mounted) Navigator.pop(context);
                }),
              ),
            const Divider(),
            Text(
              '字幕 · 偏移 ${delay.toStringAsFixed(1)} 秒',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Wrap(
              spacing: 10,
              children: [
                TextButton(
                  onPressed: () => _offset(delay - .1),
                  child: const Text('提前 0.1 秒'),
                ),
                TextButton(
                  onPressed: () => _offset(delay + .1),
                  child: const Text('延后 0.1 秒'),
                ),
                TextButton(
                  onPressed: () => _offset(0),
                  child: const Text('重置'),
                ),
              ],
            ),
            Wrap(
              spacing: 12,
              children: [
                TextButton(
                  onPressed: () => _sub(
                    CaptionOption('关闭', 0, embedded: SubtitleTrack.no()),
                  ),
                  child: const Text('关闭字幕'),
                ),
                TextButton(
                  onPressed: () => _sub(
                    choices.firstOrNull ??
                        CaptionOption('默认', 0, embedded: SubtitleTrack.auto()),
                  ),
                  child: const Text('恢复默认'),
                ),
                OutlinedButton(onPressed: _file, child: const Text('本地字幕')),
              ],
            ),
            for (final c in choices)
              ListTile(title: Text(c.title), onTap: () => _sub(c)),
            if (widget.source.subtitleService != null)
              ExpansionTile(
                title: const Text('在线匹配字幕'),
                children: [
                  const Text('确认后仅发送以下字段。不会上传视频、账号或共享路径。'),
                  for (final item in [
                    (name, '片名'),
                    (year, '年份'),
                    (season, '季'),
                    (episode, '集'),
                  ])
                    TextField(
                      controller: item.$1,
                      decoration: InputDecoration(labelText: item.$2),
                    ),
                  FilledButton(
                    onPressed: loading ? null : _search,
                    child: const Text('同意并查询'),
                  ),
                  for (final c in online)
                    ListTile(
                      title: Text(c.name),
                      subtitle: Text(c.reason),
                      onTap: () =>
                          _sub(CaptionOption(c.name, c.rank, caption: c)),
                    ),
                ],
              )
            else
              const Text('可在家里的资源导入字幕服务。支持 UTF-8 的 SRT、ASS 和 VTT。'),
            if (loading) const LinearProgressIndicator(),
            if (note.isNotEmpty) Text(note),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('返回播放'),
        ),
      ],
    );
  }
}

enum ChannelTool { voice, tracks }

Future<Object?> channelMenu(
  BuildContext context,
  Lineup lineup, {
  bool lines = false,
}) {
  final station = lineup.current;
  final now = DateTime.now();
  return showDialog<Object>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(lines ? '频道选项' : '节目单 · 北京时间'),
      scrollable: true,
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(station.name),
            if (lines)
              for (final (i, url) in station.lines.indexed)
                ListTile(
                  autofocus: i == lineup.line,
                  selected: i == lineup.line,
                  title: Text('线路 ${i + 1} · ${url.host}'),
                  onTap: () => Navigator.pop(context, i),
                )
            else ...[
              if (station.programmes.isEmpty) const Text('暂无节目单，可以继续观看。'),
              for (final p
                  in station.programmes
                      .where((p) => p.end.isAfter(now))
                      .take(8))
                Text(
                  '${p == station.now(now) ? '正在播 · ' : ''}${p.time}  ${p.title}',
                ),
              const Divider(),
              for (final (i, c) in lineup.channels.indexed)
                ListTile(
                  autofocus: i == lineup.index,
                  selected: i == lineup.index,
                  title: Text(c.name),
                  subtitle: Text(c.now(now)?.title ?? '暂无节目单'),
                  onTap: () => Navigator.pop(context, i),
                ),
            ],
          ],
        ),
      ),
      actions: [
        if (lines) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, ChannelTool.tracks),
            child: const Text('音轨与字幕'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, ChannelTool.voice),
            child: const Text('语音控制'),
          ),
        ],
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

class Captions extends StatelessWidget {
  const Captions(this.player, {super.key});
  final Player player;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Align(
      alignment: Alignment.bottomCenter,
      child: StreamBuilder<List<String>>(
        stream: player.stream.subtitle,
        initialData: player.state.subtitle,
        builder: (_, snapshot) {
          final text = (snapshot.data ?? [])
              .where((line) => line.trim().isNotEmpty)
              .join('\n');
          if (text.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xffffffff),
                backgroundColor: const Color(0xb3000000),
                fontSize: MediaQuery.sizeOf(context).width >= 900 ? 23 : 17,
                height: 1.2,
              ),
            ),
          );
        },
      ),
    ),
  );
}
