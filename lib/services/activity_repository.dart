import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'hive_encryption.dart';

/// The three activity views. Only [weekly] is directly editable — it's the
/// single source of truth, entered day by day. [monthly] and [yearly] are
/// read-only rollups computed from that same day-level data.
enum ActivityPeriod { weekly, monthly, yearly }

/// A column is free text, a Yes/No toggle (e.g. "Woke up early?"), a time of
/// day (e.g. "What time did you wake up?"), a number of hours (e.g. "How
/// many hours did you sleep?"), or a value spoken instead of typed each day.
enum ActivityColumnType { text, yesNo, time, hour, voice }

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
  static const _goalPrefix = 'goal_';

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  List<String> get columns =>
      List<String>.from(_box.get(_columnsKey, defaultValue: <String>[]));

  ActivityColumnType columnType(String name) {
    final raw = _columnTypesMap()[name];
    return switch (raw) {
      'yesNo' => ActivityColumnType.yesNo,
      'time' => ActivityColumnType.time,
      'hour' => ActivityColumnType.hour,
      'voice' => ActivityColumnType.voice,
      _ => ActivityColumnType.text,
    };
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

  /// Move the column at [oldIndex] to sit at [newIndex] — a straight drag
  /// reorder (unlike [ReorderableListView]'s onReorder, [newIndex] is the
  /// index it was dropped *on*, not adjusted for the removal). Every row's
  /// cells are rendered by iterating this same list, so reordering it moves
  /// each column's whole day-by-day line along with it.
  Future<void> reorderColumns(int oldIndex, int newIndex) async {
    final current = columns;
    if (oldIndex < 0 ||
        oldIndex >= current.length ||
        newIndex < 0 ||
        newIndex >= current.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = current.removeAt(oldIndex);
    current.insert(newIndex, moved);
    await _box.put(_columnsKey, current);
  }

  /// Rename a column in place — its position, type, goal and every saved
  /// day's value move with it. No-op if [newName] is blank, unchanged, or
  /// already used by another column.
  Future<void> renameColumn(String oldName, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == oldName || columns.contains(trimmed)) {
      return;
    }
    await _box.put(
        _columnsKey, [for (final c in columns) c == oldName ? trimmed : c]);

    final types = _columnTypesMap();
    if (types.containsKey(oldName)) {
      types[trimmed] = types.remove(oldName)!;
      await _box.put(_columnTypesKey, types);
    }

    final goal = _box.get('$_goalPrefix$oldName');
    if (goal != null) {
      await _box.put('$_goalPrefix$trimmed', goal);
      await _box.delete('$_goalPrefix$oldName');
    }

    for (final key in _box.keys.toList()) {
      if (key is! String || _parseDateKey(key) == null) continue;
      final row = Map<String, dynamic>.from(_box.get(key) as Map);
      if (row.containsKey(oldName)) {
        row[trimmed] = row.remove(oldName);
        await _box.put(key, row);
      }
    }
  }

  Future<void> removeColumn(String name) async {
    final current = columns..remove(name);
    await _box.put(_columnsKey, current);
    final types = _columnTypesMap()..remove(name);
    await _box.put(_columnTypesKey, types);
    await _box.delete('$_goalPrefix$name');
  }

  /// Optional numeric target for a column (e.g. "steps >= 8000"), only
  /// meaningful for columns whose values turn out to be numbers. Null means
  /// no goal set.
  double? goalFor(String column) {
    final raw = _box.get('$_goalPrefix$column') as String?;
    return raw == null ? null : double.tryParse(raw);
  }

  Future<void> setGoal(String column, double? target) => target == null
      ? _box.delete('$_goalPrefix$column')
      : _box.put('$_goalPrefix$column', target.toString());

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

  String _dateKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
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
