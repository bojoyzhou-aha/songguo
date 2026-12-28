import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../playback/mpv_probe.dart';
import '../playback/source.dart';
import 'assistant.dart';
import 'index.dart';
import 'sources_page.dart';
import 'voice.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage(
    this.library, {
    super.key,
    this.query = '',
    this.voice = false,
    this.live = false,
    this.play = openMpvProbe,
  });
  final Library library;
  final String query;
  final bool voice, live;
  final Future<void> Function(BuildContext, PlaybackSource) play;
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _agent = Assistant();
  late final _input = TextEditingController(text: widget.query);
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _first = FocusNode();
  final _restore = FocusNode();
  final _back = <({List<Entry> items, double offset, int index})>[];
  late final Results _results = Results(widget.library);
  int _selected = 0;
  bool _opening = false;
  bool _online = true;
  bool _history = false;
  String _message = '';
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _search();
    if (widget.voice)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask();
      });
  }

  @override
  void dispose() {
    _request++;
    _input.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    _restore.dispose();
    _first.dispose();
    _results.dispose();
    super.dispose();
  }

  void _search() {
    _request++;
    _back.clear();
    _selected = 0;
    _message = '';
    _history = false;
    if (widget.live) {
      _results.select(
        widget.library.local
            .where((e) => e.station?.matches(_input.text) ?? false)
            .toList(),
      );
    } else {
      _results.search(_input.text, online: _online);
    }
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _focus(int index, double offset) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(offset.clamp(0, _scroll.position.maxScrollExtent));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _results.items.isNotEmpty) {
          final node = index == 0 ? _first : _restore;
          if (node.context != null) node.requestFocus();
        }
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  void _narrow(List<Entry> entries, int index) {
    _back.add((
      items: _results.items,
      offset: _scroll.hasClients ? _scroll.offset : 0,
      index: index,
    ));
    _selected = 0;
    _results.select(entries);
    _focus(0, 0);
  }

  void _up() {
    final prev = _back.removeLast();
    _selected = prev.index;
    _message = '';
    _results.select(prev.items);
    _focus(prev.index, prev.offset);
  }

  Future<void> _sources() async {
    _results.freeze();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => SourcesPage(widget.library)),
    );
    if (mounted) setState(_search);
  }

  Future<void> _ask() async {
    // Keep ordinals bound to what was visible when the dialog opened.
    final rows = _results.items;
    final visible = groupRows(rows, byTitle: _back.isEmpty);
    final phrase = await VoiceDialog.ask(context);
    if (!mounted || phrase == null) return;
    final answer = _agent.submit(phrase, rows, visible: visible);
    setState(() {
      _message = answer.note;
      switch (answer.intent) {
        case AgentIntent.search:
          _online = true;
          _input.text = answer.term;
          _search();
          _message = answer.note;
        case AgentIntent.cancel:
          _results.freeze();
        case AgentIntent.refine:
        case AgentIntent.choose:
          final index = visible.indexWhere(
            (g) => g.contains(answer.rows.first),
          );
          _narrow(answer.rows, index < 0 ? 0 : index);
        default:
          break;
      }
    });
    if (answer.intent == AgentIntent.play) await _play(answer.rows.single);
  }

  Future<void> _play(Entry item) async {
    if (_opening || item.open == null) return;
    _opening = true;
    PlaybackSource? source;
    try {
      source = await item.open!();
      if (!mounted) return;
      source.subtitleService = widget.library.config.subtitles;
      await widget.play(context, source);
    } catch (_) {
      if (mounted) setState(() => _message = '来源不可用，请刷新片库或重新授权。');
    } finally {
      try {
        await source?.release();
      } catch (_) {}
      _opening = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _info(Entry item) async {
    if (item.station != null) {
      await _play(item);
      return;
    }
    final elapsed = await widget.library.resume
        .read(item.id)
        .catchError((_) => 0);
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item.label.title),
        scrollable: true,
        content: Text(
          '${item.detail}\n${item.access.label}${elapsed > 0 ? '\n上次看到 ${elapsed ~/ 1000} 秒' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          if (item.link != null)
            OutlinedButton(
              onPressed: () => Navigator.pop(context, 'link'),
              child: const Text('打开平台'),
            ),
          if (item.open != null && elapsed > 0)
            TextButton(
              onPressed: () => Navigator.pop(context, 'restart'),
              child: const Text('从头开始'),
            ),
          if (item.open != null)
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, 'play'),
              child: Text(elapsed > 0 ? '继续播放' : '播放'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'link') {
      try {
        if (!await launchUrl(item.link!, mode: LaunchMode.externalApplication))
          throw const FormatException();
      } catch (_) {
        if (mounted) setState(() => _message = '无法打开平台，请检查系统浏览器。');
      }
      return;
    }
    if (action == 'restart')
      await widget.library.resume.write(
        item.id,
        Duration.zero,
        const Duration(seconds: 1),
        completed: true,
      );
    if (mounted) await _play(item);
  }

  Future<void> _recent() async {
    final stamp = ++_request;
    final keys = await widget.library.resume.keys();
    if (!mounted || stamp != _request) return;
    setState(() {
      _history = true;
      _back.clear();
      _selected = 0;
      _results.select(
        widget.library.local.where((e) => keys.contains(e.id)).toList(),
      );
      _message = '仅显示已接入片库中的未看完版本。';
    });
  }

  Widget _tile(List<Entry> group, int index) {
    final e = group.first;
    final seasons = group.map((e) => e.label.season).toSet();
    final episodes = group.map((e) => e.label.episode).toSet();
    final part = group.length == 1
        ? e.part
        : seasons.length > 1
        ? '共 ${seasons.length} 季'
        : episodes.length > 1
        ? '第${e.label.season}季 · ${episodes.length} 集'
        : e.part;
    final now = e.station?.now(DateTime.now());
    final sources = group.map((row) => row.source).toSet();
    final detail = group.length > 1
        ? [
            e.type,
            e.label.year,
            part,
            '${group.length} 个版本',
            sources.join('、'),
          ].where((value) => value.isNotEmpty).join(' · ')
        : e.station != null
        ? '${e.source} · ${now?.title ?? '暂无节目单'}'
        : '${e.detail} · ${e.access.label}';
    return ListTile(
      key: ValueKey(e.id),
      focusNode: index == 0
          ? _first
          : index == _selected
          ? _restore
          : null,
      autofocus: index == 0,
      focusColor: const Color(0xff203d96),
      leading: Text(
        '${index + 1}',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      title: Text(
        group.length == 1 && e.series
            ? '${e.label.title}  ${e.part}'
            : e.label.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Icon(
        group.length > 1
            ? Icons.chevron_right
            : e.open == null
            ? Icons.info_outline
            : Icons.play_circle_outline,
      ),
      onTap: () {
        if (group.length > 1) {
          setState(() => _narrow(group, index));
        } else {
          _info(e);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
          _searchFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.keyK, control: true):
          _searchFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          Navigator.maybePop(context),
    },
    child: PopScope(
      canPop: _back.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _back.isNotEmpty) setState(_up);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: () => Navigator.maybePop(context)),
          title: Text(
            widget.live
                ? '直播'
                : _history
                ? '继续观看'
                : '我的片库',
          ),
          actions: [
            if (!widget.live)
              IconButton(
                tooltip: '继续观看',
                onPressed: _recent,
                icon: const Icon(Icons.history),
              ),
            IconButton(
              tooltip: '家里的资源',
              onPressed: _sources,
              icon: const Icon(Icons.folder_open),
            ),
            IconButton(
              tooltip: '松果助手',
              onPressed: _ask,
              icon: const Icon(Icons.mic),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                TextField(
                  controller: _input,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(() {
                    _online = false;
                    _search();
                  }),
                  onSubmitted: (_) {
                    setState(() {
                      _online = true;
                      _search();
                    });
                    _focus(0, 0);
                  },
                  decoration: InputDecoration(
                    hintText: widget.live ? '搜索频道，如央视五套' : '输入片名，提交后搜索已配置站点',
                    prefixIcon: IconButton(
                      tooltip: '开始检索',
                      icon: const Icon(Icons.search),
                      onPressed: () => setState(() {
                        _online = true;
                        _search();
                      }),
                    ),
                    suffixIcon: IconButton(
                      tooltip: '清空',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() {
                        _input.clear();
                        _search();
                      }),
                    ),
                  ),
                ),
                if (widget.library.demo) const Text('测试模式 · 模拟来源，播放同一段无声测试片'),
                if (_message.isNotEmpty)
                  Semantics(liveRegion: true, child: Text(_message)),
                if (widget.live && widget.library.guideError != null)
                  Text(widget.library.guideError!),
                Expanded(
                  child: ListenableBuilder(
                    listenable: _results,
                    builder: (_, _) {
                      final groups = groupRows(
                        _results.items,
                        byTitle: _back.isEmpty,
                      );
                      return Column(
                        children: [
                          if (_results.pending.isNotEmpty)
                            Row(
                              children: [
                                const Expanded(
                                  child: LinearProgressIndicator(),
                                ),
                                TextButton(
                                  onPressed: () => setState(_results.freeze),
                                  child: const Text('停止搜索'),
                                ),
                              ],
                            ),
                          if (_results.failures.isNotEmpty)
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final s in _results.failures)
                                    TextButton(
                                      onPressed: () => _results.retry(s),
                                      child: Text('${s.name} 失败，重试'),
                                    ),
                                ],
                              ),
                            ),
                          if (groups.isEmpty && _results.pending.isEmpty)
                            Expanded(
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _input.text.isEmpty
                                          ? '还没有可用内容'
                                          : '没有匹配项，请修改关键词。',
                                    ),
                                    FilledButton(
                                      autofocus: true,
                                      onPressed: _sources,
                                      child: const Text('添加来源或载入测试数据'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else
                            Expanded(
                              child: ListView.builder(
                                controller: _scroll,
                                itemCount: groups.length,
                                itemBuilder: (_, i) => _tile(groups[i], i),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
