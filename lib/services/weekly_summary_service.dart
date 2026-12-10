import 'activity_repository.dart';
import 'activity_stats.dart';
import 'notification_service.dart';
import 'settings_repository.dart';

/// Posts a "you logged N/7 days last week" tracker summary once per week,
/// computed on app open (no background isolate needed). Opt-in via settings.
class WeeklySummaryService {
  WeeklySummaryService._();

  static const _notificationId = 987654;

  /// Call on app start. Cheap no-op when disabled or already shown this week.
  static Future<void> maybeShow() async {
    final settings = SettingsRepository.instance;
    if (!settings.weeklySummaryEnabled) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ws = settings.weekStart;
    final monday = today.subtract(Duration(days: (today.weekday - ws) % 7));
    final sunday = monday.add(const Duration(days: 6));
    // Wait until the week is essentially over (last day 6pm).
    final showFrom = DateTime(sunday.year, sunday.month, sunday.day, 18);
    if (now.isBefore(showFrom)) return;

    final last = settings.lastWeeklySummary;
    if (last != null && !last.isBefore(monday)) return; // already shown

    final repo = ActivityRepository.instance;
    final columns = repo.columns;
    if (columns.isEmpty) {
      await settings.setLastWeeklySummary(monday);
      return;
    }

    // Days in Mon..Sun with at least one column filled.
    var loggedDays = 0;
    for (var d = monday;
        !d.isAfter(sunday);
        d = DateTime(d.year, d.month, d.day + 1)) {
      final any = columns.any((c) => repo.getValue(d, c).isNotEmpty);
      if (any) loggedDays++;
    }

    final highlights = <String>[];
    for (final c in columns) {
      final stat = ActivityStats.forColumn(repo, c, from: monday, to: sunday);
      if (stat.currentStreak >= 3) {
        highlights.add('$c: ${stat.currentStreak}-day streak');
      } else if (stat.type == ActivityColumnType.yesNo && stat.yesCount > 0) {
        highlights.add('$c: ${stat.yesCount}/7 yes');
      }
    }

    final body = StringBuffer('You logged $loggedDays/7 days last week.');
    if (highlights.isNotEmpty) {
      body.write(' ${highlights.take(3).join(' · ')}');
    }

    await NotificationService.instance
        .showNow(_notificationId, 'Weekly tracker summary', body.toString());
    await settings.setLastWeeklySummary(monday);
  }
}
