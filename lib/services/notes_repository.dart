import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'hive_encryption.dart';

/// Soft background tints for a note. Index 0 = no tint (plain surface).
const List<Color> kNoteColors = [
  Color(0x00000000), // none
  Color(0xFFFFE9B0), // amber
  Color(0xFFBFE7D0), // mint
  Color(0xFFC9E1FF), // sky
  Color(0xFFF4C7DD), // rose
  Color(0xFFDDD3F5), // lilac
  Color(0xFFFFD5C2), // peach
];

/// A free-text note — not a reminder, it never fires. The first line doubles
/// as the note's title in the list.
class Note {
  final String id;
  String text;
  bool pinned;
  int color; // index into [kNoteColors]
  final DateTime createdAt;
  DateTime updatedAt;

  Note({
    required this.id,
    required this.text,
    this.pinned = false,
    this.color = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  String get title {
    final line = text.trimLeft().split('\n').first.trim();
    return line.isEmpty ? 'Untitled note' : line;
  }

  String get preview {
    final parts = text.trimLeft().split('\n');
    return parts.length > 1 ? parts.sublist(1).join('\n').trim() : '';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'text': text,
        'pinned': pinned,
        'color': color,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory Note.fromMap(Map map) {
    final now = DateTime.now();
    return Note(
      id: (map['id'] as String?) ?? now.microsecondsSinceEpoch.toString(),
      text: (map['text'] as String?) ?? '',
      pinned: map['pinned'] as bool? ?? false,
      color: (map['color'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['createdAt'] as num?)?.toInt() ?? now.millisecondsSinceEpoch),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updatedAt'] as num?)?.toInt() ?? now.millisecondsSinceEpoch),
    );
  }
}

/// Local storage for the "Note" tab. Plain dynamic Hive box — no codegen.
class NotesRepository {
  NotesRepository._();
  static final NotesRepository instance = NotesRepository._();

  static const _boxName = 'notes';
  static const _key = 'list';

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  /// Pinned first, then most-recently-updated first.
  List<Note> get notes {
    final raw = _box.get(_key, defaultValue: <dynamic>[]) as List;
    final list = raw
        .map((e) => Note.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return list;
  }

  Future<void> _save(List<Note> list) =>
      _box.put(_key, [for (final n in list) n.toMap()]);

  Future<void> upsert(Note note) async {
    note.updatedAt = DateTime.now();
    final list = notes;
    final i = list.indexWhere((n) => n.id == note.id);
    if (i >= 0) {
      list[i] = note;
    } else {
      list.add(note);
    }
    await _save(list);
  }

  Future<void> delete(String id) async {
    await _save(notes..removeWhere((n) => n.id == id));
  }

  /// Re-add a deleted note (for undo).
  Future<void> restore(Note note) async {
    final list = notes;
    if (list.any((n) => n.id == note.id)) return;
    list.add(note);
    await _save(list);
  }

  Future<void> togglePin(String id) async {
    final list = notes;
    final i = list.indexWhere((n) => n.id == id);
    if (i < 0) return;
    list[i].pinned = !list[i].pinned;
    list[i].updatedAt = DateTime.now();
    await _save(list);
  }

  Future<void> setColor(String id, int color) async {
    final list = notes;
    final i = list.indexWhere((n) => n.id == id);
    if (i < 0) return;
    list[i].color = color;
    await _save(list);
  }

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
