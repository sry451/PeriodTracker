import 'package:flutter_test/flutter_test.dart';
import 'package:jingji/cycle.dart';
import 'package:jingji/period_calendar.dart';

void main() {
  final first = DateTime.utc(2026, 12, 24);
  final records = [
    for (int i = 3; i >= 0; i--)
      Entry(first.subtract(Duration(days: 28 * i)), '月经开始', '私人备注'),
  ];
  test('只同步未来六个月的首日，按本地时间提醒', () {
    final now = DateTime(2026, 12, 24, 16);
    final dates = calendarStarts(records, now, 8 * 60 + 35);
    expect(dates.map(iso), [
      '2027-01-21', '2027-02-18', '2027-03-18',
      '2027-04-15', '2027-05-13', '2027-06-10',
    ]);
    expect(dates.every((d) => !d.isUtc && d.hour == 8 && d.minute == 35), isTrue);
    expect(calendarStarts(records.take(3).toList(), now, 540), isEmpty);
  });
  test('排除已过的提醒，日历文件每个首日只有一次提醒', () {
    final now = DateTime(2027, 1, 21, 9);
    final dates = calendarStarts(records, now, 540);
    expect(dates.first, DateTime(2027, 2, 18, 9));
    final file = calendarFile(dates, now);
    expect('BEGIN:VEVENT'.allMatches(file).length, dates.length);
    expect('TRIGGER:PT0M'.allMatches(file).length, dates.length);
    expect(file, contains('DTSTART:20270218T090000\r\n'));
    expect(file, isNot(contains('私人备注')));
    expect(file, endsWith('END:VCALENDAR\r\n'));
  });
}
