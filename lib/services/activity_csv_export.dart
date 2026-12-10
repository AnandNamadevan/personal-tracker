import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'activity_repository.dart';

/// Builds a CSV of an activity view's rows and hands it to the system
/// share sheet, so the user can save it to Downloads, Drive, etc.
class ActivityCsvExport {
  ActivityCsvExport._();

  static Future<void> share({
    required ActivityPeriod period,
    required DateTime rangeStart,
    required DateTime rangeEnd,
    required List<String> columns,
    required List<String> rowLabels,
    required List<Map<String, String>> rowValues,
    List<MapEntry<String, String>> notes = const [],
  }) async {
    final buffer = StringBuffer();

    buffer.write('Row');
    for (final column in columns) {
      buffer.write(',${_escape(column)}');
    }
    buffer.write('\n');

    for (var i = 0; i < rowLabels.length; i++) {
      buffer.write(_escape(rowLabels[i]));
      for (final column in columns) {
        buffer.write(',${_escape(rowValues[i][column] ?? '')}');
      }
      buffer.write('\n');
    }

    if (notes.isNotEmpty) {
      buffer.write('\nSkill(s) learned\n');
      for (final entry in notes) {
        buffer.write('${_escape(entry.key)},${_escape(entry.value)}\n');
      }
    }

    final dir = await getTemporaryDirectory();
    final fileName =
        '${period.name}_activity_${_isoDate(rangeStart)}_to_${_isoDate(rangeEnd)}.csv';
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(buffer.toString());

    await Share.shareXFiles(
      [XFile(file.path)],
      subject: '${_titleCase(period.name)} activity export',
    );
  }

  static String _isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _titleCase(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  static String _escape(String value) {
    var v = value;
    // Neutralise CSV/formula injection: a cell starting with one of these
    // characters is executed as a formula by Excel/Sheets, not shown as text.
    if (v.isNotEmpty && ('=+-@\t\r'.contains(v[0]))) {
      v = "'$v";
    }
    if (v.contains(',') || v.contains('"') || v.contains('\n')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }
}
