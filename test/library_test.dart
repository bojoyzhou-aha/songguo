import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songguo/src/library/assistant.dart';
import 'package:songguo/src/library/feeds.dart';
import 'package:songguo/src/library/index.dart';
import 'package:songguo/src/library/remote.dart';
import 'package:songguo/src/playback/source.dart';
import 'package:songguo/src/rust/frb_generated.dart';

class MemoryPrefs implements SharedPreferencesAsync {
  final values = <String, int>{};
  @override
  Future<int?> getInt(String key) async => values[key];
  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  Future<Set<String>> getKeys({Set<String>? allowList}) async =>
      values.keys.toSet();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MemoryFolder extends Remote {
  MemoryFolder(this.files);
  List<RemoteFile> files;
  bool offline = false;
  @override
  Future<void> close() async {}
  @override
  Future<List<RemoteFile>> list(String path) async {
    if (offline) throw const SocketException('offline');
    return files;
  }

  @override
  Stream<List<int>> read(RemoteFile file, int start, int end) async* {
    yield [for (var i = start; i < end; i++) i];
  }
}

Entry item(
  String title, {
  int season = 0,
  int episode = 0,
  String version = '标清',
  String access = 'play',
}) => feedEntry(
  {
    'title': title,
    'year': '2025',
    'season': season,
    'episode': episode,
    'version': version,
    'access': access,
    'authorized': true,
    'url': 'https://example.invalid/test.mp4',
    'aliases': ['来信'],
  },
  '片库',
  null,
);
void main() {
  setUpAll(() async {
    await RustLib.init();
  });
  tearDownAll(RustLib.dispose);
  test(
    'resume distinguishes cuts and episodes and keeps explicit rewinds',
    () async {
      final prefs = MemoryPrefs();
      final store = ResumeStore(prefs);
      final hd = item("剧集", episode: 1, version: "HD").id;
      final cut = item("剧集", episode: 1, version: "Cut").id;
      final next = item("剧集", episode: 2, version: "HD").id;
      const duration = Duration(minutes: 10);
      await store.write(hd, const Duration(seconds: 130), duration);
      await store.write(hd, const Duration(seconds: 20), duration);
      expect(await store.read(hd), 20000);
      expect(await store.read(cut), 0);
      expect(await store.read(next), 0);
      expect(await store.keys(), {hd});
      await store.write(hd, duration, duration, completed: true);
      expect(await store.keys(), isEmpty);
    },
  );

  test('agent scopes follow-up choices to the latest visible rows', () {
    final agent = Assistant();
    final choices = [
      item('海岸来信'),
      item('海岸来信', season: 1, episode: 1),
      item('海岸来信', season: 1, episode: 2),
      item('海岸来信', season: 1, episode: 2, version: '高清'),
    ];
    expect(agent.submit('找海岸来信', []).term, '海岸来信');
    final shows = agent.submit('电视剧那个', choices);
    expect(shows.rows.length, 3);
    final second = agent.submit('第二集', shows.rows);
    expect(second.rows.length, 2);
    final result = agent.submit(
      '第二个',
      second.rows,
      visible: groupRows(second.rows),
    );
    expect(result.rows.single.label.edition, '高清');
    expect(result.intent, AgentIntent.choose);
    expect(agent.submit('播放', result.rows).intent, AgentIntent.play);
    expect(agent.submit('播放', second.rows).intent, AgentIntent.refine);
    expect(agent.submit('第三个', second.rows).intent, AgentIntent.unsupported);
    expect(agent.submit('第二部', choices).intent, AgentIntent.search);
    expect(agent.submit('第十二集', choices).intent, AgentIntent.unsupported);
    expect(ordinal('二十四'), 24);
    expect(choices.first.matches('来信 电影'), isTrue);
    expect(choices.last.matches('海岸 高清'), isTrue);
  });

  test('negative, unsupported and untrusted text never start playback', () {
    final agent = Assistant();
    final rows = [item('播放第三个')];
    for (final input in ['别播放', '取消', '不要打开第二个', '不播放', '先别看', '别打开第二个', '']) {
      expect(agent.submit(input, rows).intent, AgentIntent.cancel);
    }
    expect(agent.submit('找播放第三个', rows).intent, AgentIntent.search);
    expect(agent.submit('暂停', rows, playing: true).intent, AgentIntent.pause);
    expect(
      agent.submit('播放第二个', rows, playing: true).intent,
      AgentIntent.unsupported,
    );
    for (final access in [
      'vip',
      'external',
      'login',
      'preview',
      'clue',
      '???',
    ]) {
      final entry = item('测试', access: access);
      expect(entry.open, isNull);
      expect(agent.submit('播放', [entry]).intent, isNot(AgentIntent.play));
    }
    expect(
      feedEntry(
        {'title': '测试', 'access': 'play', 'url': 'https://example.invalid'},
        'A',
        null,
      ).open,
      isNull,
    );
    expect(() => webUri('file:///private'), throwsFormatException);
    expect(() => webUri('https://u:p@example.invalid'), throwsFormatException);
    expect(() => webUri('javascript:void(0)'), throwsFormatException);
  });

  test(
    'playlist groups backup URLs, handles Chinese station aliases and history',
    () {
      final channels = parsePlaylist(
        '#EXTM3U\n#EXTINF:-1 tvg-id="5",CCTV-5\n1.m3u8\n#EXTINF:-1 tvg-id="5",CCTV-5\n2.m3u8\n#EXTINF:-1,湖南卫视\n3.m3u8',
        base: Uri.https('example.invalid', '/tv/list'),
      );
      expect(channels.length, 2);
      expect(channels.first.matches('央视五套'), isTrue);
      final tv = Lineup(channels, 0);
      expect(tv.backup(), isTrue);
      expect(tv.uri.path, '/tv/2.m3u8');
      expect(tv.backup(), isFalse);
      tv.select(-1);
      expect(tv.index, 1);
      expect(tv.line, 0);
      tv.select(tv.previous!);
      expect(tv.index, 0);
      expect(
        () => parsePlaylist('#EXTINF:-1,坏链\nfile:///bad'),
        throwsFormatException,
      );
    },
  );

  test('XMLTV midnight and exclusive end in Beijing time', () {
    final s = Station('c', '电视', '直播');
    s.programmes = parseGuide(
      '<tv><programme channel="c" start="20261227235000 +0800" stop="20261228001000 +0800"><title>甲</title></programme><programme channel="c" start="20261227161000 +0000" stop="20261227170000 +0000"><title>乙</title></programme></tv>',
    )['c']!;
    final time = DateTime.utc(2026, 12, 27, 16);
    expect(s.now(time)?.title, '甲');
    expect(s.next(time)?.title, '乙');
    expect(s.now(time)?.time, '23:50 – 00:10');
    expect(s.now(time.add(const Duration(minutes: 10)))?.title, '乙');
  });

  test('sidecar boundary and language order', () {
    expect(adjacent('剧.S01E01.mkv', '剧.S01E01.zh.srt'), isTrue);
    expect(adjacent('剧.S01E01.mkv', '剧.S01E010.srt'), isFalse);
    expect(adjacent('剧.S01E01.mkv', '剧.S02E01.srt'), isFalse);
    expect(adjacent('电影.mp4', '电影.预告.srt'), isFalse);
    expect(['双语', 'zh-Hans', '繁体', 'en'].map(subtitleRank), [0, 1, 2, 3]);
  });

  test(
    'rescan replaces old entries, handles offline and revoke in isolation',
    () async {
      final library = Library();
      final remote = MemoryFolder([
        const RemoteFile('/家/海 岸.S02E03.1080p.mkv', 52, false),
        const RemoteFile('/家/海 岸.S02E03.1080p.zh.srt', 12, false),
      ]);
      final share = Share(Protocol.smb, 'localhost', 445, '/家', 'guest', '');
      final folder = SharedFolder(share, connect: (_) async => remote);
      await library.scan(folder);
      expect(library.local.single.label.episode, 3);
      expect(library.local.single.label.season, 2);
      final old = library.local.single;
      final playable = await old.open!();
      expect(playable.captions.length, 1);
      await playable.release();
      await expectLater(
        fetch(Uri.parse(playable.uri)),
        throwsA(isA<SocketException>()),
      );
      await library.scan(folder);
      expect(library.local.single.id, old.id);
      remote.files = [const RemoteFile('/家/改名.mkv', 52, false)];
      await library.scan(folder);
      expect(library.local.single.label.title, '改名');
      await expectLater(old.open!(), throwsA(isA<FeedError>()));
      library.imported = [item('离线可用')];
      remote.offline = true;
      await expectLater(library.scan(folder), throwsA(isA<SocketException>()));
      expect(folder.offline, isTrue);
      expect(library.local.single.label.title, '离线可用');
      remote.offline = false;
      await library.scan(folder);
      expect(library.local.length, 2);
      library.remove(folder);
      expect(library.local.length, 1);
      library.dispose();
    },
  );

  test(
    'real loopback range reads reject unrelated paths and invalid seeks',
    () async {
      final file = const RemoteFile('/片 名.mp4', 12, false);
      final lease = await ReadLease.open(
        file,
        () async => MemoryFolder([]),
        seekable: true,
      );
      final http = HttpClient()..findProxy = (_) => 'DIRECT';
      try {
        final uri = Uri.parse(lease.uri);
        final head = await (await http.headUrl(uri)).close();
        expect(head.contentLength, 12);
        expect(head.headers.value('Accept-Ranges'), 'bytes');
        await head.drain<void>();
        final request = await http.getUrl(uri);
        request.headers.set('Range', 'bytes=2-5');
        final response = await request.close();
        expect(response.statusCode, 206);
        expect(response.headers.value('Content-Range'), 'bytes 2-5/12');
        expect(await response.expand((c) => c).toList(), [2, 3, 4, 5]);
        expect(
          (await (await http.getUrl(
            uri.replace(path: '/guess'),
          )).close()).statusCode,
          404,
        );
        expect(byteRange('bytes=-2', 12), (10, 12));
        expect(byteRange('bytes=12-', 12), isNull);
        expect(byteRange('bytes=3-1', 12), isNull);
        expect(byteRange('bytes=0-1,3-5', 12), isNull);
      } finally {
        http.close(force: true);
        await lease.close();
      }
    },
  );

  test(
    'sequential shares reject seeking without opening a connection',
    () async {
      final lease = await ReadLease.open(
        const RemoteFile('/片.mp4', 12, false),
        () => throw StateError('must not connect'),
        seekable: false,
      );
      final http = HttpClient()..findProxy = (_) => 'DIRECT';
      try {
        final request = await http.getUrl(Uri.parse(lease.uri));
        request.headers.set('Range', 'bytes=3-');
        final response = await request.close();
        expect(response.statusCode, 416);
        expect(response.headers.value('Content-Range'), 'bytes */12');
        await response.drain<void>();
      } finally {
        http.close(force: true);
        await lease.close();
      }
    },
  );

  test('isolated FTP control and data sockets list Unicode files and seek with REST', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final commands = <String>[];
    server.listen((socket) async {
      ServerSocket? data;
      socket.write('220 ready\r\n');
      await for (final command
          in socket
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final verb = command.split(' ').first;
        commands.add(verb);
        switch (verb) {
          case 'USER':
            socket.write('331 password\r\n');
          case 'PASS':
            socket.write(
              command == 'PASS wrong' ? '530 denied\r\n' : '230 ok\r\n',
            );
          case 'TYPE':
            socket.write('200 binary\r\n');
          case 'REST':
            socket.write('350 ready\r\n');
          case 'EPSV':
            data = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
            socket.write('229 Extended Passive Mode (|||${data.port}|)\r\n');
          case 'MLSD':
          case 'RETR':
            socket.write('150 data\r\n');
            final stream = await data!.first;
            stream.add(
              utf8.encode(
                verb == 'MLSD' ? 'type=file;size=5; 片 名.mp4\r\n' : '345',
              ),
            );
            await stream.close();
            await data.close();
            socket.write('226 done\r\n');
        }
      }
      socket.destroy();
    });
    final share = Share(
      Protocol.ftp,
      '127.0.0.1',
      server.port,
      '/',
      'fixture',
      '',
    );
    await expectLater(
      Remote.connect(
        Share(Protocol.ftp, '127.0.0.1', server.port, '/', 'fixture', 'wrong'),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(commands, ['USER', 'PASS']);
    final ftp = await Remote.connect(share);
    try {
      final files = await ftp.list('/');
      expect(files.single.name, '片 名.mp4');
      expect(await ftp.canSeek(), isTrue);
      expect(await bytesLimited(ftp.read(files.single, 2, 5), 3), '345');
      expect(commands, containsAll(['REST', 'MLSD', 'RETR']));
      expect(() => cleanPath('/a/../b'), throwsFormatException);
    } finally {
      await ftp.close();
      await server.close();
    }
  });

  test('two configured HTTP sources return real JSON, reject late results and retry failure', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final base = 'http://127.0.0.1:${server.port}';
    final lateReply = Completer<void>();
    bool fail = true;
    final seen = <String, String>{};
    server.listen((req) async {
      final q = req.uri.queryParameters['q'] ?? '';
      if (q == '旧') await lateReply.future;
      if (req.uri.path == '/b' && fail && q == '新') {
        req.response.statusCode = 503;
      } else if (req.uri.path == '/subs') {
        seen.addAll(req.uri.queryParameters);
        req.response.add(
          utf8.encode(
            jsonEncode({
              'items': [
                {
                  'name': '简中',
                  'url': '$base/sub.srt',
                  'season': 1,
                  'episode': 2,
                },
                {
                  'name': '错集',
                  'url': '$base/no.srt',
                  'season': 1,
                  'episode': 3,
                },
              ],
            }),
          ),
        );
      } else {
        req.response.add(
          utf8.encode(
            jsonEncode({
              'items': [
                {'title': q, 'id': '1', 'access': 'login'},
              ],
            }),
          ),
        );
      }
      await req.response.close();
    });
    final lib = Library();
    final results = Results(lib);
    Future<void> settle() async {
      for (var i = 0; i < 200 && results.pending.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(results.pending, isEmpty);
    }

    try {
      await lib.apply(
        FeedConfig.parse(
          jsonEncode({
            'sites': [
              for (final id in ['a', 'b'])
                {'name': id, 'endpoint': '$base/$id'},
            ],
          }),
        ),
      );
      results.search('旧');
      results.search('新');
      await settle();
      expect(results.failures.single.name, 'b');
      fail = false;
      await results.retry(results.failures.single);
      lateReply.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(results.items.map((e) => e.source), ['a', 'b']);
      expect(results.items.every((e) => e.label.title == '新'), isTrue);
      for (final q in ['海岸来信', '星海以外', '雪线之上']) {
        results.search(q);
        await settle();
        expect(results.items.length, 2);
      }
      expect(seen, isEmpty);
      final matches = await searchCaptions(
        Uri.parse('$base/subs'),
        '海岸来信',
        '2025',
        1,
        2,
      );
      expect(matches.single.name, '简中');
      expect(
        seen.keys,
        unorderedEquals(['title', 'year', 'season', 'episode']),
      );
    } finally {
      results.dispose();
      lib.dispose();
      await server.close(force: true);
    }
  });
}
