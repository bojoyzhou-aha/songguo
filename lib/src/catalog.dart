import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:songguo/src/library/browse.dart';
import 'package:songguo/src/library/index.dart';
import 'package:songguo/src/library/sources_page.dart';
import 'package:songguo/src/playback/samples.dart';
import 'package:songguo/src/rust/api.dart';

class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key, this.search = searchCatalog});

  final Future<List<SearchHit>> Function({required String query}) search;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _library = Library();

  Future<void> _browse({bool voice = false, bool live = false}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => LibraryPage(
          _library,
          query: voice || live ? '' : _term.text,
          voice: voice,
          live: live,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _sources() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => SourcesPage(_library)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _about() async {
    var build = '松果 0.2.0 (2)';
    try {
      build =
          await const MethodChannel('songguo/system')
              .invokeMethod<String>('about') ??
          build;
    } catch (_) {}
    if (!mounted) return;
    showAboutDialog(
      context: context,
      applicationName: '松果 3',
      applicationVersion: build,
      children: const [
        Text('家庭影音客户端 · 开发版\n播放引擎 media_kit / libmpv\n无需登录。语音和局域网访问按需开启。'),
      ],
    );
  }

  final _term = TextEditingController();
  final _searchShortcut = FocusNode();
  final _playFocus = FocusNode();
  final _searchFocus = FocusNode();
  final _firstResult = FocusNode();

  void _focusSearch() {
    _searchFocus.requestFocus();
    _term.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _term.text.length,
    );
  }

  late Future<List<SearchHit>> _hits = _request('');

  Future<List<SearchHit>> _request(String query) {
    // A request can fail before the next frame attaches FutureBuilder, or
    // be superseded before a build. FutureBuilder still sees the original error.
    final request = Future.sync(() => widget.search(query: query));
    request.ignore();
    return request;
  }

  void _search(String query) {
    final request = _request(query);
    setState(() {
      _hits = request;
    });
  }

  @override
  void dispose() {
    _library.dispose();
    _searchShortcut.dispose();
    _playFocus.dispose();
    _searchFocus.dispose();
    _firstResult.dispose();
    _term.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // The 1080p TV image exposes a 960 dp viewport at 320 dpi.
    final columns = width >= 900 ? 4 : (width >= 680 ? 3 : 2);
    final page = Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: width * .05, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset('assets/sg3/sg3-icon.png', width: 38),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      '松果',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关于',
                    onPressed: _about,
                    icon: const Icon(Icons.info_outline),
                  ),
                  OutlinedButton.icon(
                    focusNode: _playFocus,
                    style: ButtonStyle(
                      backgroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.focused)
                            ? const Color(0xff203d96)
                            : null,
                      ),
                    ),
                    icon: const Icon(Icons.play_circle_outline),
                    onPressed: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SamplesPage(
                          subtitleService: _library.config.subtitles,
                        ),
                      ),
                    ),
                    label: const Text('播放测试'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '今晚，想看什么？',
                style: TextStyle(
                  fontSize: width < 680 ? 28 : 40,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: _searchShortcut,
                builder: (_, _) => TextField(
                  controller: _term,
                  focusNode: _searchFocus,
                  onSubmitted: (_) {
                    if (_library.local.isNotEmpty ||
                        _library.config.sites.isNotEmpty) {
                      _browse();
                      return;
                    }
                    if (_firstResult.context != null)
                      _firstResult.requestFocus();
                  },
                  textInputAction: TextInputAction.search,
                  onChanged: _search,
                  decoration: InputDecoration(
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    enabledBorder:
                        width >= 900 && _searchShortcut.hasPrimaryFocus
                        ? OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(
                              color: Color(0xff81abff),
                              width: 3,
                            ),
                          )
                        : null,
                    prefixIcon: const Icon(Icons.search),
                    hintText: width >= 900
                        ? '按确定输入片名，或选「松果助手」说话'
                        : '片名或类型，例如「海 电影」',
                    suffixIcon: IconButton(
                      tooltip: '清空搜索',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _term.clear();
                        _search('');
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    onPressed: () => _browse(),
                    icon: const Icon(Icons.video_library),
                    label: const Text('我的片库'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _sources,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('家里的资源'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _browse(live: true),
                    icon: const Icon(Icons.live_tv),
                    label: const Text('直播'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _browse(voice: true),
                    icon: const Icon(Icons.mic),
                    label: const Text('松果助手'),
                  ),
                ],
              ),
              if (_library.demo) const Text('测试模式 · 打开我的片库或直播体验模拟来源'),
              if (_library.local.isNotEmpty)
                ListTile(
                  title: Text(
                    '已接入 ${_library.local.length} 个条目 · ${_library.stations.length} 个频道',
                  ),
                  subtitle: Text(
                    _term.text.isEmpty
                        ? '进入我的片库，浏览作品与播放历史'
                        : '查找「${_term.text}」及已配置站点',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _browse(),
                ),
              const SizedBox(height: 12),
              FutureBuilder<List<SearchHit>>(
                future: _hits,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return TextButton(
                      onPressed: () => _search(_term.text),
                      child: const Text('片库查询失败，点击重试'),
                    );
                  }
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  final items = snapshot.requireData;
                  if (items.isEmpty) {
                    return const Text('没有找到相关作品，试试缩短关键词。');
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '示例片库  ·  ${items.length} 部',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 14),
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: columns,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: 14,
                        mainAxisExtent:
                            (width * .9 - (columns - 1) * 14) / columns * .48 +
                            68,
                        children: [
                          for (final item in items)
                            _Card(
                              key: ValueKey(item.id),
                              item: item,
                              focusNode: item == items.first
                                  ? _firstResult
                                  : null,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '示例作品仅含剧照。实际播放请打开「播放测试」。',
                        style: TextStyle(color: Color(0xffa4b6ce)),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _focusSearch,
      },
      child: Focus(
        autofocus: true,
        focusNode: _searchShortcut,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (node.hasPrimaryFocus &&
              event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
                  event.logicalKey == LogicalKeyboardKey.enter)) {
            _focusSearch();
            return KeyEventResult.handled;
          }
          if (node.hasPrimaryFocus &&
              event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.arrowDown) {
            _playFocus.requestFocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: page,
      ),
    );
  }
}

class _Card extends StatefulWidget {
  const _Card({super.key, required this.item, this.focusNode});

  final SearchHit item;
  final FocusNode? focusNode;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _focused = false;

  void _focus(bool focused) {
    setState(() => _focused = focused);
    if (focused) {
      Scrollable.ensureVisible(context, alignment: .5);
    }
  }

  void _details() {
    final item = widget.item;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(item.title),
        content: Text('${item.genre} · ${item.kind}\n\n示例作品仅含剧照，暂无可播放来源。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('返回片库'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      focusNode: widget.focusNode,
      borderRadius: BorderRadius.circular(12),
      onFocusChange: _focus,
      onTap: _details,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          border: Border.all(
            color: _focused ? const Color(0xff9acaff) : const Color(0x00000000),
            width: 3,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: _Poster(item: widget.item),
      ),
    ),
  );
}

class _Poster extends StatelessWidget {
  const _Poster({required this.item});
  final SearchHit item;

  @override
  Widget build(BuildContext context) {
    final column = item.poster % 2;
    final row = item.poster ~/ 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: 836,
                  height: 941 / 3,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment(column * 2.0 - 1, row - 1.0),
                      minWidth: 1672,
                      maxWidth: 1672,
                      minHeight: 941,
                      maxHeight: 941,
                      child: Image.asset(
                        'assets/sg3/sg3-films.png',
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
        ),
        Text(
          '${item.genre} · ${item.kind}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xffa4b6ce)),
        ),
      ],
    );
  }
}
