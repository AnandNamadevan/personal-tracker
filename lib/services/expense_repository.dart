import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'hive_encryption.dart';

/// Week / Month / Year views of the expense tracker.
enum ExpensePeriod { weekly, monthly, yearly }

/// A "someone owes me / I owe someone" amount with a due date. Creating one
/// also spins up a linked one-time [reminderId] so a notification fires when
/// it's due.
class PendingEntry {
  final String id;
  String person;
  double amount;
  bool owedToMe; // true = they'll pay me; false = I'll pay them
  DateTime due;
  String? note;
  bool settled;
  String? reminderId;

  PendingEntry({
    required this.id,
    required this.person,
    required this.amount,
    required this.owedToMe,
    required this.due,
    this.note,
    this.settled = false,
    this.reminderId,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'person': person,
        'amount': amount,
        'owedToMe': owedToMe,
        'due': due.millisecondsSinceEpoch,
        'note': note,
        'settled': settled,
        'reminderId': reminderId,
      };

  factory PendingEntry.fromMap(Map map) => PendingEntry(
        id: map['id'] as String,
        person: (map['person'] as String?) ?? '',
        amount: (map['amount'] as num?)?.toDouble() ?? 0,
        owedToMe: map['owedToMe'] as bool? ?? true,
        due: DateTime.fromMillisecondsSinceEpoch(
            (map['due'] as num?)?.toInt() ?? 0),
        note: map['note'] as String?,
        settled: map['settled'] as bool? ?? false,
        reminderId: map['reminderId'] as String?,
      );
}

/// Local storage for "Manage expense": a set of user-defined spending
/// categories (columns, e.g. "Tea", "Dress"), one rupee amount per
/// (day, category), plus a computed per-day total. Plain dynamic Hive box —
/// no TypeAdapter/codegen (values are String/List/Map).
class ExpenseRepository {
  ExpenseRepository._();
  static final ExpenseRepository instance = ExpenseRepository._();

  static const _boxName = 'expenses';
  static const _columnsKey = 'columns';
  static const _monthBudgetKey = 'budget_month';
  static const _pendingKey = 'pending';

  /// Synthetic, always-present column showing each day's total spend. Never
  /// stored; computed from the other columns.
  static const totalColumn = 'Total';

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  /// User-defined categories, in the order they were added.
  List<String> get columns =>
      List<String>.from(_box.get(_columnsKey, defaultValue: <String>[]));

  Future<void> addColumn(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == totalColumn) return;
    final current = columns;
    if (current.contains(trimmed)) return;
    await _box.put(_columnsKey, [...current, trimmed]);
  }

  Future<void> removeColumn(String name) async {
    await _box.put(_columnsKey, columns..remove(name));
    // Drop that column's values from every stored day.
    for (final key in _box.keys.toList()) {
      if (key is! String || !_isDateKey(key)) continue;
      final row = Map<String, dynamic>.from(_box.get(key) as Map);
      if (row.remove(name) != null) await _box.put(key, row);
    }
  }

  /// Move the category at [oldIndex] to sit at [newIndex] — a straight drag
  /// reorder (the index it was dropped *on*, not adjusted for the removal).
  /// Every row's cells are rendered by iterating this same list, so
  /// reordering it moves each category's whole day-by-day line with it. The
  /// synthetic "Total" column isn't part of this list — it's always last.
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

