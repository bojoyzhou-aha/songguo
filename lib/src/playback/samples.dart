import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:songguo/src/playback/mpv_probe.dart';

List<String> sampleAssets(Iterable<String> names) =>
    names
        .where(
          (key) => RegExp(
            r'^assets/samples/[^/]+\.(mp4|mkv)$',
            caseSensitive: false,
          ).hasMatch(key),
        )
        .toList()
      ..sort();

class SamplesPage extends StatefulWidget {
  const SamplesPage({super.key, this.open = openMpvProbe});

  // A second candidate can be tested against exactly the same asset list.
  final Future<void> Function(BuildContext context, String asset) open;

  @override
  State<SamplesPage> createState() => _SamplesPageState();
}

class _SamplesPageState extends State<SamplesPage> {
  final _samples = AssetManifest.loadFromAssetBundle(rootBundle)
      .then((manifest) => sampleAssets(manifest.listAssets()));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('播放测试')),
    body: SafeArea(
      child: FutureBuilder<List<String>>(
        future: _samples,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('样片清单读取失败，请重新构建应用。'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.requireData;
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('本地样片', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              if (items.isEmpty)
                const Text(
                  '暂未打包样片。将有使用权的 MP4 或 MKV 短片放入 assets/samples/ 后重新构建。',
                ),
              for (final asset in items)
                ListTile(
                  autofocus: asset == items.first,
                  focusColor: const Color(0xff203d96),
                  leading: const Icon(Icons.play_arrow),
                  title: Text(asset.split('/').last),
                  onTap: () => widget.open(context, asset),
                ),
            ],
          );
        },
      ),
    ),
  );
}
