import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../services/activity_repository.dart';
import '../services/activity_stats.dart';
import '../widgets/gradient_decor.dart';

/// Read-only "Insights" view for the activity tracker: per-column streak,
/// how many days were logged, a numeric average when the column holds
/// numbers, and a 30-day bar chart.
class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = ActivityRepository.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Insights'),
        flexibleSpace: const AppBarGradient(),
      ),
      body: ValueListenableBuilder(
        valueListenable: repo.listenable(),
        builder: (context, _, __) {
          final columns = repo.columns;
          if (columns.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Add a tracker column and log a few days to see insights.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final today = DateTime.now();
          final from = today.subtract(const Duration(days: 29));
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
            children: [
              for (final column in columns)
                _ColumnCard(
                  stat: ActivityStats.forColumn(
                    repo,
                    column,
                    from: from,
                    to: today,
                    today: today,
                  ),
                  onSetGoal: (target) => repo.setGoal(column, target),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ColumnCard extends StatelessWidget {
  final ColumnStat stat;
  final ValueChanged<double?> onSetGoal;
  const _ColumnCard({required this.stat, required this.onSetGoal});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(stat.column, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip(context, Icons.local_fire_department_outlined,
                    '${stat.currentStreak}-day streak'),
                _chip(context, Icons.event_available_outlined,
                    '${stat.daysWithData}/${stat.totalDays} days logged'),
                if (stat.type == ActivityColumnType.yesNo)
                  _chip(context, Icons.check_circle_outline,
                      '${stat.yesCount} yes'),
                if (stat.isNumeric)
                  _chip(context, Icons.functions,
                      'avg ${stat.average!.toStringAsFixed(1)}'),
                if (stat.goal != null)
                  _chip(context, Icons.flag_outlined,
                      '${stat.goalHitDays}/${stat.totalDays} met goal (${_trim(stat.goal!)})'),
              ],
            ),
            if (stat.isNumeric) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _editGoal(context),
                  icon: const Icon(Icons.flag_outlined, size: 16),
                  label: Text(stat.goal == null
                      ? 'Set a goal'
                      : 'Edit goal (${_trim(stat.goal!)})'),
                  style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero),
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 120,
              child: stat.daysWithData == 0
                  ? Center(
                      child: Text('No entries in the last 30 days',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: Theme.of(context).hintColor)),
                    )
                  : _MiniBarChart(stat: stat, color: scheme.primary),
            ),
            const SizedBox(height: 4),
            Text('Last 30 days',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: Theme.of(context).hintColor)),
          ],
        ),
      ),
    );
  }

  String _trim(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  Future<void> _editGoal(BuildContext context) async {
    final controller =
        TextEditingController(text: stat.goal == null ? '' : _trim(stat.goal!));
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Goal for "${stat.column}"'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
              hintText: 'e.g. 8000',
              helperText: 'Met on any day >= this value'),
        ),
        actions: [
          if (stat.goal != null)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Remove'),
            ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (value == null) return;
    onSetGoal(value.trim().isEmpty ? null : double.tryParse(value.trim()));
  }

  Widget _chip(BuildContext context, IconData icon, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.onSecondaryContainer),
          const SizedBox(width: 6),
          Text(label,
              style:
                  TextStyle(fontSize: 12, color: scheme.onSecondaryContainer)),
        ],
      ),
    );
  }
}

class _MiniBarChart extends StatelessWidget {
  final ColumnStat stat;
  final Color color;
  const _MiniBarChart({required this.stat, required this.color});

  @override
  Widget build(BuildContext context) {
    final maxY = stat.series.fold<double>(1, (m, v) => v > m ? v : m);
    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceBetween,
        maxY: maxY,
        minY: 0,
        borderData: FlBorderData(show: false),
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        barTouchData: BarTouchData(enabled: false),
        barGroups: [
          for (var i = 0; i < stat.series.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: stat.series[i],
                  width: 5,
                  color: stat.series[i] == 0
                      ? color.withValues(alpha: 0.15)
                      : color,
                  borderRadius: BorderRadius.circular(1),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
