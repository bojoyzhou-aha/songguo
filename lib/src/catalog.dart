import 'package:material_ui/material_ui.dart';
import 'package:songguo/src/playback/samples.dart';
import 'package:songguo/src/rust/api.dart';

class CatalogPage extends StatefulWidget {
  const CatalogPage({super.key, this.search = searchCatalog});

  final Future<List<SearchHit>> Function({required String query}) search;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _term = TextEditingController();
  late Future<List<SearchHit>> _hits = widget.search(query: '');

  void _search(String query) {
    final request = widget.search(query: query);
    setState(() {
      _hits = request;
    });
  }

  @override
  void dispose() {
    _term.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // The 1080p TV image exposes a 960 dp viewport at 320 dpi.
    final columns = width >= 900 ? 4 : (width >= 680 ? 3 : 2);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(horizontal: width * .05, vertical: 24),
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
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                ),
                OutlinedButton.icon(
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
                    MaterialPageRoute(builder: (_) => const SamplesPage()),
                  ),
                  label: const Text('播放测试'),
                ),
              ],
            ),
            const SizedBox(height: 32),
            Text(
              '今晚，想看什么？',
              style: TextStyle(
                fontSize: width < 680 ? 28 : 40,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _term,
              textInputAction: TextInputAction.search,
              onChanged: _search,
              decoration: InputDecoration(
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                prefixIcon: const Icon(Icons.search),
                hintText: '片名或类型，例如「海 电影」',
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
            const SizedBox(height: 24),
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
                      children: [for (final item in items) _Card(item: item)],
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
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.item});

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
