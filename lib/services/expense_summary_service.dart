import 'expense_repository.dart';
import 'money_format.dart';
import 'notification_service.dart';
import 'settings_repository.dart';

/// Posts a "you spent X last week" notification once a week, computed on app
/// open. Opt-in via settings.
class ExpenseSummaryService {
  ExpenseSummaryService._();

  static const _notificationId = 987655;

  static Future<void> maybeShow() async {
    final settings = SettingsRepository.instance;
    if (!settings.expenseWeeklySummary) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ws = settings.weekStart;
    final weekStart = today.subtract(Duration(days: (today.weekday - ws) % 7));
    final lastWeekStart = weekStart.subtract(const Duration(days: 7));
    final lastWeekEnd = weekStart.subtract(const Duration(days: 1));

    // Only after the previous week has fully ended.
    if (now.isBefore(weekStart.add(const Duration(hours: 10)))) return;

    final last = settings.lastExpenseSummary;
    if (last != null && !last.isBefore(weekStart)) return;
    await settings.setLastExpenseSummary(weekStart);

    final repo = ExpenseRepository.instance;
    final total = repo.totalBetween(lastWeekStart, lastWeekEnd);
    if (total <= 0) return;

    final rows = [
      for (final c in repo.columns)
        (c, repo.columnBetween(c, lastWeekStart, lastWeekEnd)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

    final body = StringBuffer('You spent ${formatMoney(total)} last week.');
    if (rows.isNotEmpty && rows.first.$2 > 0) {
      body.write(' Most on ${rows.first.$1} (${formatMoney(rows.first.$2)}).');
    }

    await NotificationService.instance
        .showNow(_notificationId, 'Weekly expense summary', body.toString());
  }
}
