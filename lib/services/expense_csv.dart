import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'expense_repository.dart';

class ExpenseCsvException implements Exception {
  final String message;
  const ExpenseCsvException(this.message);
  @override
  String toString() => message;
}

class ExpenseCsvResult {
  final int rows;
  final int categoriesCreated;
  const ExpenseCsvResult(this.rows, this.categoriesCreated);
}

/// CSV import/export for the expense tracker. Format: a `Date` column
/// (YYYY-MM-DD) followed by one column per category; each value a number.
class ExpenseCsv {
  ExpenseCsv._();

  static Future<void> share(ExpenseRepository repo,
      {DateTime? from, DateTime? to}) async {
    final categories = repo.columns;
    final buffer = StringBuffer('Date');
    for (final c in categories) {
      buffer.write(',${_escape(c)}');
    }
    buffer.write(',${ExpenseRepository.totalColumn}\n');

    final dates = _datesWithData(repo, from, to);
    for (final d in dates) {
      buffer.write(_iso(d));
      for (final c in categories) {
        final v = repo.amount(d, c);
        buffer.write(',${v == 0 ? '' : _num(v)}');
      }
      buffer.write(',${_num(repo.dayTotal(d))}\n');
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/expenses_${_iso(DateTime.now())}.csv');
    await file.writeAsString(buffer.toString());
    await Share.shareXFiles([XFile(file.path)], subject: 'Expense export');
  }

  static Future<ExpenseCsvResult> import(
      String csv, ExpenseRepository repo) async {
    final lines = csv
        .replaceAll('\r\n', '\n')
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      throw const ExpenseCsvException('The CSV has no data rows.');
    }
    final header = _splitRow(lines.first);
    if (header.isEmpty || header.first.toLowerCase() != 'date') {
      throw const ExpenseCsvException(
          'The first column must be "Date" (YYYY-MM-DD).');
    }
    final headerCats = header
        .sublist(1)
        .where((h) => h != ExpenseRepository.totalColumn && h.isNotEmpty)
        .toList();

    var created = 0;
    for (final cat in headerCats) {
      if (!repo.columns.contains(cat)) {
        await repo.addColumn(cat);
        created++;
      }
    }

    var rows = 0;
    for (final line in lines.skip(1)) {
      final cells = _splitRow(line);
      final date = _parseDate(cells.isEmpty ? '' : cells.first);
      if (date == null) continue;
      for (var i = 0; i < headerCats.length; i++) {
        final colIndex = i + 1;
        if (colIndex >= cells.length) break;
        final raw = cells[colIndex].trim();
        if (raw.isEmpty) continue;
        final value = double.tryParse(raw.replaceAll(RegExp(r'[^0-9.]'), ''));
        if (value == null) continue;
        await repo.setAmount(date, headerCats[i], value.toString());
      }
      rows++;
    }
    return ExpenseCsvResult(rows, created);
  }

  static List<DateTime> _datesWithData(
      ExpenseRepository repo, DateTime? from, DateTime? to) {
    final start = from ?? DateTime(2000);
    final end = to ?? DateTime(2100);
    final out = <DateTime>[];
    for (var d = DateTime(start.year, start.month, start.day);
        !d.isAfter(end);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (repo.dayTotal(d) != 0) out.add(d);
    }
    return out;
  }

  static DateTime? _parseDate(String s) {
    final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s.trim());
    if (m == null) return null;
    return DateTime(
        int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  }

  static String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _num(double n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toString();

  static String _escape(String value) {
    var v = value;
    // Neutralise CSV/formula injection: a cell starting with one of these
    // characters is executed as a formula by Excel/Sheets, not shown as text.
    if (v.isNotEmpty && ('=+-@\t\r'.contains(v[0]))) {
      v = "'$v";
    }
    return v.contains(',') || v.contains('"') || v.contains('\n')
        ? '"${v.replaceAll('"', '""')}"'
        : v;
  }

  static List<String> _splitRow(String line) {
    final out = <String>[];
    final sb = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        out.add(sb.toString());
        sb.clear();
      } else {
        sb.write(ch);
      }
    }
    out.add(sb.toString());
    return out;
  }
}
