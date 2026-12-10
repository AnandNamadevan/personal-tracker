import 'activity_repository.dart';

/// Derived numbers for one tracker column over a date window: how many days
/// were logged, the current run of consecutive logged days, a numeric average
/// when the values are numbers, and a per-day series for charting.
class ColumnStat {
  final String column;
  final ActivityColumnType type;
  final int daysWithData;
  final int totalDays;
  final int currentStreak;
  final int yesCount; // yesNo columns only
  final double? average; // numeric columns only
  final List<double> series; // oldest -> newest
  final List<DateTime> seriesDates;
  final double? goal; // user-set target, numeric columns only
  final int? goalHitDays; // days in range that met [goal]

  const ColumnStat({
    required this.column,
    required this.type,
    required this.daysWithData,
    required this.totalDays,
    required this.currentStreak,
    required this.yesCount,
    required this.average,
    required this.series,
    required this.seriesDates,
    this.goal,
    this.goalHitDays,
  });

  bool get isNumeric => average != null;
}

class ActivityStats {
  ActivityStats._();

  /// Parse "80", "80%", " 3.5 " -> a double; null if it isn't a number.
  static double? parseNumeric(String raw) {
    final cleaned = raw.replaceAll('%', '').trim();
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  static ColumnStat forColumn(
    ActivityRepository repo,
    String column, {
    required DateTime from,
    required DateTime to,
    DateTime? today,
  }) {
    final type = repo.columnType(column);
    final now = today ?? DateTime.now();
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    final goal = repo.goalFor(column);

    final series = <double>[];
    final seriesDates = <DateTime>[];
    var daysWithData = 0;
    var yesCount = 0;
    final numbers = <double>[];
    var totalDays = 0;
    var goalHitDays = 0;

    for (var d = start;
        !d.isAfter(end);
        d = DateTime(d.year, d.month, d.day + 1)) {
      totalDays++;
      final raw = repo.getValue(d, column);
      seriesDates.add(d);
      if (raw.isEmpty) {
        series.add(0);
        continue;
      }
      daysWithData++;
      if (type == ActivityColumnType.yesNo) {
        final yes = raw.toLowerCase() == 'yes';
        if (yes) yesCount++;
        series.add(yes ? 1 : 0);
      } else {
        final n = parseNumeric(raw);
        if (n != null) {
          numbers.add(n);
          series.add(n);
          if (goal != null && n >= goal) goalHitDays++;
        } else {
          series.add(1); // non-numeric text: "logged" = 1
        }
      }
    }

    return ColumnStat(
      column: column,
      type: type,
      daysWithData: daysWithData,
      totalDays: totalDays,
      currentStreak: _streak(repo, column, type, now),
      yesCount: yesCount,
      average: numbers.isEmpty
          ? null
          : numbers.reduce((a, b) => a + b) / numbers.length,
      series: series,
      seriesDates: seriesDates,
      goal: goal,
      goalHitDays: goal == null ? null : goalHitDays,
    );
  }

  /// Consecutive days, counting back from today, that "count" as done.
  /// Today (and only today) is allowed to be blank without breaking the run,
  /// so a streak still shows before you've logged the current day.
  static int _streak(
    ActivityRepository repo,
    String column,
    ActivityColumnType type,
    DateTime today,
  ) {
    var streak = 0;
    var d = DateTime(today.year, today.month, today.day);
    var first = true;
    while (true) {
      final raw = repo.getValue(d, column);
      final done = type == ActivityColumnType.yesNo
          ? raw.toLowerCase() == 'yes'
          : raw.isNotEmpty;
      if (done) {
        streak++;
      } else if (first) {
        // allow an unlogged today
      } else {
        break;
      }
      first = false;
      d = DateTime(d.year, d.month, d.day - 1);
      if (streak > 3660) break; // hard safety stop (~10 years)
    }
    return streak;
  }
}
