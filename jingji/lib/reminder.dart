import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cycle.dart';

class Reminder {
  static const channel = MethodChannel('cn.jingji/reminder');
  static const key = 'jingji.reminder.enabled';
  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  static Future<bool> enabled() async =>
      (await SharedPreferences.getInstance()).getBool(key) ?? false;
  static Future<bool> toggle(
    bool value,
    List<Entry> entries,
    DateTime today,
  ) async {
    if (value && await channel.invokeMethod<bool>('authorize') != true)
      return false;
    await (await SharedPreferences.getInstance()).setBool(key, value);
    await refresh(entries, today);
    return true;
  }

  static Future<void> refresh(List<Entry> entries, DateTime today) async {
    if (!supported) return;
    DateTime? trigger;
    if (await enabled()) {
      final first = forecast(entries, today).firstOrNull?.low;
      if (first != null) {
        final d = DateTime(first.year, first.month, first.day - 2, 20);
        if (d.isAfter(DateTime.now())) trigger = d;
      }
    }
    await channel.invokeMethod<void>(
      'schedule',
      trigger?.millisecondsSinceEpoch,
    );
  }
}
