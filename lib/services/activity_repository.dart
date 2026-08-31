import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// The three activity views. Only [weekly] is directly editable — it's the
/// single source of truth, entered day by day. [monthly] and [yearly] are
/// read-only rollups computed from that same day-level data.
enum ActivityPeriod { weekly, monthly, yearly }

/// A column is either free text, or a Yes/No toggle (e.g. "Woke up early?").
enum ActivityColumnType { text, yesNo }

/// Local storage for the activity tracker: a single dynamic set of
/// user-defined columns (e.g. "Morning food", "Morning food %"), one value
/// per (day, column), and a free-text "skill learned" note per week. Uses a
/// plain dynamic Hive box, so no custom TypeAdapter/codegen is needed —
/// Hive natively supports List/Map/String.
class ActivityRepository {
  ActivityRepository._();
  static final ActivityRepository instance = ActivityRepository._();

  static const _boxName = 'activity';
  static const _columnsKey = 'columns';
  static const _columnTypesKey = 'columnTypes';
  static const _weekNotePrefix = 'weeknote-';

  late Box _box;

  Future<void> init() async {
    _box = await Hive.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  List<String> get columns =>
      List<String>.from(_box.get(_columnsKey, defaultValue: <String>[]));

  ActivityColumnType columnType(String name) {
    final raw = _columnTypesMap()[name];
    return raw == 'yesNo' ? ActivityColumnType.yesNo : ActivityColumnType.text;
  }

  Map<String, String> _columnTypesMap() => Map<String, String>.from(
      _box.get(_columnTypesKey, defaultValue: <String, String>{}));

  Future<void> addColumn(String name,
      {ActivityColumnType type = ActivityColumnType.text}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final current = columns;
    if (current.contains(trimmed)) return;
    await _box.put(_columnsKey, [...current, trimmed]);
    final types = _columnTypesMap();
    types[trimmed] = type.name;
    await _box.put(_columnTypesKey, types);
  }

  Future<void> removeColumn(String name) async {
    final current = columns..remove(name);
    await _box.put(_columnsKey, current);
    final types = _columnTypesMap()..remove(name);
    await _box.put(_columnTypesKey, types);
  }

  /// Returns the saved value for [date] and [column], or an empty string.
  String getValue(DateTime date, String column) {
    final row = _rowFor(date);
    return (row[column] as String?) ?? '';
  }

  Future<void> setValue(DateTime date, String column, String value) async {
    final key = _dateKey(date);
    final row = Map<String, dynamic>.from(_rowFor(date));
    row[column] = value;
    await _box.put(key, row);
  }

  Map<String, dynamic> _rowFor(DateTime date) {
    final raw = _box.get(_dateKey(date));
    if (raw == null) return {};
    return Map<String, dynamic>.from(raw as Map);
  }

  /// A free-text note for one week (e.g. "skill learned this week"), keyed
  /// by that week's Monday.
  String getWeekNote(DateTime weekStart) {
    return (_box.get('$_weekNotePrefix${_dateKey(weekStart)}') as String?) ??
        '';
  }

  Future<void> setWeekNote(DateTime weekStart, String value) async {
    await _box.put('$_weekNotePrefix${_dateKey(weekStart)}', value);
  }

  /// All non-empty week notes whose Monday falls within
  /// [rangeStart, rangeEndInclusive], as {weekStart: note}, sorted by date.
  Map<DateTime, String> weekNotesBetween(
      DateTime rangeStart, DateTime rangeEndInclusive) {
    final result = <DateTime, String>{};
    for (final key in _box.keys) {
      if (key is! String || !key.startsWith(_weekNotePrefix)) continue;
      final dateStr = key.substring(_weekNotePrefix.length);
      final date = _parseDateKey(dateStr);
      if (date == null) continue;
      if (date.isBefore(rangeStart) || date.isAfter(rangeEndInclusive)) {
        continue;
      }
      final note = _box.get(key) as String?;
      if (note != null && note.isNotEmpty) result[date] = note;
    }
    final sortedEntries = result.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return {for (final e in sortedEntries) e.key: e.value};
  }

  DateTime? _parseDateKey(String s) {
    final parts = s.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  // ---- backup / restore ----

  /// Every entry in the box as a plain JSON-encodable map (keys are always
  /// strings; values are String / List / Map, all natively serializable).
  Map<String, dynamic> exportRaw() {
    final out = <String, dynamic>{};
    for (final key in _box.keys) {
      out[key.toString()] = _jsonSafe(_box.get(key));
    }
    return out;
  }

  Future<void> importRaw(Map<String, dynamic> data) async {
    await _box.clear();
    for (final entry in data.entries) {
      await _box.put(entry.key, entry.value);
    }
  }

  Future<void> clearAll() => _box.clear();

  static dynamic _jsonSafe(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _jsonSafe(v)));
    }
    if (value is List) return value.map(_jsonSafe).toList();
    return value;
  }
}
