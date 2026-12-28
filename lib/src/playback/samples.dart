import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:songguo/src/playback/mpv_probe.dart';
import 'package:songguo/src/playback/source.dart';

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
  const SamplesPage({
    super.key,
    this.open = openMpvProbe,
    this.subtitleService,
  });
  final Uri? subtitleService;

  // A second candidate can be tested against exactly the same asset list.
  final Future<void> Function(BuildContext context, PlaybackSource source) open;

  @override
  State<SamplesPage> createState() => _SamplesPageState();
}

class _SamplesPageState extends State<SamplesPage> {
  final _samples = AssetManifest.loadFromAssetBundle(rootBundle)
      .then((manifest) => sampleAssets(manifest.listAssets()));

  bool _busy = false;
  String? _error;

  Future<void> _open([String? asset]) async {
    if (_busy) return;
    _busy = true;
    setState(() => _error = null);
    PlaybackSource? source;
    try {
      source = asset == null
          ? await PlaybackSource.pick()
          : PlaybackSource.asset(asset);
      if (source != null && source.local)
        source.subtitleService = widget.subtitleService;
      if (source != null && mounted) await widget.open(context, source);
    } on MissingPluginException {
      _error = '此设备不支持系统选片，请使用内置样片。';
    } on PlatformException catch (e) {
      _error = e.code == 'unavailable'
          ? '设备没有文件选择器，请使用内置样片。'
          : '无法读取视频，请重新选择文件并允许访问。';
    } catch (_) {
      _error = '文件不可用，请重新选择。';
    } finally {
      try {
        await source?.release();
      } on PlatformException {
        _error = '关闭文件失败，请返回后重试。';
      }
      _busy = false;
      if (mounted) setState(() {});
    }
  }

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
                  onTap: () => _open(asset),
                ),
              ListTile(
                autofocus: items.isEmpty,
                focusColor: const Color(0xff203d96),
                leading: const Icon(Icons.folder_open),
                title: const Text('打开本地视频'),
                onTap: _open,
              ),
              if (_error != null)
                Semantics(liveRegion: true, child: Text(_error!)),
            ],
          );
        },
      ),
    ),
  );
}