  Future<void> renameColumn(String oldName, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty ||
        trimmed == totalColumn ||
        trimmed == oldName ||
        columns.contains(trimmed)) {
      return;
    }
    await _box.put(
        _columnsKey, [for (final c in columns) c == oldName ? trimmed : c]);
    for (final key in _box.keys.toList()) {
      if (key is! String || !_isDateKey(key)) continue;
      final row = Map<String, dynamic>.from(_box.get(key) as Map);
      if (row.containsKey(oldName)) {
        row[trimmed] = row.remove(oldName);
        await _box.put(key, row);
      }
    }
  }

  /// Optional monthly spending budget. Null = no budget set.
  double? get monthlyBudget {
    final raw = _box.get(_monthBudgetKey) as String?;
    return raw == null ? null : double.tryParse(raw);
  }

  Future<void> setMonthlyBudget(double? amount) => amount == null || amount <= 0
      ? _box.delete(_monthBudgetKey)
      : _box.put(_monthBudgetKey, amount.toString());

  /// Add [delta] to the amount already saved for [date]/[column].
  Future<void> addToAmount(DateTime date, String column, double delta) async {
    final current = amount(date, column);
    await setAmount(date, column, (current + delta).toString());
  }

  /// The rupee amount saved for [date] and [column] (0 when nothing entered).
  double amount(DateTime date, String column) {
    if (column == totalColumn) return dayTotal(date);
    final row = _rowFor(date);
    return double.tryParse((row[column] as String?) ?? '') ?? 0;
  }

  /// Raw stored text for editing a cell ('' when empty).
  String rawValue(DateTime date, String column) =>
      (_rowFor(date)[column] as String?) ?? '';

  Future<void> setAmount(DateTime date, String column, String value) async {
    if (column == totalColumn) return;
    final row = Map<String, dynamic>.from(_rowFor(date));
    final cleaned = value.trim();
    if (cleaned.isEmpty || double.tryParse(cleaned) == 0) {
      row.remove(column);
    } else {
      row[column] = cleaned;
    }
    await _box.put(_dateKey(date), row);
  }

  /// Sum of every category for one day.
  double dayTotal(DateTime date) {
    final row = _rowFor(date);
    var sum = 0.0;
    for (final c in columns) {
      sum += double.tryParse((row[c] as String?) ?? '') ?? 0;
    }
    return sum;
  }

  /// Sum of every category across [start]..[endInclusive].
  double totalBetween(DateTime start, DateTime endInclusive) {
    var sum = 0.0;
    for (var d = DateTime(start.year, start.month, start.day);
        !d.isAfter(endInclusive);
        d = DateTime(d.year, d.month, d.day + 1)) {
      sum += dayTotal(d);
    }
    return sum;
  }

  /// Sum of one category across [start]..[endInclusive].
  double columnBetween(String column, DateTime start, DateTime endInclusive) {
    if (column == totalColumn) return totalBetween(start, endInclusive);
    var sum = 0.0;
    for (var d = DateTime(start.year, start.month, start.day);
        !d.isAfter(endInclusive);
        d = DateTime(d.year, d.month, d.day + 1)) {
      sum += double.tryParse((_rowFor(d)[column] as String?) ?? '') ?? 0;
    }
    return sum;
  }

  // ---- pending amounts ----

  List<PendingEntry> get pending {
    final raw = _box.get(_pendingKey, defaultValue: <dynamic>[]) as List;
    final list = raw
        .map((e) => PendingEntry.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => a.due.compareTo(b.due));
    return list;
  }

  Future<void> _savePending(List<PendingEntry> list) =>
      _box.put(_pendingKey, [for (final e in list) e.toMap()]);

  Future<void> upsertPending(PendingEntry entry) async {
    final list = pending;
    final i = list.indexWhere((e) => e.id == entry.id);
    if (i >= 0) {
      list[i] = entry;
    } else {
      list.add(entry);
    }
    await _savePending(list);
  }

  Future<void> deletePending(String id) async {
    await _savePending(pending..removeWhere((e) => e.id == id));
  }

  double get totalOwedToMe => pending
      .where((e) => !e.settled && e.owedToMe)
      .fold(0.0, (s, e) => s + e.amount);

  double get totalIOwe => pending
      .where((e) => !e.settled && !e.owedToMe)
      .fold(0.0, (s, e) => s + e.amount);

  Map<String, dynamic> _rowFor(DateTime date) {
    final raw = _box.get(_dateKey(date));
    return raw == null ? {} : Map<String, dynamic>.from(raw as Map);
  }

  String _dateKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  bool _isDateKey(String s) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s);

  // ---- backup / restore ----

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
