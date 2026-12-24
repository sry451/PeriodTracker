import 'dart:math' as math;
import 'dart:convert';

DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
String iso(DateTime d) => day(d).toIso8601String().substring(0, 10);
String md(DateTime d) => '${d.month}月${d.day}日';
DateTime monthShift(DateTime d, int n) {
  final m = DateTime.utc(d.year, d.month + n);
  return DateTime.utc(
    m.year,
    m.month,
    math.min(d.day, DateTime.utc(m.year, m.month + 1, 0).day),
  );
}

double median(List<int> xs) {
  final s = [...xs]..sort();
  return (s[(s.length - 1) ~/ 2] + s[s.length ~/ 2]) / 2;
}

class Entry {
  final DateTime date;
  final String kind, note;
  final bool gap;
  Entry(DateTime d, this.kind, [this.note = '', this.gap = false])
    : date = day(d);
  String get key => '${iso(date)}|$kind';
  Map<String, dynamic> toJson() => {
    'date': iso(date),
    'kind': kind,
    'note': note,
    'gap': gap,
  };
  factory Entry.fromJson(Map<String, dynamic> j) {
    final raw = j['date'] as String;
    final date = DateTime.parse(raw);
    if (iso(date) != raw || !kinds.contains(j['kind']))
      throw const FormatException('记录格式无效');
    return Entry(date, j['kind'], j['note'] as String, j['gap'] as bool);
  }
}

const kinds = ['月经开始', '待确认', '最后出血日', '经量', '疼痛', '用药', '就诊', '备注'];
List<Entry> starts(List<Entry> es, DateTime today) =>
    es.where((e) => e.kind == kinds.first && !e.date.isAfter(today)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
List<int> intervals(List<Entry> s) => [
  for (int i = 1; i < s.length; i++)
    if (!s[i].gap) s[i].date.difference(s[i - 1].date).inDays,
];
List<int> review(List<Entry> es, DateTime now, int months) => intervals(
  starts(
    es,
    now,
  ).where((e) => e.date.isAfter(monthShift(now, -months))).toList(),
);

class Forecast {
  final DateTime center;
  final DateTime? low, high;
  Forecast(this.center, this.low, this.high);
}

List<Forecast> forecast(
  List<Entry> es,
  DateTime now, {
  int duration = 7,
  DateTime? until,
}) {
  final s = starts(es, now), result = <Forecast>[];
  if (s.isEmpty) return result;
  final lastGap = s.lastIndexWhere((e) => e.gap);
  final g = intervals(s.sublist(math.max(lastGap, 0)));
  if (g.length < 3) return result;
  final recent = g.sublist(math.max(0, g.length - 12))..sort();
  final typical = median(recent).round(),
      anchor = s.last.date,
      end = until ?? monthShift(now, 6);
  if (typical < 1) return result;
  final lo = recent.length == 12 ? recent[1] : recent.first,
      hi = recent.length == 12 ? recent[10] : recent.last;
  // A missed next period needs confirmation before projecting another cycle.
  if (anchor.add(Duration(days: hi)).isBefore(now)) return result;
  for (var k = 1; ; k++) {
    final start = anchor.add(Duration(days: lo + (k - 1) * typical));
    if (start.isAfter(end)) break;
    result.add(Forecast(start, start, start.add(Duration(days: duration - 1))));
  }
  return result;
}

String exportText(List<Entry> entries) {
  final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));
  return [
        '经记记录 v1',
        for (final entry in sorted) '@记录 ${jsonEncode(entry.toJson())}',
      ].join('\n') +
      '\n';
}

enum PeriodDay { none, recorded, expected }

