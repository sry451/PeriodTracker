import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cycle.dart';

List<DateTime> calendarStarts(List<Entry> entries, DateTime now, int minute) {
  final today = day(now);
  return forecast(entries, today)
      .map((f) => DateTime(
            f.center.year, f.center.month, f.center.day, minute ~/ 60, minute % 60,
          ))
      .where((date) => date.isAfter(now))
      .toList();
}

class PeriodCalendar {
  static const channel = MethodChannel('cn.jingji/calendar');
  static const key = 'jingji.calendar';
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Map<String, dynamic>?> target() async {
    if (!supported) return null;
    final raw = (await SharedPreferences.getInstance()).getString(key);
    return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
  }

  static Future<bool> authorize() async =>
      await channel.invokeMethod<bool>('authorize') == true;

  static Future<List<Map<String, dynamic>>> calendars() async {
    final rows = await channel.invokeListMethod<dynamic>('list') ?? [];
    return [for (final row in rows) Map<String, dynamic>.from(row as Map)];
  }

  static Future<void> sync(Map<String, dynamic> target, List<DateTime> dates) =>
      channel.invokeMethod<void>('sync', {
        'target': target,
        'times': dates.map((d) => d.millisecondsSinceEpoch).toList(),
      });

  static Future<void> enable(
    Map<String, dynamic> selection,
    List<DateTime> dates,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(key);
    if (!await prefs.setString(key, jsonEncode(selection))) {
      throw StateError('无法保存日历设置');
    }
    try {
      await sync(selection, dates);
    } catch (_) {
      if (previous == null) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, previous);
      }
      rethrow;
    }
  }

  static Future<void> disable(Map<String, dynamic> selection) async {
    await sync(selection, []);
    await forget();
  }

  static Future<void> forget() async {
    await (await SharedPreferences.getInstance()).remove(key);
  }

  static Future<void> refresh(List<Entry> entries) async {
    final selection = await target();
    if (selection == null) return;
    await sync(selection, calendarStarts(
      entries, DateTime.now(), selection['minute'] as int,
    ));
  }
}

String calendarFile(List<DateTime> dates, DateTime now) {
  String stamp(DateTime d) =>
      d.toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '');
  final created = '${stamp(now.toUtc())}Z';
  return [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Jingji//Period Calendar//ZH',
    for (final d in dates) ...[
      'BEGIN:VEVENT',
      'UID:${stamp(d)}@jingji.local',
      'DTSTAMP:$created',
      'DTSTART:${stamp(d)}',
      'DTEND:${stamp(d.add(const Duration(minutes: 15)))}',
      'SUMMARY:预计来潮首日',
      'CLASS:PRIVATE',
      'TRANSP:TRANSPARENT',
      'BEGIN:VALARM',
      'ACTION:DISPLAY',
      'DESCRIPTION:预计来潮首日',
      'TRIGGER:PT0M',
      'END:VALARM',
      'END:VEVENT',
    ],
    'END:VCALENDAR',
    '',
  ].join('\r\n');
}
