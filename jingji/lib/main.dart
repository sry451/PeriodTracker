import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:typed_data';
import 'files.dart';

import 'cycle.dart';
import 'vault.dart';
import 'report.dart';
import 'reminder.dart';
import 'period_calendar.dart';

const cream = Color(0xFFFFFBFC),
    peach = Color(0xFFF7E0E7),
    cocoa = Color(0xFF3D3037),
    coral = Color(0xFFB34F73),
    muted = Color(0xFF796972),
    blue = Color(0xFF71649A),
    paleBlue = Color(0xFFEBE8F7);
void main() => runApp(
  MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    title: '经期一记',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: cream,
      colorScheme: ColorScheme.fromSeed(
        seedColor: coral,
        primary: coral,
        surface: cream,
      ),
      fontFamily: 'NotoSC',
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: cocoa,
        displayColor: cocoa,
        fontFamily: 'NotoSC',
      ),
    ),
    home: const Journal(),
  ),
);

class Journal extends StatefulWidget {
  const Journal({super.key});
  @override
  State<Journal> createState() => _Journal();
}

class _Journal extends State<Journal> {
  var entries = <Entry>[],
      demoMode = false,
      locked = false,
      loading = true,
      busy = false;
  var vault = Vault();
  final ScrollController timelineController = ScrollController();
  int tab = 0, months = 6, defaultDuration = 7;
  bool six = false, yearView = false;
  DateTime selected = DateTime.utc(2026, 12, 25),
      month = DateTime.utc(2026, 12);
  DateTime get today =>
      demoMode ? DateTime.utc(2026, 12, 10) : day(DateTime.now());
  List<Forecast> get forecasts =>
      forecast(entries, today, duration: defaultDuration);
  @override
  void initState() {
    super.initState();
    init();
  }

  @override
  void dispose() {
    timelineController.dispose();
    super.dispose();
  }

