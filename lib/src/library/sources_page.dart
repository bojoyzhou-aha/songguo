import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nsd/nsd.dart' as nsd;

import 'feeds.dart';
import 'index.dart';
import 'remote.dart';

Future<bool> networkAllowed() async {
  if (!Platform.isAndroid) return true;
  return await const MethodChannel('songguo/system')
          .invokeMethod<bool>('network') ??
      false;
}

class SourcesPage extends StatefulWidget {
  const SourcesPage(this.library, {super.key});
  final Library library;
  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  final _sessions = <nsd.Discovery>[];
  final _seen =
      <String, ({String name, String host, int port, Protocol protocol})>{};
  Timer? _timer;
  int _epoch = 0;
  bool _busy = false;
  bool _looking = false;
  String _note = '';
  String _report = '';
  Library get _library => widget.library;

  @override
  void initState() {
    super.initState();
    unawaited(_discover());
  }

  void _stop() {
    _epoch++;
    _timer?.cancel();
    for (final session in _sessions) {
      unawaited(nsd.stopDiscovery(session).catchError((_) {}));
    }
    _sessions.clear();
    _looking = false;
  }

  Future<void> _discover() async {
    _stop();
    final ticket = _epoch;
    setState(() {
      _looking = true;
      _seen.clear();
      _note = '正在查找家庭网络公告…';
    });
    try {
      if (!await networkAllowed()) throw const FeedError('请在系统设置中允许本地网络访问。');
      if (!mounted || _epoch != ticket) return;
      _timer = Timer(const Duration(seconds: 12), () {
        _stop();
        if (mounted)
          setState(
            () => _note = _seen.isEmpty
                ? '未发现服务，可手动添加。'
                : '发现 ${_seen.length} 个服务',
          );
      });
      await Future.wait([
        for (final protocol in Protocol.values)
          () async {
            final session = await nsd.startDiscovery(
              '_${protocol.name}._tcp',
              ipLookupType: nsd.IpLookupType.any,
            );
            if (!mounted || ticket != _epoch) {
              await nsd.stopDiscovery(session);
              return;
            }
            _sessions.add(session);
            void updated() {
              if (!mounted || ticket != _epoch) return;
              setState(() {
                _seen.removeWhere((_, item) => item.protocol == protocol);
                for (final service in session.services) {
                  final host =
                      service.addresses?.firstOrNull?.address ?? service.host;
                  if (host == null || service.port == null) continue;
                  _seen['$protocol/$host/${service.port}'] = (
                    name: service.name ?? host,
                    host: host,
                    protocol: protocol,
                    port: service.port!,
                  );
                }
              });
            }

            session.addListener(updated);
            updated();
          }(),
      ]);
    } catch (e) {
      if (mounted && _epoch == ticket) {
        if (_sessions.isEmpty) _stop();
        setState(() => _note = e is FeedError ? e.message : '部分发现服务不可用，请手动添加。');
      }
    }
  }

