import 'index.dart';

enum AgentIntent {
  search,
  refine,
  choose,
  play,
  cancel,
  pause,
  resume,
  next,
  previous,
  guide,
  stop,
  unsupported,
}

class Command {
  const Command(
    this.intent, {
    this.term = '',
    this.rows = const [],
    this.note = '',
  });
  final AgentIntent intent;
  final String term, note;
  final List<Entry> rows;
}

int? ordinal(String s) {
  final n = int.tryParse(s);
  if (n != null) return n;
  int digit(String ch) => '零一二三四五六七八九'.indexOf(ch.replaceAll('两', '二'));
  if (s.length == 1 && s != '十') return digit(s);
  final parts = s.split('十');
  if (parts.length != 2) return null;
  final tens = parts[0].isEmpty ? 1 : digit(parts[0]);
  final units = parts[1].isEmpty ? 0 : digit(parts[1]);
  return tens < 0 || units < 0 ? null : tens * 10 + units;
}

class Assistant {
  static final _order = RegExp(r'^第?([0-9一二三四五六七八九十两]+)(季|集|个|版)(?:那个|的)?$');
  static const _cancel = Command(AgentIntent.cancel, note: '已取消，未执行播放操作。');
  static const _player = {
    '暂停': AgentIntent.pause,
    '暂停播放': AgentIntent.pause,
    '继续': AgentIntent.resume,
    '继续播放': AgentIntent.resume,
    '下一台': AgentIntent.next,
    '上一台': AgentIntent.previous,
    '节目单': AgentIntent.guide,
    '退出播放': AgentIntent.stop,
  };

  /// Only explicit user submissions reach this parser. Responses, titles and
  /// speech partials are never interpreted as instructions.
  Command submit(
    String input,
    List<Entry> current, {
    List<List<Entry>>? visible,
    bool playing = false,
  }) {
    final raw = input.trim().replaceFirst(RegExp(r'[。！!，,？?]+$'), '');
    final text = raw.replaceAll(RegExp(r'\s+'), '');
    if (text.isEmpty ||
        RegExp('取消|算了|停止操作|不用|不要|不想|不看|别播|别放|别看|别打开|别开始|不播|不放|不打开|先别|算啦|停下')
            .hasMatch(text))
      return _cancel;
    if (_player.containsKey(text))
      return playing
          ? Command(_player[text]!)
          : const Command(AgentIntent.unsupported, note: '请先打开播放器。');
    if (playing)
      return const Command(
        AgentIntent.unsupported,
        note: '播放中支持暂停、继续、换台、节目单和退出播放。',
      );
    final play = RegExp(r'^(?:请|帮我)?(?:播放|打开|我想看|放一下)').firstMatch(text);
    final filter = play == null ? text : text.substring(play.end);
    List<Entry>? rows;
    if (['电视剧', '剧集', '电视剧那个', '剧集那个', '剧版', '电视剧版'].contains(filter)) {
      rows = current.where((e) => e.series).toList();
    } else if (['电影', '电影那个', '电影版'].contains(filter)) {
      rows = current.where((e) => e.type == '电影').toList();
    } else if (filter == '直播' || filter == '直播那个') {
      rows = current.where((e) => e.station != null).toList();
    } else if (_order.firstMatch(filter) case final match?) {
      final number = ordinal(match[1]!);
      if (number == null || number < 1)
        return const Command(AgentIntent.unsupported, note: '请说有效的序号。');
      final groups =
          visible ??
          [
            for (final e in current) [e],
          ];
      rows = switch (match[2]) {
        '季' =>
          current.where((e) => e.series && e.label.season == number).toList(),
        '集' =>
          current.where((e) => e.series && e.label.episode == number).toList(),
        '版' => number <= current.length ? [current[number - 1]] : [],
        _ => number <= groups.length ? groups[number - 1] : [],
      };
    } else if (play != null && (filter.isEmpty || filter == '这个')) {
      rows = current;
    } else if (play != null) {
      final exact = current
          .where(
            (e) => [
              e.label.title,
              ...e.aliases,
            ].any((name) => normalize(name) == normalize(filter)),
          )
          .toList();
      if (exact.isNotEmpty) rows = exact;
    }
    if (rows == null) {
      final query = raw
          .replaceFirst(
            RegExp(r'^(?:请|帮我)?(?:找一下|搜一下|搜索|查找|找|搜|播放|打开|我想看|放一下)\s*'),
            '',
          )
          .trim();
      if (query.isEmpty) return _cancel;
      return Command(
        AgentIntent.search,
        term: query,
        note: play == null ? '' : '请确认检索结果后播放。',
      );
    }
    if (rows.isEmpty)
      return const Command(AgentIntent.unsupported, note: '当前候选里没有这一项，请换个条件。');
    if (play != null && rows.length == 1 && rows.single.open != null)
      return Command(AgentIntent.play, rows: rows);
    return Command(
      rows.length == 1 ? AgentIntent.choose : AgentIntent.refine,
      rows: rows,
      note: play != null ? '请确认版本和播放权限。' : '已筛选 ${rows.length} 个候选。',
    );
  }
}

List<List<Entry>> groupRows(List<Entry> rows, {bool byTitle = false}) {
  final groups = <String, List<Entry>>{};
  for (final item in rows) {
    (groups[item.group] ??= []).add(item);
  }
  if (byTitle || groups.length > 1) return groups.values.toList();
  if (rows.isEmpty) return [];
  if (rows.first.series) {
    for (final by in <int Function(Entry)>[
      (e) => e.label.season,
      (e) => e.label.episode,
    ]) {
      final parts = <int, List<Entry>>{};
      for (final item in rows) {
        (parts[by(item)] ??= []).add(item);
      }
      if (parts.length > 1) return parts.values.toList();
    }
  }
  return [
    for (final item in rows) [item],
  ];
}
