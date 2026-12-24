import 'package:flutter_test/flutter_test.dart';
import 'package:jingji/cycle.dart';
import 'package:jingji/vault.dart';
import 'package:jingji/report.dart';
import 'package:jingji/main.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<Entry> demo() {
  // Synthetic intervals, never load the user's text file into the app bundle.
  var d = DateTime.utc(2025, 12, 12);
  final entries = [Entry(d, '月经开始')];
  for (final n in [24, 26, 24, 27, 30, 27, 25, 31, 26, 27, 32, 28, 26]) {
    d = d.add(Duration(days: n));
    entries.add(Entry(d, '月经开始'));
  }
  return [...entries, Entry(DateTime.utc(2026, 12, 25), '待确认', '手写记录待确认')];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 12, 10);
  test('演示日历、周期边界和两个回顾窗口', () {
    final ds = demo();
    expect(review(ds, now, 6), [31, 26, 27, 32, 28, 26]);
    expect(review(ds, now, 12).length, 13);
    final f = forecast(ds, now);
    expect(f.map((x) => iso(x.center)), [
      '2026-12-25',
      '2027-01-21',
      '2027-02-17',
      '2027-03-16',
      '2027-04-12',
      '2027-05-09',
      '2027-06-05',
    ]);
    expect(iso(f.first.low!), '2026-12-25');
    expect(iso(f.first.high!), '2026-12-31');
  });
  test('TXT 导出可完整恢复所有记录和备注', () {
    final original = [
      Entry(DateTime.utc(2025, 12, 31), '月经开始', '备注\n换行', true),
      Entry(DateTime.utc(2026, 1, 5), '最后出血日'),
      Entry(DateTime.utc(2026, 1, 4), '疼痛', '不适'),
    ];
    final parsed = parseText(exportText(original), now);
    final sorted = [...original]..sort((a, b) => a.date.compareTo(b.date));
    expect(parsed.warnings, isEmpty);
    expect(
      parsed.entries.map((e) => e.toJson()).toList(),
      sorted.map((e) => e.toJson()).toList(),
    );
  });
  test('首次记录后预计本次剩余天数，不改变下一周期预测', () {
    final start = DateTime.utc(2026, 12, 24);
    final records = [Entry(start, '月经开始')];
    PeriodDay status(int date) =>
        periodDay(records, DateTime.utc(2026, 12, date), start, 7);
    expect(status(23), PeriodDay.none);
    expect(status(24), PeriodDay.recorded);
    for (var date = 25; date <= 30; date++) {
      expect(status(date), PeriodDay.expected);
    }
    expect(status(31), PeriodDay.none);
    expect(forecast(records, start), isEmpty);
    records.add(Entry(start, '最后出血日'));
    expect(status(25), PeriodDay.none);
  });
  test('自定义经期跨年后仍按开始日计算', () {
    final records = [Entry(DateTime.utc(2026, 12, 30), '月经开始')];
    final today = DateTime.utc(2026, 12, 31);
    PeriodDay status(int date) =>
        periodDay(records, DateTime.utc(2027, 1, date), today, 4);
    expect(periodDay(records, today, today, 4), PeriodDay.recorded);
    expect(status(2), PeriodDay.expected);
    expect(status(3), PeriodDay.none);
  });
  test('历史经期优先结束日，缺失时使用默认值', () {
    final records = [
      Entry(DateTime.utc(2026, 1, 1), '月经开始'),
      Entry(DateTime.utc(2026, 1, 3), '最后出血日'),
      Entry(DateTime.utc(2026, 1, 10), '月经开始'),
      Entry(DateTime.utc(2026, 1, 14), '月经开始'),
    ];
    expect(periodDay(records, DateTime.utc(2026, 1, 3), now, 7), PeriodDay.recorded);
    expect(
      periodDay(records, DateTime.utc(2026, 1, 4), now, 7),
      PeriodDay.none,
    );
    expect(
      periodDay(records, DateTime.utc(2026, 1, 13), now, 7),
      PeriodDay.recorded,
    );
    expect(
      forecast(demo(), now, duration: 4).first.high,
      DateTime.utc(2026, 12, 28),
    );
  });
  test('常见完整日期格式及分隔符', () {
    final variants = <String>[
      '2026-11-01',
      '2026-11-1',
      '2026-1-01',
      '2026-1-1',
      '2026/11/01',
      '2026/11/1',
      '2026/1/01',
      '2026/1/1',
      '2026.11.01',
      '2026.11.1',
      '2026.1.01',
      '2026.1.1',
      '2026年11月01日',
      '2026年11月1日',
      '2026年1月01日',
      '2026年1月1日',
      '2026年11月1号',
      '2026年11月1',
      '20261101',
      '20260101',
      '２０２６－１１－０１',
      '２０２６年１１月１日',
      '2026 ／ 11 ／ 01',
      '2026 年 11 月 1 日',
      '1) 2026-11-01',
      '1、2026/11/01',
      '1. 2026.11.01',
      '(2026-11-01)',
      '（2026年11月1日）',
    ];
    for (final value in variants) {
      final result = parseText(value, now);
      expect(result.entries.length, 1, reason: value);
      expect(result.warnings, isEmpty, reason: value);
    }
    final multiple = parseText(
      '2026-01-01，2026/02/02；2026.03.03、20260404',
      now,
    );
    expect(multiple.entries.length, 4);
    expect(parseText('2026-02-29', now).warnings.single, contains('无效日期'));
    expect(parseText('2026-11-01（疼痛）', now).entries.single.note, '（疼痛）');
  });
  test('跨年和备注不生成额外首日', () {
    final p = parseText('2025年\n1.@12.12\n2.@1.5\n1/9就诊\n2026年\n1@12.25？', now);
    expect(p.entries.length, 3);
    expect(iso(p.entries[1].date), '2026-01-05');
    expect(p.entries[1].note, '1/9就诊');
    expect(p.entries.last.kind, '待确认');
  });
  test('无密码备份可直接恢复', () async {
    final encoded = await Vault().encode(demo());
    expect((await Vault().open(encoded, '')).length, demo().length);
  });
  test('口令备份跨实例可读，错误口令拒绝', () async {
    final v = Vault();
    await v.setup('test password');
    final s = await v.encode(demo());
    expect(s, isNot(contains('月经开始')));
    expect((await Vault().open(s, 'test password')).length, demo().length);
    await expectLater(Vault().open(s, 'wrong password'), throwsA(anything));
  });
  test('离线中文 PDF 可生成', () async {
    final bytes = await report(demo(), now, 6, false, true);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
  testWidgets('月历和年历用星号标注有备注的日期', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Journal()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日历'));
    await tester.pumpAndSettle();
    expect(find.text('*'), findsOneWidget);
    await tester.tap(find.text('年历'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(GridView).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('*'), findsOneWidget);
  });
  testWidgets('年历可以打开和切换年份', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Journal()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日历'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('年历'));
    await tester.pumpAndSettle();
    expect(find.text('2026年'), findsOneWidget);
    expect(find.text('1月'), findsOneWidget);
    await tester.drag(find.byType(GridView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('2026年'), findsOneWidget);
    expect(find.text('年历'), findsOneWidget);

    await tester.tap(find.byTooltip('上一年'));
    await tester.pumpAndSettle();
    expect(find.text('2025年'), findsOneWidget);
  });
  testWidgets('未来六个月使用月份日历且预测依据固定展开', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Journal()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日历'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('未来六个月'));
    await tester.pumpAndSettle();
    expect(find.text('预测依据'), findsOneWidget);
    expect(find.textContaining('首日先参考近期较早周期'), findsOneWidget);
    expect(find.text('2026年12月'), findsOneWidget);
    await tester.drag(find.byType(GridView).first, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('预测依据'), findsOneWidget);
    expect(find.text('未来六个月'), findsOneWidget);
  });
  testWidgets('默认显示示例首页，可以切换回顾', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Journal()));
    await tester.pumpAndSettle();
    expect(find.text('记录月经'), findsOneWidget);
    expect(find.text('平均周期'), findsOneWidget);
    await tester.tap(find.byTooltip('平均周期计算规则'));
    await tester.pumpAndSettle();
    expect(find.textContaining('四舍五入后为 27 天'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('回顾'));
    await tester.pumpAndSettle();
    expect(find.text('26–32 天'), findsOneWidget);
    expect(find.text('平均 28 天'), findsOneWidget);
  });
}