// A known start also anchors the remaining days of this period, even when
// there is not enough history to forecast the next cycle.
PeriodDay periodDay(
  List<Entry> entries,
  DateTime target,
  DateTime today,
  int duration,
) {
  final periods = starts(entries, today);
  for (var i = 0; i < periods.length; i++) {
    final start = periods[i].date;
    final next = i + 1 < periods.length ? periods[i + 1].date : null;
    if (target.isBefore(start) || (next != null && !target.isBefore(next)))
      continue;
    final ends =
        entries
            .where(
              (e) =>
                  e.kind == '最后出血日' &&
                  !e.date.isBefore(start) &&
                  (next == null || e.date.isBefore(next)),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final end = ends.isEmpty
        ? start.add(Duration(days: duration - 1))
        : ends.first.date;
    if (target.isAfter(end)) return PeriodDay.none;
    return target.isAfter(today) ? PeriodDay.expected : PeriodDay.recorded;
  }
  return PeriodDay.none;
}

class ImportPreview {
  final entries = <Entry>[];
  final warnings = <String>[];
}

ImportPreview parseText(String input, DateTime now) {
  final p = ImportPreview();
  if (input.trimLeft().startsWith('经记记录 v1')) {
    for (final line in input.split('\n').skip(1)) {
      if (line.trim().isEmpty) continue;
      if (!line.startsWith('@记录 ')) {
        p.warnings.add('未识别 · $line');
        continue;
      }
      try {
        p.entries.add(Entry.fromJson(jsonDecode(line.substring(4))));
      } catch (_) {
        p.warnings.add('无效记录 · $line');
      }
    }
    return p;
  }

  int? year;
  int previousMonth = 0;
  Entry? current;
  final full = RegExp(
    r'^\s*(?:第?\d{1,3}(?:\.?\s*[@•]|\s*[.、:：)）-])\s*)?[(（\[]?((?:19|20)\d{2})(?:\s*年\s*|\s*[-./／．]\s*)(\d{1,2})(?:\s*月\s*|\s*[-./／．]\s*)(\d{1,2})(?:\s*[日号])?[)）\]]?(.*)$',
  );
  final compact = RegExp(
    r'^\s*(?:第?\d{1,3}(?:\.?\s*[@•]|\s*[.、:：)）-])\s*)?((?:19|20)\d{2})(\d{2})(\d{2})(.*)$',
  );
  final partial = RegExp(
    r'^\s*(?:第?\d{1,3}(?:\.?\s*[@•]|\s*[.、:：)）-])\s*)?(\d{1,2})(?:\s*月\s*|\s*[-./／．]\s*)(\d{1,2})(?:\s*[日号])?(.*)$',
  );
  String normalize(String value) => value
      .replaceAllMapped(
        RegExp(r'[０-９]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
      )
      .replaceAll('\ufeff', '')
      .replaceAll('－', '-')
      .replaceAll('。', '.');
  final lines = <String>[];
  for (final raw in input.split(RegExp(r'\r\n|\n|\r'))) {
    final line = normalize(raw).trim();
    if (line.isEmpty) continue;
    final pieces = line.split(RegExp(r'\s*[,，;；、]\s*'));
    if (pieces.length > 1 &&
        pieces.every((part) {
          final match = full.firstMatch(part) ?? compact.firstMatch(part);
          return match != null && match[4]!.trim().isEmpty;
        })) {
      lines.addAll(pieces);
    } else {
      lines.add(line);
    }
  }
  for (final line in lines) {
    final header = RegExp(r'^((?:19|20)\d{2})\s*年?$').firstMatch(line);
    if (header != null) {
      year = int.parse(header[1]!);
      previousMonth = 0;
      current = null;
      continue;
    }
    final fullMatch = full.firstMatch(line) ?? compact.firstMatch(line);
    final candidate = fullMatch == null && year != null
        ? partial.firstMatch(line)
        : null;
    final numbered = RegExp(
      r'^\s*第?\d{1,3}(?:\.?\s*[@•]|\s*[、:：)）])',
    ).hasMatch(line);
    final partialMatch =
        candidate != null &&
            (numbered ||
                RegExp(r'^[?？]?$').hasMatch(candidate[3]!.trim()) ||
                line.contains('月'))
        ? candidate
        : null;
    if (fullMatch != null || partialMatch != null) {
      final int y;
      final int m;
      final int d;
      final String note;
      if (fullMatch != null) {
        y = int.parse(fullMatch[1]!);
        m = int.parse(fullMatch[2]!);
        d = int.parse(fullMatch[3]!);
        note = fullMatch[4]!.trim();
      } else {
        m = int.parse(partialMatch![1]!);
        d = int.parse(partialMatch[2]!);
        y = year! + (previousMonth > 0 && m < previousMonth ? 1 : 0);
        note = partialMatch[3]!.trim();
      }
      final date = DateTime.utc(y, m, d);
      if (date.year != y || date.month != m || date.day != d) {
        p.warnings.add('无效日期 · $line');
        current = null;
        continue;
      }
      if (partialMatch != null && year != y)
        p.warnings.add('跨年推断 · ${iso(date)}');
      year = y;
      previousMonth = m;
      current = Entry(
        date,
        date.isAfter(now) || note.contains(RegExp('[?？]')) ? '待确认' : '月经开始',
        note,
      );
      p.entries.add(current);
    } else if (current != null) {
      current = Entry(
        current.date,
        current.kind,
        [current.note, line].where((s) => s.isNotEmpty).join('\n'),
      );
      p.entries[p.entries.length - 1] = current;
    } else {
      p.warnings.add('未识别 · $line');
    }
  }

  return p;
}
