import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:smb_connect/smb_connect.dart';

enum Protocol { smb, ftp }

class Share {
  Share(
    this.protocol,
    this.host,
    this.port,
    String root,
    this.user,
    this.password, {
    this.domain = '',
  }) : root = cleanPath(root) {
    if (host.isEmpty ||
        host.contains(RegExp(r'[/\\@\s]')) ||
        port < 1 ||
        port > 65535 ||
        [
          host,
          user,
          domain,
          password,
        ].any((v) => v.contains(RegExp(r'[\x00\r\n]')))) {
      throw const FormatException('主机、端口或账号无效');
    }
  }
  final Protocol protocol;
  final String host, root, user, password, domain;
  final int port;
  String get label => '${protocol.name.toUpperCase()} · $host:$port$root';
  String get key =>
      jsonEncode([protocol.name, host.toLowerCase(), port, root, domain, user]);
  Share at(String path) =>
      Share(protocol, host, port, path, user, password, domain: domain);
}

String cleanPath(String raw) {
  final parts = raw.replaceAll('\\', '/').split('/').where((p) => p.isNotEmpty);
  if (parts.any(
    (p) => p == '..' || p == '.' || p.contains(RegExp(r'[\x00\r\n]')),
  )) {
    throw const FormatException('无效目录');
  }
  return '/${parts.join('/')}';
}

class RemoteFile {
  const RemoteFile(this.path, this.size, this.directory);
  final String path;
  final int size;
  final bool directory;
  String get name => path.split('/').last;
}

const _limit = Duration(seconds: 12);

abstract class Remote {
  Future<List<RemoteFile>> list(String path);
  Stream<List<int>> read(RemoteFile file, int start, int end);
  Future<bool> canSeek() async => true;
  Future<void> close();

  static Future<Remote> connect(Share share) async {
    if (share.protocol == Protocol.ftp) return _Ftp.connect(share);
    return _Smb.connect(share);
  }
}

class _Smb extends Remote {
  _Smb(this.session);
  final SmbConnect session;
  static Future<Remote> connect(Share s) async {
    // smb_connect uses 445 internally. Scope a custom port to this session only.
    final outer = Zone.current;
    final smb = await IOOverrides.runZoned(
      () => SmbConnect.connectAuth(
        host: s.host,
        username: s.user,
        password: s.password,
        domain: s.domain,
      ),
      socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) =>
          outer.run(() => Socket.connect(host, s.port, timeout: _limit)),
    );
    return _Smb(smb);
  }

  @override
  Future<List<RemoteFile>> list(String path) async {
    final files = path == '/'
        ? await session.listShares()
        : await session.listFiles(await session.file(path));
    return [
      for (final f in files)
        if (f.name.isNotEmpty && !f.name.endsWith(r'$'))
          RemoteFile(
            cleanPath('$path/${f.name}'),
            f.size,
            f.isDirectory() || path == '/',
          ),
    ];
  }

  @override
  Stream<List<int>> read(RemoteFile file, int start, int end) async* {
    final input = await session.file(file.path);
    if (!input.isExists || input.size != file.size)
      throw const FileSystemException('请刷新共享');
    yield* await session.openRead(input, start, end);
  }

  @override
  Future<void> close() async {
    await session.close();
  }
}

/// Only read commands. Data connections always target the control peer.
class _Ftp extends Remote {
  _Ftp(this.socket)
    : lines = StreamIterator(
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
  final Socket socket;
  final StreamIterator<String> lines;
  Socket? data;
  static Future<_Ftp> connect(Share s) async {
    final ftp = _Ftp(await Socket.connect(s.host, s.port, timeout: _limit));
    try {
      await ftp.expect(null, {220});
      final user = await ftp.expect(
        'USER ${s.user.isEmpty ? 'anonymous' : s.user}',
        {230, 331},
      );
      if (user.startsWith('331')) await ftp.expect('PASS ${s.password}', {230});
      await ftp.expect('TYPE I', {200});
      return ftp;
    } catch (_) {
      await ftp.close();
      rethrow;
    }
  }

  Future<String> reply(String? cmd) async {
    if (cmd != null) {
      if (cmd.contains(RegExp(r'[\r\n\x00]'))) throw const FormatException();
      socket.add(utf8.encode('$cmd\r\n'));
      await socket.flush();
    }
    String? code;
    for (int i = 0; i < 128; i++) {
      if (!await lines.moveNext().timeout(_limit)) break;
      final line = lines.current;
      if (line.length < 3) continue;
      code ??= line.substring(0, 3);
      if (line.startsWith('$code ') || line == code) return line;
    }
    throw const SocketException('FTP 响应异常');
  }

  Future<String> expect(String? cmd, Set<int> codes) async {
    final result = await reply(cmd);
    final code = int.tryParse(result.substring(0, 3));
    if (!codes.contains(code)) throw FileSystemException('FTP 请求失败 $code');
    return result;
  }

  @override
  Future<bool> canSeek() async => (await reply('REST 0')).startsWith('350');
  Future<Socket> passive() async {
    final epsv = await reply('EPSV');
    int port;
    if (epsv.startsWith('229')) {
      port = int.parse(RegExp(r'\(\|\|\|(\d+)\|\)').firstMatch(epsv)![1]!);
    } else {
      final pasv = await expect('PASV', {227});
      final m = RegExp(r'(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)')
          .firstMatch(pasv)!;
      port = int.parse(m[5]!) * 256 + int.parse(m[6]!);
    }
    if (port < 1024 || port > 65535) throw const FormatException();
    return data = await Socket.connect(
      socket.remoteAddress,
      port,
      timeout: _limit,
    );
  }

  @override
  Future<List<RemoteFile>> list(String path) async {
    final directory = cleanPath(path);
    for (final cmd in ['MLSD', 'LIST']) {
      final input = await passive();
      try {
        final header = await reply('$cmd $directory');
        if (cmd == 'MLSD' && RegExp(r'^50[0124]').hasMatch(header)) continue;
        if (!header.startsWith('150') && !header.startsWith('125'))
          throw const FileSystemException('FTP 目录无法访问');
        final text = await bytesLimited(input, 4 * 1024 * 1024);
        await expect(null, {226, 250});
        return ftpListing(directory, text);
      } finally {
        input.destroy();
      }
    }
    throw const FileSystemException();
  }

  @override
  Stream<List<int>> read(RemoteFile file, int start, int end) async* {
    final input = await passive();
    try {
      if (start > 0) await expect('REST $start', {350});
      await expect('RETR ${cleanPath(file.path)}', {125, 150});
      var remaining = end - start;
      await for (final chunk in input.timeout(_limit)) {
        yield Uint8List.sublistView(chunk, 0, min(remaining, chunk.length));
        remaining -= chunk.length;
        if (remaining <= 0) {
          if (end == file.size) await expect(null, {226, 250});
          return;
        }
      }
      if (remaining > 0) throw const SocketException('文件提前结束');
    } finally {
      input.destroy();
    }
  }

  @override
  Future<void> close() async {
    data?.destroy();
    socket.destroy();
    await lines.cancel();
  }
}

List<RemoteFile> ftpListing(String parent, String data) {
  final files = <RemoteFile>[];
  for (final line in const LineSplitter().convert(data)) {
    String name;
    int size;
    bool directory;
    final unix = RegExp(
      r'^([d-])\S+\s+\d+\s+\S+\s+\S+\s+(\d+)\s+\S+\s+\S+\s+\S+ (.+)$',
    ).firstMatch(line);
    if (unix != null) {
      directory = unix[1] == 'd';
      size = int.parse(unix[2]!);
      name = unix[3]!;
    } else {
      final split = line.indexOf(' ');
      if (split < 1) continue;
      final meta = line.substring(0, split).toLowerCase();
      if (!meta.contains('type=dir;') && !meta.contains('type=file;')) continue;
      name = line.substring(split + 1);
      directory = meta.contains('type=dir;');
      size =
          int.tryParse(RegExp(r'size=(\d+);').firstMatch(meta)?[1] ?? '') ?? 0;
    }
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains(RegExp(r'[/\\\r\n\x00]')))
      continue;
    files.add(RemoteFile(cleanPath('$parent/$name'), size, directory));
  }
  return files;
}

