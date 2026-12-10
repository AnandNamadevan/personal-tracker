import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'hive_encryption.dart';

/// The three lists of the "10·10·10 rule" — a short reflection practice:
/// write ten things you want, ten you're thankful for and ten you love doing.
enum WellbeingList {
  desires('Desires', '✨', 'Ten things you want in your life'),
  gratitude('Gratitude', '🙏', "Ten things you're thankful for"),
  loveToDo('Love to do', '❤️', 'Ten things that light you up');

  const WellbeingList(this.label, this.emoji, this.blurb);

  final String label;
  final String emoji;
  final String blurb;
}

class WellbeingItem {
  final String id;
  String text;
  bool done; // only meaningful for the "love to do" list
  final DateTime createdAt;

  WellbeingItem({
    required this.id,
    required this.text,
    this.done = false,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'text': text,
        'done': done,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory WellbeingItem.fromMap(Map map) => WellbeingItem(
        id: (map['id'] as String?) ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        text: (map['text'] as String?) ?? '',
        done: map['done'] as bool? ?? false,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (map['createdAt'] as num?)?.toInt() ?? 0),
      );
}

/// Local storage for the 10·10·10 lists. Plain dynamic Hive box — values are
/// List/String, no TypeAdapter/codegen.
class WellbeingRepository {
  WellbeingRepository._();
  static final WellbeingRepository instance = WellbeingRepository._();

  static const _boxName = 'wellbeing';
  static const _reviewedKey = 'last_reviewed';
  static const _reminderIdKey = 'review_reminder_id';

  /// The "10" in 10·10·10 — the number of items each list aims for.
  static const target = 10;

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  String _key(WellbeingList list) => 'list_${list.name}';

  List<WellbeingItem> items(WellbeingList list) {
    final raw = _box.get(_key(list), defaultValue: <dynamic>[]) as List;
    return raw
        .map((e) => WellbeingItem.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();
  }

  /// How many non-empty items the list holds (for the "7 / 10" progress).
  int filledCount(WellbeingList list) =>
      items(list).where((e) => e.text.trim().isNotEmpty).length;

  Future<void> _save(WellbeingList list, List<WellbeingItem> value) =>
      _box.put(_key(list), [for (final e in value) e.toMap()]);

  Future<void> add(WellbeingList list, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final value = items(list)
      ..add(WellbeingItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        text: trimmed,
        createdAt: DateTime.now(),
      ));
    await _save(list, value);
  }

  Future<void> edit(WellbeingList list, String id, String text) async {
    final value = items(list);
    final i = value.indexWhere((e) => e.id == id);
    if (i < 0) return;
    value[i].text = text.trim();
    await _save(list, value);
  }

  Future<void> toggleDone(WellbeingList list, String id) async {
    final value = items(list);
    final i = value.indexWhere((e) => e.id == id);
    if (i < 0) return;
    value[i].done = !value[i].done;
    await _save(list, value);
  }

  Future<void> remove(WellbeingList list, String id) async {
    await _save(list, items(list)..removeWhere((e) => e.id == id));
  }

  /// Re-insert a removed item (for undo).
  Future<void> insertAt(
      WellbeingList list, int index, WellbeingItem item) async {
    final value = items(list);
    value.insert(index.clamp(0, value.length), item);
    await _save(list, value);
  }

  Future<void> reorder(WellbeingList list, int oldIndex, int newIndex) async {
    final value = items(list);
    if (newIndex > oldIndex) newIndex -= 1;
    value.insert(newIndex, value.removeAt(oldIndex));
    await _save(list, value);
  }

  DateTime? get lastReviewed {
    final raw = _box.get(_reviewedKey) as String?;
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> markReviewed() =>
      _box.put(_reviewedKey, DateTime.now().toIso8601String());

  /// Id of the optional weekly "revisit your lists" reminder, if the user
  /// turned it on.
  String? get reviewReminderId => _box.get(_reminderIdKey) as String?;

  Future<void> setReviewReminderId(String? id) =>
      id == null ? _box.delete(_reminderIdKey) : _box.put(_reminderIdKey, id);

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