  @override
  void dispose() {
    _stop();
    _library.cancelLoad();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _report = '';
    });
    try {
      await action();
      if (mounted)
        setState(() => _report = '当前片库有 ${_library.local.length} 个条目，可返回检索。');
    } catch (e) {
      if (mounted)
        setState(
          () =>
              _report = e is FeedError ? e.message : '无法读取。请检查网络、目录权限或配置格式后重试。',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _configure() async {
    final config = await showDialog<String>(
      context: context,
      builder: (_) => const _ImportDialog(),
    );
    if (config == null || !mounted) return;
    await _run(() async {
      var source = config;
      if (source.startsWith('https://') || source.startsWith('http://')) {
        final endpoint = webUri(source);
        if (endpoint.scheme == 'http' && !await networkAllowed())
          throw const FeedError('需要本地网络访问权限');
        source = (await fetch(endpoint)).trim();
        if (source.startsWith('#EXTM3U')) {
          await _library.apply(
            FeedConfig(playlist: endpoint),
            playlist: source,
          );
          return;
        }
      }
      if (source.startsWith('#EXTM3U')) {
        await _library.apply(const FeedConfig(), playlist: source);
      } else {
        final config = FeedConfig.parse(source);
        if ([
              config.playlist,
              config.guide,
              config.subtitles,
              ...config.sites.map((s) => s.endpoint),
            ].any((u) => u?.scheme == 'http') &&
            !await networkAllowed())
          throw const FeedError('需要本地网络访问权限');
        await _library.apply(config);
      }
    });
  }

  Future<void> _add([Share? hint]) async {
    final share = await showDialog<Share>(
      context: context,
      builder: (_) => _ShareDialog(hint),
    );
    if (share == null || !mounted) return;
    await _run(() => _library.scan(SharedFolder(share)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('家里的资源')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: _library,
        builder: (_, _) => ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  autofocus: true,
                  onPressed: _busy ? null : () => _add(),
                  icon: const Icon(Icons.add),
                  label: const Text('手动添加共享'),
                ),
                OutlinedButton(
                  onPressed: _looking ? () => setState(_stop) : _discover,
                  child: Text(_looking ? '停止发现' : '重新发现'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _configure,
                  child: const Text('导入配置'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _run(_library.startDemo),
                  child: const Text('载入测试数据'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(_note),
            for (final item in _seen.values)
              ListTile(
                title: Text(item.name),
                subtitle: Text(
                  '${item.protocol.name.toUpperCase()} · ${item.host}:${item.port}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy
                    ? null
                    : () => _add(
                        Share(item.protocol, item.host, item.port, '/', '', ''),
                      ),
              ),
            const Divider(height: 30),
            if (_busy) const LinearProgressIndicator(),
            if (_report.isNotEmpty)
              Semantics(liveRegion: true, child: Text(_report)),
            if (_library.guideError != null) Text(_library.guideError!),
            if (_library.demo)
              const Text('正在使用测试数据。片库、频道、字幕和站点均为模拟，所有画面来自内置无声测试片。'),
            Text(
              '共享 ${_library.folders.length} · 频道 ${_library.stations.length} · 搜索站 ${_library.config.sites.length}',
            ),
            for (final f in _library.folders.values)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(f.share.label),
                      Text(
                        f.offline
                            ? '连接中断，条目已隐藏'
                            : f.scanning
                            ? '正在读取目录…'
                            : '${f.items.length} 个视频',
                      ),
                      Wrap(
                        spacing: 10,
                        children: [
                          if (f.scanning)
                            TextButton(
                              onPressed: () => setState(f.cancel),
                              child: const Text('取消扫描'),
                            )
                          else
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(() => _library.scan(f)),
                              child: Text(f.offline ? '重新连接' : '刷新'),
                            ),
                          TextButton(
                            onPressed: _busy ? null : () => _add(f.share),
                            child: const Text('重新授权'),
                          ),
                          TextButton(
                            onPressed: () => _library.remove(f),
                            child: const Text('移除共享'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            for (final s in _library.config.sites)
              ListTile(
                leading: const Icon(Icons.search),
                title: Text(s.name),
                subtitle: Text(s.endpoint.host),
              ),
            const SizedBox(height: 16),
            const Text('只在本次使用中保留配置、索引和共享账号。移除共享不会删除源文件。导入会替换频道和站点，保留已连接的共享。'),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        _library.clear();
                        setState(() => _report = '已断开全部共享并清除配置。');
                      },
                child: const Text('断开并清除配置'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog();
  @override
  State<_ImportDialog> createState() => _ImportState();
}

class _ImportState extends State<_ImportDialog> {
  final input = TextEditingController();
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> _file() async {
    try {
      final file = await openFile();
      if (file == null) return;
      if (await file.length() > 4194304) throw const FormatException();
      final value = utf8.decode(await file.readAsBytes());
      if (mounted) input.text = value;
    } catch (_) {
      if (mounted) setState(() => error = '请选择 4 MB 以内的 UTF-8 配置文件。');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('导入授权来源'),
    scrollable: true,
    content: SizedBox(
      width: 500,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('支持 JSON 配置、M3U 或配置地址。提交的搜索词将发送到已配置的站点。仅导入可信来源，不要填写密码。'),
          const SizedBox(height: 12),
          TextField(
            controller: input,
            minLines: 2,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: '配置内容或地址',
              errorText: error,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: _file, child: const Text('选择文件')),
      FilledButton(
        onPressed: () => Navigator.pop(context, input.text.trim()),
        child: const Text('确认导入'),
      ),
    ],
  );
}

class _ShareDialog extends StatefulWidget {
  const _ShareDialog(this.hint);
  final Share? hint;
  @override
  State<_ShareDialog> createState() => _ShareState();
}

class _ShareState extends State<_ShareDialog> {
  late Protocol protocol = widget.hint?.protocol ?? Protocol.smb;
  late final host = TextEditingController(text: widget.hint?.host);
  late final port = TextEditingController(text: '${widget.hint?.port ?? 445}');
  late final path = TextEditingController(text: widget.hint?.root ?? '/');
  late final user = TextEditingController(text: widget.hint?.user);
  late final domain = TextEditingController(text: widget.hint?.domain);
  final password = TextEditingController();
  bool busy = false, accepted = false;
  int shown = 100;
  String note = '';
  List<RemoteFile> files = [];
  @override
  void dispose() {
    for (final c in [host, port, path, user, password, domain]) {
      c.dispose();
    }
    super.dispose();
  }

  Share _share() => Share(
    protocol,
    host.text.trim(),
    int.parse(port.text),
    path.text.trim(),
    user.text,
    password.text,
    domain: domain.text,
  );
  Future<void> _submit(bool add) async {
    if (busy) return;
    if (protocol == Protocol.ftp && !accepted) {
      setState(() => note = '请确认 FTP 明文传输风险。');
      return;
    }
    setState(() {
      busy = true;
      shown = 100;
      files = [];
      note = '';
    });
    Remote? remote;
    try {
      final share = _share();
      if (!await networkAllowed()) throw const FeedError('需要本地网络权限。');
      if (!mounted) return;
      if (add && protocol == Protocol.smb && share.root == '/')
        throw const FeedError('请先选择一个共享目录。');
      remote = await Remote.connect(share).timeout(const Duration(seconds: 14));
      final entries = await remote
          .list(share.root)
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (add) {
        Navigator.pop(context, share);
        return;
      }
      setState(() {
        files = entries.where((f) => f.directory || isMovie(f.name)).toList()
          ..sort((a, b) => a.name.compareTo(b.name));
        note = files.isEmpty
            ? '目录为空或没有视频'
            : '共 ${files.length} 项，选择子目录或添加当前目录。';
      });
    } catch (e) {
      if (mounted)
        setState(
          () => note = e is FeedError ? e.message : '无法打开目录，请检查地址、账号和读取权限。',
        );
    } finally {
      try {
        await remote?.close();
      } catch (_) {}
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('连接只读共享'),
    scrollable: true,
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<Protocol>(
            segments: const [
              ButtonSegment(value: Protocol.smb, label: Text('SMB')),
              ButtonSegment(value: Protocol.ftp, label: Text('FTP')),
            ],
            selected: {protocol},
            onSelectionChanged: busy
                ? null
                : (v) => setState(() {
                    protocol = v.first;
                    port.text = protocol == Protocol.smb ? '445' : '21';
                    files = [];
                    password.clear();
                    accepted = false;
                  }),
          ),
          if (protocol == Protocol.ftp)
            CheckboxListTile(
              value: accepted,
              onChanged: (v) => setState(() => accepted = v ?? false),
              title: const Text('FTP 明文传输，仅在隔离网络使用临时账号'),
            ),
          for (final row in [
            (host, '主机名或 IP'),
            (port, '端口'),
            (path, '目录，例如 /Movies'),
            if (protocol == Protocol.smb) (domain, '域（可选）'),
            (user, '账号'),
            (password, '密码'),
          ])
            TextField(
              controller: row.$1,
              enabled: !busy,
              onChanged: (_) {
                if (files.isNotEmpty || note.isNotEmpty)
                  setState(() {
                    files = [];
                    note = '';
                  });
              },
              obscureText: row.$1 == password,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: row.$2),
            ),
          if (busy) const LinearProgressIndicator(),
          if (note.isNotEmpty) Text(note),
          if (path.text != '/')
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      path.text = path.text.substring(
                        0,
                        path.text.lastIndexOf('/').clamp(0, path.text.length),
                      );
                      if (path.text.isEmpty) path.text = '/';
                      _submit(false);
                    },
              child: const Text('上一级'),
            ),
          for (final f in files.take(shown))
            ListTile(
              leading: Icon(f.directory ? Icons.folder : Icons.movie),
              title: Text(f.name),
              onTap: !f.directory
                  ? null
                  : () {
                      path.text = f.path;
                      _submit(false);
                    },
            ),
          if (files.length > shown)
            TextButton(
              onPressed: () => setState(() => shown += 100),
              child: const Text('显示更多'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: busy ? null : () => _submit(false),
        child: const Text('浏览目录'),
      ),
      FilledButton(
        onPressed: busy ? null : () => _submit(true),
        child: const Text('添加当前目录'),
      ),
    ],
  );
}