Future<String> bytesLimited(Stream<List<int>> input, int maxSize) async {
  final buffer = BytesBuilder(copy: false);
  await for (final chunk in input.timeout(_limit)) {
    if (buffer.length + chunk.length > maxSize)
      throw const FormatException('内容过大');
    buffer.add(chunk);
  }
  return utf8.decode(buffer.takeBytes());
}

(int, int)? byteRange(String? header, int size) {
  if (header == null) return (0, size);
  final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header);
  if (m == null || (m[1]!.isEmpty && m[2]!.isEmpty)) return null;
  final a = m[1]!.isEmpty ? 0 : int.tryParse(m[1]!);
  final b = m[2]!.isEmpty ? size : int.tryParse(m[2]!);
  if (a == null || b == null) return null;
  final start = m[1]!.isEmpty ? max(0, size - b) : a;
  final end = m[1]!.isEmpty || b >= size ? size : b + 1;
  return start < end ? (start, end) : null;
}

/// A one-file, session-only URI for libmpv. No credentials in playlist URLs.
class ReadLease {
  ReadLease._(this._server, this.file, this.connect, this.seekable);
  final HttpServer _server;
  final RemoteFile file;
  final Future<Remote> Function() connect;
  final bool seekable;
  final _active = <Remote>{};
  bool _closed = false;
  final _key = base64Url.encode(
    List.generate(24, (_) => Random.secure().nextInt(256)),
  );
  String get uri => 'http://127.0.0.1:${_server.port}/$_key';
  static Future<ReadLease> open(
    RemoteFile file,
    Future<Remote> Function() connect, {
    required bool seekable,
  }) async {
    if (file.size <= 0) throw const FileSystemException('文件为空');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final lease = ReadLease._(server, file, connect, seekable);
    server.listen(lease._serve);
    return lease;
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    Remote? remote;
    try {
      if (_closed ||
          request.uri.path != '/$_key' ||
          !['GET', 'HEAD'].contains(request.method)) {
        response.statusCode = 404;
        return;
      }
      final header = request.headers.value('range');
      final range = byteRange(header, file.size);
      if (range == null || (!seekable && range.$1 != 0)) {
        response.statusCode = 416;
        response.headers.set('Content-Range', 'bytes */${file.size}');
        return;
      }
      final (start, end) = range;
      response.headers.set('Accept-Ranges', seekable ? 'bytes' : 'none');
      response.headers.contentType = ContentType.binary;
      if (header != null && seekable) {
        response.statusCode = 206;
        response.headers.set(
          'Content-Range',
          'bytes $start-${end - 1}/${file.size}',
        );
      }
      if (request.method == 'GET') {
        remote = await connect().timeout(_limit);
        if (_closed) return;
        _active.add(remote);
      }
      response.contentLength = end - start;
      if (remote != null)
        await response.addStream(remote.read(file, start, end).timeout(_limit));
    } catch (_) {
      try {
        response.statusCode = 502;
      } catch (_) {}
    } finally {
      if (remote != null) {
        _active.remove(remote);
        try {
          await remote.close();
        } catch (_) {}
      }
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    _closed = true;
    await _server.close(force: true);
    for (final remote in _active.toList()) {
      try {
        await remote.close();
      } catch (_) {}
    }
  }
}
