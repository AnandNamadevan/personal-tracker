import 'package:home_widget/home_widget.dart';

import '../models/reminder.dart';
import 'reminder_repository.dart';
import 'settings_repository.dart';

/// Pushes a short "what's next" summary to the Android home-screen widget.
class TodayWidgetService {
  TodayWidgetService._();

  static const _provider = 'TodayWidgetProvider';
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static Future<void> refresh() async {
    try {
      final now = DateTime.now();
      final upcoming = <(DateTime, Reminder)>[];
      for (final r in ReminderRepository.instance.all) {
        if (!r.active) continue;
        final at = r.nextOccurrence(now);
        if (at == null) continue;
        if (at.difference(now).inHours <= 48) upcoming.add((at, r));
      }
      upcoming.sort((a, b) => a.$1.compareTo(b.$1));

      // When app lock is on, the user wants reminder content hidden until
      // they authenticate — a home-screen widget in cleartext would defeat
      // that, so fall back to a count with no titles/times.
      final locked = SettingsRepository.instance.appLockEnabled;
      final String body;
      if (upcoming.isEmpty) {
        body = 'Nothing in the next 2 days';
      } else if (locked) {
        body = 'Personal Tracker is locked\n'
            '${upcoming.length} upcoming — open to view';
      } else {
        body = upcoming
            .take(3)
            .map((e) => '${_stamp(e.$1, now)}  ${e.$2.title}')
            .join('\n');
      }
      final title = 'Today · ${_weekdays[now.weekday - 1]} ${now.day}';

      await HomeWidget.saveWidgetData<String>('today_title', title);
      await HomeWidget.saveWidgetData<String>('today_body', body);
      await HomeWidget.updateWidget(name: _provider, androidName: _provider);
    } catch (_) {
      // No widget placed / plugin unavailable — ignore.
    }
  }

  static String _stamp(DateTime at, DateTime now) {
    final t = _time(at);
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    if (day == today) return t;
    if (day == today.add(const Duration(days: 1))) return 'Tmrw $t';
    return '${_weekdays[at.weekday - 1]} $t';
  }

  static String _time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m${d.hour < 12 ? 'am' : 'pm'}';
  }
}
