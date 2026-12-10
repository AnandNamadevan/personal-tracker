import 'package:flutter/material.dart';

import '../services/expense_categories.dart';
import '../services/expense_repository.dart';
import '../services/money_format.dart';
import '../widgets/gradient_decor.dart';

/// Where the money went for one period: total, daily average, change vs the
/// previous period, and a ranked bar per category.
class ExpenseInsightsScreen extends StatelessWidget {
  final String periodLabel;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final DateTime prevStart;
  final DateTime prevEnd;

  const ExpenseInsightsScreen({
    super.key,
    required this.periodLabel,
    required this.rangeStart,
    required this.rangeEnd,
    required this.prevStart,
    required this.prevEnd,
  });

  @override
  Widget build(BuildContext context) {
    final repo = ExpenseRepository.instance;
    final scheme = Theme.of(context).colorScheme;

    final total = repo.totalBetween(rangeStart, rangeEnd);
    final prevTotal = repo.totalBetween(prevStart, prevEnd);
    final days = rangeEnd.difference(rangeStart).inDays + 1;
    final perDay = days > 0 ? total / days : 0.0;

    final rows = <(String, double)>[
      for (final c in repo.columns)
        (c, repo.columnBetween(c, rangeStart, rangeEnd)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final maxCat = rows.isEmpty ? 0.0 : rows.first.$2;

    var biggestDay = rangeStart;
    var biggestDayAmt = 0.0;
    for (var d = rangeStart;
        !d.isAfter(rangeEnd);
        d = DateTime(d.year, d.month, d.day + 1)) {
      final t = repo.dayTotal(d);
      if (t > biggestDayAmt) {
        biggestDayAmt = t;
        biggestDay = d;
      }
    }

    final change =
        prevTotal == 0 ? null : (total - prevTotal) / prevTotal * 100;

    return Scaffold(
      appBar: AppBar(
        title: Text('Insights · $periodLabel'),
        flexibleSpace: const AppBarGradient(),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _statTile(context, 'Total spent', formatMoney(total),
              scheme.primaryContainer, scheme.onPrimaryContainer),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _statTile(context, 'Per day', formatMoney(perDay),
                    scheme.surfaceContainerHighest, scheme.onSurface),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _statTile(
                  context,
                  'vs previous',
                  change == null
                      ? '—'
                      : '${change >= 0 ? '+' : ''}${change.toStringAsFixed(0)}%',
                  change == null
                      ? scheme.surfaceContainerHighest
                      : (change > 0
                          ? scheme.errorContainer
                          : Colors.green.withValues(alpha: 0.20)),
                  scheme.onSurface,
                ),
              ),
            ],
          ),
          if (biggestDayAmt > 0) ...[
            const SizedBox(height: 10),
            _statTile(
              context,
              'Biggest day · ${biggestDay.day}/${biggestDay.month}',
              formatMoney(biggestDayAmt),
              scheme.surfaceContainerHighest,
              scheme.onSurface,
            ),
          ],
          const SizedBox(height: 24),
          Text('By category', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          if (rows.every((r) => r.$2 == 0))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Nothing recorded for this period.',
                  style: TextStyle(color: Theme.of(context).hintColor)),
            )
          else
            for (final (name, amount) in rows)
              if (amount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _categoryBar(
                    context,
                    name,
                    amount,
                    total == 0 ? 0 : amount / total,
                    maxCat == 0 ? 0 : amount / maxCat,
                  ),
                ),
        ],
      ),
    );
  }

  Widget _statTile(
      BuildContext context, String label, String value, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: fg.withValues(alpha: 0.8))),
          const SizedBox(height: 4),
          Text(value,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(color: fg, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _categoryBar(BuildContext context, String name, double amount,
      double shareOfTotal, double shareOfMax) {
    final color = expenseCategoryColor(name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            Expanded(
                child: Text(name,
                    style: const TextStyle(fontWeight: FontWeight.w600))),
            Text('${formatMoney(amount)}  ·  '
                '${(shareOfTotal * 100).toStringAsFixed(0)}%'),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: shareOfMax.clamp(0.02, 1.0),
            minHeight: 10,
            backgroundColor: color.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
      ],
    );
  }
}
