import 'activity_repository.dart';

class CsvImportException implements Exception {
  final String message;
  const CsvImportException(this.message);
  @override
  String toString() => message;
}

class ActivityCsvImportResult {
  final int rows;
  final int columnsCreated;
  const ActivityCsvImportResult(
      {required this.rows, required this.columnsCreated});
}

/// Imports day-level tracker data from a CSV the user pastes in. Expects a
/// "Date" (YYYY-MM-DD) first column followed by one column per tracker
/// column — the counterpart to [ActivityCsvExport], but that export's row
/// labels (weekday shorthand, no year) aren't self-describing enough to
/// reverse, so import uses its own straightforward format instead.
class ActivityCsvImport {
  ActivityCsvImport._();

  static Future<ActivityCsvImportResult> importCsv(
    String raw,
    ActivityRepository repo,
  ) async {
    final lines = raw
        .split(RegExp(r'\r\n|\r|\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      throw const CsvImportException('No data rows found.');
    }

    final header = _parseCsvLine(lines.first);
    if (header.isEmpty || header.first.trim().toLowerCase() != 'date') {
      throw const CsvImportException(
          'First column must be "Date" (e.g. 2026-01-31).');
    }
    final columns =
        header.skip(1).map((c) => c.trim()).where((c) => c.isNotEmpty).toList();
    if (columns.isEmpty) {
      throw const CsvImportException('No data columns found after "Date".');
    }

    var created = 0;
    for (final c in columns) {
      if (!repo.columns.contains(c)) {
        await repo.addColumn(c);
        created++;
      }
    }

    var rows = 0;
    for (final line in lines.skip(1)) {
      final cells = _parseCsvLine(line);
      if (cells.isEmpty) continue;
      final date = DateTime.tryParse(cells.first.trim());
      if (date == null) continue;
      for (var i = 0; i < columns.length; i++) {
        final value = i + 1 < cells.length ? cells[i + 1].trim() : '';
        if (value.isEmpty) continue;
        // A Voice column's stored value is an on-device recording's file
        // path — CSV text can never stand in for that, so it's skipped
        // rather than overwriting a real clip with a bogus, unplayable one.
        if (repo.columnType(columns[i]) == ActivityColumnType.voice) continue;
        await repo.setValue(date, columns[i], value);
      }
      rows++;
    }

    return ActivityCsvImportResult(rows: rows, columnsCreated: created);
  }

  static List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buffer.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          result.add(buffer.toString());
          buffer.clear();
        } else {
          buffer.write(ch);
        }
      }
    }
    result.add(buffer.toString());
    return result;
  }
}
