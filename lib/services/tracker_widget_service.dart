import 'package:home_widget/home_widget.dart';

import 'activity_repository.dart';
import 'settings_repository.dart';

/// Pushes a short "today's entries" summary to the Android home-screen
/// widget.
class TrackerWidgetService {
  TrackerWidgetService._();

  static const _provider = 'TrackerWidgetProvider';
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static Future<void> refresh() async {
    try {
      final repo = ActivityRepository.instance;
      final now = DateTime.now();
      final title = 'Tracker · ${_weekdays[now.weekday - 1]} ${now.day}';

      // Same privacy rule as the Today widget: hide entries while app lock
      // is on, since a home-screen widget is visible without authenticating.
      final locked = SettingsRepository.instance.appLockEnabled;
      final String body;
      if (locked) {
        body = 'Personal Tracker is locked\nOpen to view today\'s entries';
      } else {
        final lines = <String>[];
        for (final column in repo.columns) {
          // A Voice column's "value" is a file path — nothing worth showing.
          if (repo.columnType(column) == ActivityColumnType.voice) continue;
          var value = repo.getValue(now, column);
          if (value.isEmpty) continue;
          if (repo.columnType(column) == ActivityColumnType.hour) {
            value = '$value h';
          }
          lines.add('$column: $value');
          if (lines.length == 4) break;
        }
        body = lines.isEmpty ? 'Nothing logged yet today' : lines.join('\n');
      }

      await HomeWidget.saveWidgetData<String>('tracker_title', title);
      await HomeWidget.saveWidgetData<String>('tracker_body', body);
      await HomeWidget.updateWidget(name: _provider, androidName: _provider);
    } catch (_) {
      // No widget placed / plugin unavailable — ignore.
    }
  }
}