  Future<void> init() async {
    try {
      defaultDuration =
          (await SharedPreferences.getInstance()).getInt(
            'jingji.defaultDuration',
          ) ??
          7;
      selected = today;
      month = DateTime.utc(today.year, today.month);
      final stored = await vault.stored();
      if (stored != null) {
        if (jsonDecode(stored)['version'] == 2) {
          final data = await vault.open(stored, '');
          setOwn(data);
          await refreshCalendar(data);
        } else {
          locked = true;
        }
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void msg(String s) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<T?> dialog<T>(Widget w) =>
      showDialog<T>(context: context, builder: (_) => w);
  Future<bool> confirm(String title, String message) async =>
      (await dialog<bool>(
        AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认'),
            ),
          ],
        ),
      )) ??
      false;
  Future<String?> ask(
    String title, {
    String hint = '',
    bool secret = false,
    bool multi = false,
  }) async {
    String value = '';
    return dialog<String>(
      AlertDialog(
        title: Text(title),
        content: TextField(
          autofocus: true,
          obscureText: secret,
          maxLines: multi ? 6 : 1,
          decoration: InputDecoration(hintText: hint),
          onChanged: (v) => value = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value),
            child: const Text('继续'),
          ),
        ],
      ),
    );
  }

  Future<void> protect(Future<void> Function() work) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } catch (e) {
      msg('操作未完成，请检查密码、文件格式或存储空间。');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void setOwn(List<Entry> data) {
    demoMode = false;
    locked = false;
    entries = data;
    selected = today;
    month = DateTime.utc(today.year, today.month);
    six = false;
    tab = 0;
  }

  Future<void> access() async {
    final existing = await vault.stored();
    String? pw;
    if (existing != null && jsonDecode(existing)['version'] == 1) {
      pw = await ask('输入原记录本密码', secret: true);
      if (pw == null) return;
    }
    await protect(() async {
      final v = Vault();
      final data = <Entry>[];
      if (existing == null) {
        await v.save(data);
      } else {
        data.addAll(await v.open(existing, pw ?? ''));
      }
      setState(() {
        vault = v;
        setOwn(data);
      });
      await refreshCalendar(data);
      await Reminder.refresh(data, today);
    });
  }

  Future<void> persist(List<Entry> data) async {
    if (!demoMode) await vault.save(data);
    if (mounted) setState(() => entries = data);
    if (!demoMode) {
      await refreshCalendar(data);
      await Reminder.refresh(data, today);
    }
  }

  Future<void> edit([Entry? old, DateTime? initial]) async {
    var date = old?.date ?? initial ?? today,
        kind = old?.kind ?? '月经开始',
        note = old?.note ?? '',
        gap = old?.gap ?? false;
    final result = await dialog<String>(
      StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(old == null ? '添加记录' : '编辑记录'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(iso(date)),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: () async {
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: DateTime(1900),
                      lastDate: DateTime(today.year + 5),
                    );
                    if (d != null) refresh(() => date = day(d));
                  },
                ),
                DropdownButton<String>(
                  isExpanded: true,
                  value: kind,
                  items: kinds
                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                      .toList(),
                  onChanged: (k) => refresh(() => kind = k!),
                ),
                TextFormField(
                  initialValue: note,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: '详情（可选）'),
                  onChanged: (s) => note = s,
                ),
                if (kind == '月经开始')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: gap,
                    onChanged: (v) => refresh(() => gap = v!),
                    title: const Text('与上一次之间有漏记'),
                  ),
              ],
            ),
          ),
          actions: [
            if (old != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: const Text('删除'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    if (result == 'delete' && !await confirm('删除这条记录？', '删除后将重新计算预测和回顾。'))
      return;
    if (result == 'save' && date.isAfter(today) && kind != '待确认') {
      msg('未来日期请保存为「待确认」');
      return;
    }
    final next = Entry(date, kind, note, gap);
    if (result == 'save' &&
        next.key != old?.key &&
        entries.any((e) => e.key == next.key)) {
      msg('当天已有同类记录，请在日历中编辑');
      return;
    }
    await protect(() async {
      await persist([
        ...entries.where((e) => e.key != old?.key),
        if (result == 'save') next,
      ]);
      setState(() {
        selected = date;
        month = DateTime.utc(date.year, date.month);
      });
      msg(demoMode ? '已更新示例，创建记录本可长期保存' : '记录已更新');
    });
  }

  Future<void> importTxt(bool paste) async {
    String? input;
    if (paste) {
      input = await ask(
        '粘贴历史记录',
        hint: '例如 2026-11-01、2026年11月1日\n每行一条，也可以用逗号分隔',
        multi: true,
      );
    } else {
      final file = await pickFile('.txt');
      if (file != null) input = utf8.decode(file);
    }
    if (input == null) return;
    final p = parseText(input, today);
    var importDuration = defaultDuration;
    if (p.entries.isEmpty) {
      msg('没有识别到日期，请输入如 2026-11-01 或 2026年11月1日');
      return;
    }
    final keys = entries.map((e) => e.key).toSet();
    final add = p.entries.where((e) => keys.add(e.key)).toList();
    final ok = await dialog<bool>(
      StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text('导入预览 · 新增 ${add.length} 条'),
          content: SizedBox(
            width: 420,
            child: ListView(
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    '支持 2026-11-01、2026/11/01、2026.11.01、2026年11月1日、20261101 等格式。完整日期可用逗号或分号分隔，支持按年份分组。',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ),
                Row(
                  children: [
                    const Expanded(child: Text('无月经结束日记录时，默认经期天数')),
                    DropdownButton<int>(
                      value: importDuration,
                      items: [
                        for (var n = 1; n <= 30; n++)
                          DropdownMenuItem(value: n, child: Text('$n 天')),
                      ],
                      onChanged: (v) => refresh(() => importDuration = v!),
                    ),
                  ],
                ),
                Text(
                  '跳过重复 ${p.entries.length - add.length} 条，待确认 ${add.where((e) => e.kind == "待确认").length} 条',
                ),
                for (final s in p.warnings)
                  Text(s, style: const TextStyle(color: coral)),
                for (final e in add)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${iso(e.date)}  ${e.kind}'),
                    subtitle: e.note.isEmpty ? null : Text(e.note),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认导入'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await (await SharedPreferences.getInstance()).setInt(
        'jingji.defaultDuration',
        importDuration,
      );
      setState(() => defaultDuration = importDuration);
      await persist([...entries, ...add]);
      msg('已导入 ${add.length} 条');
    }
  }

  Future<void> restore() async {
    final f = await pickFile('.jingji');
    if (f == null) return;
    final contents = utf8.decode(f);
    String? pw;
    if (jsonDecode(contents)['version'] == 1) {
      pw = await ask('输入旧版加密备份密码', secret: true);
      if (pw == null) return;
    }
    final v = Vault();
    final data = await v.open(contents, pw ?? '');
    if (!await confirm('恢复 ${data.length} 条记录？', '将替换本机记录本。')) return;
    await v.save(data);
    setState(() {
      vault = v;
      setOwn(data);
    });
    await refreshCalendar(data);
    await Reminder.refresh(data, today);
  }

  Future<void> refreshCalendar(List<Entry> data) async {
    try {
      await PeriodCalendar.refresh(data);
    } catch (_) {
      msg('日历未同步，请在设置与数据中检查来潮提醒和日历权限。');
    }
  }

  Future<void> calendarSettings({bool manage = false}) async {
    try {
      final active = await PeriodCalendar.target();
      if (!mounted) return;
      if (manage && active != null) {
        final action = await dialog<String>(SimpleDialog(
          title: const Text('来潮提醒'),
          children: [
            ListTile(
              title: Text(active['name'] as String),
              subtitle: Text('预计首日 ${active['time']} 提醒 · 修改记录时自动同步'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'time'),
              child: const Text('修改提醒时间'),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'off'),
              child: const Text('关闭同步并移除未来日程'),
            ),
          ],
        ));
        if (action == null) return;
        try {
          if (!await PeriodCalendar.authorize()) throw StateError('权限不足');
          if (action == 'off') {
            await PeriodCalendar.disable(active);
            msg('已关闭同步并移除未来来潮日程');
          } else {
            if (!mounted) return;
            final minute = active['minute'] as int;
            final time = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
            );
            if (time == null || !mounted) return;
            final updated = time.hour * 60 + time.minute;
            await PeriodCalendar.enable(
              {...active, 'minute': updated, 'time': time.format(context)},
              calendarStarts(entries, DateTime.now(), updated),
            );
            msg('已更新提醒时间');
          }
        } catch (_) {
          if (action != 'off') rethrow;
          if (await confirm('无法访问原日历', '仅关闭同步？已写入的日程需要在手机日历中手动移除。')) {
            await PeriodCalendar.forget();
            msg('已关闭同步，原日历中的日程仍保留');
          }
        }
        return;
      }

      if (kIsWeb) {
        final now = DateTime.now();
        final dates = calendarStarts(entries, now, 540);
        if (dates.isEmpty) {
          msg('未来六个月暂无可添加的预计首日');
          return;
        }
        await saveFile(
          fileName: '来潮提醒.ics',
          bytes: Uint8List.fromList(utf8.encode(calendarFile(dates, now))),
        );
        return;
      }

      if (active == null && calendarStarts(entries, DateTime.now(), 540).isEmpty) {
        msg('未来六个月暂无可添加的预计首日');
        return;
      }
      if (!await PeriodCalendar.authorize()) {
        msg('未获得日历权限，请在手机设置中允许读写日历。');
        return;
      }
      if (active != null) {
        await PeriodCalendar.refresh(entries);
        msg('已刷新未来六个月的来潮提醒');
        return;
      }
      final calendars = await PeriodCalendar.calendars();
      if (!mounted) return;
      if (calendars.isEmpty) {
        msg('没有可写且支持提醒的日历，请先在手机日历中启用一个日历。');
        return;
      }
      // Never select a cloud or shared account on the user's behalf.
      final local = calendars.where((row) => row['type'] == 'LOCAL').firstOrNull;
      final choice = local ?? await dialog<Map<String, dynamic>>(SimpleDialog(
        title: const Text('选择私人日历'),
        children: [
          for (final row in calendars)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, row),
              child: Text(row['name'] as String),
            ),
        ],
      ));
      if (choice == null) return;
      final dates = calendarStarts(entries, DateTime.now(), 540);
      await PeriodCalendar.enable(
        {...choice, 'minute': 540, 'time': '09:00'},
        dates,
      );
      msg('已同步 ${dates.length} 个预计首日，上午 9 点提醒');
    } catch (_) {
      msg(kIsWeb ? '日历下载失败，请检查浏览器下载权限。' : '日历同步失败，请检查日历权限和所选日历是否可写。');
    }
  }

  Future<void> settings() async {
    final android = PeriodCalendar.supported && !demoMode;
    final synced = android && (await PeriodCalendar.target()) != null;
    final hasReminder = Reminder.supported && !demoMode;
    final reminderOn = hasReminder && await Reminder.enabled();
    if (!mounted) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final a in [
              if (demoMode) '创建我的记录本',
              if (!demoMode) ...[
                '导入 TXT',
                '手动输入',
                '导出 TXT',
                if (vault.requiresPassword) '锁定记录本',
              ],
              if (android || (kIsWeb && !demoMode)) '来潮提醒',
              if (hasReminder)
                android
                    ? (reminderOn ? '关闭提前两天的应用通知' : '开启提前两天的应用通知')
                    : (reminderOn ? '关闭来潮提醒' : '开启来潮提醒'),
              '默认经期天数',
              if (!demoMode) '导出备份',
              '恢复备份',
              if (!demoMode) '清除本机记录',
            ])
              ListTile(
                title: Text(a),
                trailing: a == '来潮提醒' && synced
                    ? IconButton(
                        tooltip: '管理来潮提醒',
                        icon: const Icon(Icons.tune),
                        onPressed: () => Navigator.pop(ctx, '管理来潮提醒'),
                      )
                    : const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, a),
              ),
          ],
        ),
      ),
    );
    if (action == null) return;
    if (action == '创建我的记录本') {
      await access();
      return;
    }
    await protect(() async {
      switch (action) {
        case '管理来潮提醒':
          await calendarSettings(manage: true);
        case '来潮提醒':
          await calendarSettings();
        case '开启提前两天的应用通知':
        case '关闭提前两天的应用通知':
        case '开启来潮提醒':
        case '关闭来潮提醒':
          final ok = await Reminder.toggle(!reminderOn, entries, today);
          msg(
            !ok
                ? '未获得系统通知权限'
                : reminderOn
                ? '提醒已关闭'
                : '已开启，将在下次窗口前两天晚八点提醒',
          );
        case '清除本机记录':
          if (await confirm('清除本机记录？', '本机记录将被移除。已导出的备份不会被删除。')) {
            final active = await PeriodCalendar.target();
            if (active != null) {
              try {
                await PeriodCalendar.disable(active);
              } catch (_) {
                if (!await confirm('无法清除日历日程', '继续清除本机记录？原日历中的日程需手动移除。')) return;
                await PeriodCalendar.forget();
              }
            }
            if (Reminder.supported)
              await Reminder.toggle(false, entries, today);
            await vault.erase();
            setState(() {
              vault = Vault();
              demoMode = false;
              entries = [];
              tab = 0;
              selected = today;
              month = DateTime.utc(today.year, today.month);
            });
          }
        case '导入 TXT':
          await importTxt(false);
        case '手动输入':
          await importTxt(true);
        case '默认经期天数':
          final input = await ask(
            '无结束日记录时的默认经期天数',
            hint: '当前 $defaultDuration 天，输入 1–30',
          );
          if (input == null) break;
          final n = int.tryParse(input.trim());
          if (n == null || n < 1 || n > 30) {
            msg('请输入 1–30 的整数');
            break;
          }
          await (await SharedPreferences.getInstance()).setInt(
            'jingji.defaultDuration',
            n,
          );
          setState(() => defaultDuration = n);
        case '导出 TXT':
          await saveFile(
            fileName: '经期一记-历史记录-${iso(today)}.txt',
            bytes: Uint8List.fromList(utf8.encode(exportText(entries))),
          );
        case '导出备份':
          await saveFile(
            fileName: '经期一记-${iso(today)}.jingji',
            bytes: await vault.backup(entries),
          );
        case '恢复备份':
          await restore();
        case '锁定记录本':
          setState(() {
            locked = true;
            entries = [];
            vault = Vault();
          });
      }
    });
  }

  Text h(String s, [double size = 20]) => Text(
    s,
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: cocoa,
      height: 1.28,
    ),
  );
  Widget card(Widget child, {Color color = peach}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(26),
    ),
    child: child,
  );
  Widget cta(String label, VoidCallback f) => SizedBox(
    width: double.infinity,
    height: 52,
    child: FilledButton(
      onPressed: f,
      child: Text(
        label,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
    ),
  );
  Widget home() {
    final s = starts(entries, today),
        g = intervals(s),
        f = forecasts.firstOrNull;
    final g12 = g.skip(math.max(0, g.length - 12)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${today.year}年${md(today)}  ·  周${"一二三四五六日"[today.weekday - 1]}',
          style: const TextStyle(color: muted),
        ),
        const SizedBox(height: 32),
        Center(child: h('下次预计经期', 17)),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: const BorderRadius.only(
            topLeft: Radius.elliptical(80, 65),
            topRight: Radius.circular(30),
            bottomLeft: Radius.circular(32),
            bottomRight: Radius.elliptical(90, 65),
          ),
          child: Container(
            height: 174,
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFCE9EF), Color(0xFFF2D3E2)],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  top: -16,
                  right: 8,
                  child: CircleAvatar(
                    radius: 38,
                    backgroundColor: coral.withValues(alpha: .09),
                  ),
                ),
                Positioned(
                  right: -12,
                  top: 26,
                  child: CircleAvatar(
                    radius: 26,
                    backgroundColor: coral.withValues(alpha: .1),
                  ),
                ),
                Center(
                  child: f == null
                      ? h(s.isEmpty ? '从今天开始' : '等待更多记录', 28)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${f.low!.month}月',
                              style: const TextStyle(
                                fontSize: 48,
                                height: 1.28,
                                color: coral,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            h(
                              '${f.low!.day}–${f.high!.month == f.low!.month ? "" : "${f.high!.month}月"}${f.high!.day} 日',
                              48,
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(
              child: metric('上次开始', s.isEmpty ? '尚未记录' : md(s.last.date)),
            ),
            Container(width: 1, height: 35, color: peach),
            Expanded(
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text('平均周期', style: TextStyle(color: muted)),
                      IconButton(
                        tooltip: '平均周期计算规则',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          final sum = g12.fold<int>(0, (total, n) => total + n);
                          final explanation = g12.length < 3
                              ? '至少记录 3 个有效周期间隔后显示平均周期。当前有 ${g12.length} 个。'
                              : '最近 ${g12.length} 个有效间隔（天）\n${g12.join('、')}\n\n$sum ÷ ${g12.length} = ${(sum / g12.length).toStringAsFixed(2)} 天，四舍五入后为 ${(sum / g12.length).round()} 天。';
                          dialog(
                            AlertDialog(
                              title: const Text('平均周期'),
                              content: Text(
                                '周期是相邻两次月经首日之间的天数。最多使用最近 12 个有效间隔，已标记漏记的间隔不计入。\n\n$explanation\n\n未来经期预测使用近期周期的中位数，可能与平均周期不同。',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('知道了'),
                                ),
                              ],
                            ),
                          );
                        },
                        icon: const Icon(
                          Icons.more_horiz,
                          size: 19,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  h(
                    g12.length < 3
                        ? '积累中'
                        : '${(g12.reduce((a, b) => a + b) / g12.length).round()} 天',
                    24,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Center(
          child: Text(
            f == null
                ? '记录首日后，逐步了解自己的节奏'
                : f.center.isBefore(today)
                ? '预计日期已过 ${today.difference(f.center).inDays} 天'
                : '距离下次月经预计 ${f.center.difference(today).inDays} 天',
            style: const TextStyle(color: coral, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 18),
        cta('记录月经', () => edit()),
        const SizedBox(height: 8),
        if (demoMode)
          Center(
            child: TextButton(onPressed: access, child: const Text('创建我的记录本')),
          ),
      ],
    );
  }

  Widget metric(String title, String value) => Column(
    children: [
      Text(title, style: const TextStyle(color: muted)),
      const SizedBox(height: 4),
      h(value, 24),
    ],
  );
  Future<void> chooseMonth() async {
    var year = month.year;
    var chosenMonth = month.month;
    final choice = await dialog<DateTime>(
      StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('选择年月'),
          content: Row(
            children: [
              Expanded(
                child: DropdownButton<int>(
                  value: year,
                  isExpanded: true,
                  items: [
                    for (
                      var y = math.min(1900, month.year);
                      y <= math.max(today.year + 5, month.year);
                      y++
                    )
                      DropdownMenuItem(value: y, child: Text('$y年')),
                  ],
                  onChanged: (v) => refresh(() => year = v!),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButton<int>(
                  value: chosenMonth,
                  isExpanded: true,
                  items: [
                    for (var m = 1; m <= 12; m++)
                      DropdownMenuItem(value: m, child: Text('$m月')),
                  ],
                  onChanged: (v) => refresh(() => chosenMonth = v!),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, DateTime.utc(year, chosenMonth)),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() {
        month = choice;
        selected = choice;
      });
    }
  }

  Widget calendarLegend({bool showPredictedStart = true}) => Wrap(
    spacing: 12,
    runSpacing: 8,
    children: [
      legendItem('经期首日', peach, coral),
      legendItem('经期', peach, null),
      if (showPredictedStart) legendItem('预计首日', paleBlue, blue),
      legendItem('预计经期', paleBlue, null),
    ],
  );

  Widget legendItem(String label, Color fill, Color? border) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 13,
        height: 13,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: border == null ? null : Border.all(color: border, width: 2),
        ),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12, color: muted)),
    ],
  );

  Widget annualCalendar({bool future = false}) {
    final forecastsForYear = forecasts;
    Widget monthCard(int index) {
      final firstDay = future
          ? DateTime.utc(today.year, today.month + index, 1)
          : DateTime.utc(month.year, index + 1, 1);
      final offset = firstDay.weekday - 1;
      final count = DateTime.utc(firstDay.year, firstDay.month + 1, 0).day;
      return InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() {
          month = firstDay;
          selected = firstDay;
          yearView = false;
          six = false;
        }),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF1F4),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                future
                    ? '${firstDay.year}年${firstDay.month}月'
                    : '${firstDay.month}月',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: cocoa,
                ),
              ),
              const SizedBox(height: 4),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  childAspectRatio: 1.05,
                ),
                itemCount: offset + count,
                itemBuilder: (_, index) {
                  final dateNumber = index - offset + 1;
                  if (dateNumber < 1) return const SizedBox.shrink();
                  final d = DateTime.utc(
                    firstDay.year,
                    firstDay.month,
                    dateNumber,
                  );
                  final start = entries.any(
                    (e) => e.kind == '月经开始' && e.date == d && !d.isAfter(today),
                  );
                  final period = periodDay(
                    entries,
                    d,
                    today,
                    defaultDuration,
                  );
                  final predictedStart = forecastsForYear.any(
                    (f) => f.center == d,
                  );
                  final predicted = period == PeriodDay.expected || forecastsForYear.any(
                    (f) =>
                        f.low != null &&
                        !d.isBefore(f.low!) &&
                        !d.isAfter(f.high!),
                  );
                  final hasNote = entries.any(
                    (e) => e.date == d && e.note.trim().isNotEmpty,
                  );
                  return Semantics(
                    label: '${iso(d)}${predicted ? " 预计经期" : ""}${hasNote ? " 有备注" : ""}',
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 21,
                          height: 21,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: period == PeriodDay.recorded
                                ? peach
                                : predicted
                                ? paleBlue
                                : null,
                            border: start
                                ? Border.all(color: coral, width: 1.5)
                                : predictedStart
                                ? Border.all(color: blue, width: 1.5)
                                : null,
                          ),
                          child: Text(
                            '$dateNumber',
                            style: TextStyle(
                              fontSize: 10,
                              color: start ? coral : cocoa,
                            ),
                          ),
                        ),
                        if (hasNote)
                          const Positioned(
                            right: 0,
                            top: 0,
                            child: ExcludeSemantics(
                              child: Text(
                                '*',
                                style: TextStyle(
                                  color: Color(0xFF858085),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (!future)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: '上一年',
                onPressed: () => setState(
                  () => month = DateTime.utc(month.year - 1, month.month),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              TextButton.icon(
                onPressed: chooseMonth,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_drop_down),
                label: h('${month.year}年', 20),
              ),
              IconButton(
                tooltip: '下一年',
                onPressed: () => setState(
                  () => month = DateTime.utc(month.year + 1, month.month),
                ),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        if (!future && month.year != today.year)
          TextButton(
            onPressed: () =>
                setState(() => month = DateTime.utc(today.year, today.month)),
            child: const Text('回到今年'),
          ),
        if (future)
          const ExpansionTile(
            initiallyExpanded: true,
            title: Text('预测依据', style: TextStyle(fontSize: 13, color: muted)),
            minTileHeight: 34,
            visualDensity: VisualDensity.compact,
            shape: Border(),
            collapsedShape: Border(),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  '首日先参考近期较早周期，之后按最近12个完整周期间隔的中位数推算，经期时长按默认天数设置。',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ),
            ],
          ),
        calendarLegend(),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.builder(
            itemCount: future ? 7 : 12,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.0,
            ),
            itemBuilder: (_, i) => monthCard(i),
          ),
        ),
      ],
    );
  }

  Widget calendar() {
    final fs = forecasts,
        first = DateTime.utc(month.year, month.month),
        start = first.subtract(Duration(days: first.weekday - 1)),
        days = DateTime.utc(month.year, month.month + 1, 0).day;
    final selectedEntries = entries.where((e) => e.date == selected).toList();
    Widget cell(int i) {
      final d = start.add(Duration(days: i));
      final adjacentMonth = d.month != month.month || d.year != month.year;
      final marks = entries.where((e) => e.date == d),
          record = marks.any((e) => e.kind == '月经开始'),
          hasNote = marks.any((e) => e.note.trim().isNotEmpty),
          period = periodDay(entries, d, today, defaultDuration),
          recordedPeriod = period == PeriodDay.recorded,
          pred = fs.any((f) => f.center == d),
          band = period == PeriodDay.expected || fs.any(
            (f) => f.low != null && !d.isBefore(f.low!) && !d.isAfter(f.high!),
          );
      return Semantics(
        label:
            '${md(d)} ${record
                ? "经期首日"
                : recordedPeriod
                ? "经期"
                : ""} ${pred ? "预计首日" : ""} ${band ? "预计经期" : ""} ${hasNote ? "有备注" : ""}',
        child: InkWell(
          onTap: () => setState(() {
            selected = d;
            if (adjacentMonth) month = DateTime.utc(d.year, d.month);
          }),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 35,
                height: 35,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: recordedPeriod
                      ? peach
                      : band
                      ? paleBlue
                      : null,
                  border: record
                      ? Border.all(color: coral, width: 2)
                      : pred
                      ? Border.all(color: blue, width: 2)
                      : null,
                ),
                child: Text(
                  '${d.day}',
                  style: TextStyle(
                    color: adjacentMonth
                        ? const Color(0xFF999593)
                        : record
                        ? coral
                        : cocoa,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (hasNote)
                const Positioned(
                  right: 2,
                  top: 1,
                  child: ExcludeSemantics(
                    child: Text(
                      '*',
                      style: TextStyle(
                        color: Color(0xFF858085),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('月历')),
            ButtonSegment(value: 1, label: Text('年历')),
            ButtonSegment(value: 2, label: Text('未来六个月')),
          ],
          selected: {
            six
                ? 2
                : yearView
                ? 1
                : 0,
          },
          onSelectionChanged: (v) => setState(() {
            six = v.first == 2;
            yearView = v.first == 1;
          }),
        ),
        const SizedBox(height: 12),
        if (yearView || six)
          Expanded(child: annualCalendar(future: six))
        else ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: '上个月',
                onPressed: () => setState(() {
                  month = monthShift(first, -1);
                  selected = month;
                }),
                icon: const Icon(Icons.chevron_left),
              ),
              TextButton.icon(
                onPressed: chooseMonth,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_drop_down, size: 20),
                label: h('${month.year}年${month.month}月', 20),
              ),
              IconButton(
                tooltip: '下个月',
                onPressed: () => setState(() {
                  month = monthShift(first, 1);
                  selected = month;
                }),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: () => setState(() {
                month = DateTime.utc(today.year, today.month);
                selected = today;
              }),
              child: const Text('回到本月'),
            ),
          ),
          Row(
            children: [
              for (final w in '一二三四五六日'.split(''))
                Expanded(
                  child: Center(
                    child: Text(
                      '周$w',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 7,
            childAspectRatio: 1.04,
            children: List.generate(
              ((first.weekday - 1 + days + 6) ~/ 7) * 7,
              cell,
            ),
          ),
          calendarLegend(),
          const Divider(height: 35),
          h(md(selected)),
          for (final e in selectedEntries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(e.kind),
              subtitle: e.note.isEmpty ? null : Text(e.note),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => edit(e),
            ),
          if (selectedEntries.isEmpty) const Text('这一天还没有记录'),
          TextButton.icon(
            onPressed: () => edit(null, selected),
            icon: const Icon(Icons.add),
            label: const Text('添加记录'),
          ),
        ],
      ],
    );
  }

  Future<void> exportPdf() async {
    bool notes = false;
    final n = entries
        .where(
          (e) =>
              e.date.isAfter(monthShift(today, -months)) &&
              !e.date.isAfter(today) &&
              e.kind != '待确认',
        )
        .length;
    final ok = await dialog<bool>(
      StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('就医摘要预览'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('近 $months 个月  ·  $n 条历史记录'),
              Text('${iso(monthShift(today, -months))} 至 ${iso(today)}'),
              const Text('包含周期统计和已记录事件。导出的 PDF 可以直接阅读。'),
              CheckboxListTile(
                value: notes,
                onChanged: (v) => refresh(() => notes = v!),
                title: const Text('包含原文备注'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('导出 PDF'),
            ),
          ],
        ),
      ),
    );
    if (ok == true)
      await protect(() async {
        final bytes = await report(entries, today, months, notes, demoMode);
        await saveFile(fileName: '经期一记-就医摘要-${iso(today)}.pdf', bytes: bytes);
      });
  }

  Widget health() {
    final g = review(entries, today, months),
        subset = entries.where(
          (e) =>
              !e.date.isAfter(today) &&
              e.date.isAfter(monthShift(today, -months)),
        );
    final periodStarts = starts(
      entries,
      today,
    ).where((e) => e.date.isAfter(monthShift(today, -months))).toList();
    Widget block(int m) {
      final v = review(entries, today, m)..sort();
      return InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: () => setState(() => months = m),
        child: card(
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    h(m == 6 ? '近半年' : '近一年', 20),
                    Text('${v.length} 个完整间隔'),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  h(
                    v.isEmpty
                        ? '暂无数据'
                        : '平均 ${(v.reduce((a, b) => a + b) / v.length).round()} 天',
                    23,
                  ),
                  if (v.isNotEmpty)
                    Text(
                      '${v.first}–${v.last} 天',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                ],
              ),
            ],
          ),
          color: m == months ? peach : const Color(0xFFFAF1F4),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        block(6),
        const SizedBox(height: 10),
        block(12),
        const SizedBox(height: 20),
        h('周期间隔（天）', 15),
        const SizedBox(height: 8),
        if (periodStarts.isEmpty)
          const Text('所选时段没有月经开始记录', style: TextStyle(color: muted))
        else
          Container(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF1F4),
              borderRadius: BorderRadius.circular(18),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final step = math.max(44.0, constraints.maxWidth / 7);
                final values = <int?>[
                  for (var i = 1; i < periodStarts.length; i++)
                    periodStarts[i].gap
                        ? null
                        : periodStarts[i].date
                              .difference(periodStarts[i - 1].date)
                              .inDays,
                ];
                final valid = values.whereType<int>().toList();
                final low = valid.isEmpty ? 0 : valid.reduce(math.min);
                final high = valid.isEmpty ? 0 : valid.reduce(math.max);
                double pointY(int value) =>
                    high == low ? 82 : 106 - (value - low) * 42 / (high - low);
                return Scrollbar(
                  controller: timelineController,
                  thumbVisibility: true,
                  interactive: true,
                  scrollbarOrientation: ScrollbarOrientation.bottom,
                  child: SingleChildScrollView(
                    controller: timelineController,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: math.max(
                        constraints.maxWidth,
                        periodStarts.length * step,
                      ),
                      height: 136,
                      child: Stack(
                        children: [
                          for (var i = 0; i < periodStarts.length; i++)
                            Positioned(
                              left: i * step,
                              top: 0,
                              width: step,
                              child: Column(
                                children: [
                                  Text(
                                    '${periodStarts[i].date.year}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: muted,
                                      height: 1.15,
                                    ),
                                  ),
                                  Text(
                                    '${periodStarts[i].date.month.toString().padLeft(2, '0')}-${periodStarts[i].date.day.toString().padLeft(2, '0')}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: cocoa,
                                      height: 1.25,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          Positioned.fill(
                            child: CustomPaint(
                              painter: CycleLine(values, step, low, high),
                            ),
                          ),
                          for (var i = 0; i < values.length; i++)
                            Positioned(
                              left: i * step + step / 2,
                              top: values[i] == null
                                  ? 68
                                  : pointY(values[i]!) - 22,
                              width: step,
                              child: Text(
                                values[i] == null ? '漏记' : '${values[i]}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: cocoa,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        for (final type in ['经量', '疼痛'])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              type == '疼痛'
                  ? Icons.bolt_outlined
                  : type == '经量'
                  ? Icons.water_drop_outlined
                  : Icons.calendar_today_outlined,
              color: coral,
            ),
            title: Text(type == '最后出血日' ? '实际结束日' : type),
            trailing: Text(
              subset.any((e) => e.kind == type)
                  ? '${subset.where((e) => e.kind == type).length} 条记录'
                  : type == '最后出血日'
                  ? '未填写'
                  : '未记录异常',
              style: const TextStyle(color: muted),
            ),
            onTap: () async {
              final rows = subset.where((e) => e.kind == type);
              await dialog(
                AlertDialog(
                  title: Text(type),
                  content: SingleChildScrollView(
                    child: Text(
                      rows.isEmpty
                          ? '所选时段没有相关记录。'
                          : rows
                                .map((e) => '${iso(e.date)}  ${e.note}')
                                .join('\n'),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              );
            },
          ),
        const SizedBox(height: 10),
        cta('生成就医摘要', exportPdf),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading || locked)
      return Scaffold(
        body: Center(
          child: loading || busy
              ? const CircularProgressIndicator()
              : FilledButton.icon(
                  onPressed: access,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('解锁我的记录本'),
                ),
        ),
      );
    return Scaffold(
      backgroundColor: const Color(0xFFF7EFF2),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Material(
              color: cream,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 14, 0),
                    child: Row(
                      children: [
                        Expanded(child: h(['今天', '预测日历', '健康回顾'][tab], 32)),
                        IconButton(
                          tooltip: '设置与数据',
                          onPressed: busy ? null : settings,
                          icon: const Icon(Icons.tune),
                        ),
                      ],
                    ),
                  ),
                  if (busy) const LinearProgressIndicator(),
                  Expanded(
                    child: IgnorePointer(
                      ignoring: busy,
                      child: tab == 1 && (yearView || six)
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
                              child: calendar(),
                            )
                          : ListView(
                              key: ValueKey(tab),
                              padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
                              children: [
                                [home, calendar, health][tab](),
                              ],
                            ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.fromLTRB(14, 2, 14, 12),
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9EBF0),
                      borderRadius: BorderRadius.circular(35),
                    ),
                    child: Row(
                      children: [
                        for (int i = 0; i < 3; i++)
                          Expanded(
                            child: Semantics(
                              selected: tab == i,
                              button: true,
                              child: InkWell(
                                onTap: () => setState(() => tab = i),
                                borderRadius: BorderRadius.circular(30),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tab == i ? coral : null,
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        [
                                          Icons.today_outlined,
                                          Icons.calendar_month_outlined,
                                          Icons.bar_chart_rounded,
                                        ][i],
                                        color: tab == i ? cream : cocoa,
                                        size: 21,
                                      ),
                                      Text(
                                        ['首页', '日历', '回顾'][i],
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: tab == i ? cream : cocoa,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CycleLine extends CustomPainter {
  final List<int?> values;
  final double step;
  final int low, high;
  CycleLine(this.values, this.step, this.low, this.high);
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = coral
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = coral;
    Offset? previous;
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (value == null) {
        previous = null;
        continue;
      }
      final y = high == low ? 82.0 : 106.0 - (value - low) * 42 / (high - low);
      final current = Offset((i + 1) * step, y);
      if (previous != null) canvas.drawLine(previous, current, line);
      canvas.drawCircle(current, 3.5, dot);
      previous = current;
    }
  }

  @override
  bool shouldRepaint(CycleLine old) =>
      old.values != values ||
      old.step != step ||
      old.low != low ||
      old.high != high;
}
