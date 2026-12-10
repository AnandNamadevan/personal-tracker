import 'package:home_widget/home_widget.dart';

import 'expense_repository.dart';
import 'money_format.dart';
import 'settings_repository.dart';

/// Pushes today's spend and this month's running total to the Android
/// home-screen widget.
class ExpenseWidgetService {
  ExpenseWidgetService._();

  static const _provider = 'ExpenseWidgetProvider';

  static Future<void> refresh() async {
    try {
      final repo = ExpenseRepository.instance;
      final now = DateTime.now();
      const title = 'Spending';

      // Same privacy rule as the Today widget: hide amounts while app lock
      // is on, since a home-screen widget is visible without authenticating.
      final locked = SettingsRepository.instance.appLockEnabled;
      final String body;
      if (locked) {
        body = 'Personal Tracker is locked\nOpen to view spending';
      } else {
        final today = repo.dayTotal(now);
        final monthStart = DateTime(now.year, now.month, 1);
        final monthTotal = repo.totalBetween(monthStart, now);
        final budget = repo.monthlyBudget;
        final monthLine = budget == null
            ? 'This month: ${formatMoney(monthTotal)}'
            : 'This month: ${formatMoney(monthTotal)} / ${formatMoney(budget)}';
        body = 'Today: ${formatMoney(today)}\n$monthLine';
      }

      await HomeWidget.saveWidgetData<String>('expense_title', title);
      await HomeWidget.saveWidgetData<String>('expense_body', body);
      await HomeWidget.updateWidget(name: _provider, androidName: _provider);
    } catch (_) {
      // No widget placed / plugin unavailable — ignore.
    }
  }
}
