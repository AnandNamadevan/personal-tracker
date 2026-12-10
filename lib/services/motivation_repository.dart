import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:hive_flutter/hive_flutter.dart';

import 'hive_encryption.dart';

class MotivationSlide {
  final String id;
  String text;
  final DateTime createdAt;
  // Null = use the automatic per-slide colour derived from [id]; set once
  // the user picks their own via the palette icon on the card.
  int? color;
  // Null = the default card text size; set once the user picks their own via
  // the text-size icon on the card.
  double? fontSize;
  // Absolute path to a photo (via MotivationImageService) shown behind the
  // text instead of the usual colour gradient. Null = no photo.
  String? imagePath;

  MotivationSlide({
    required this.id,
    required this.text,
    required this.createdAt,
    this.color,
    this.fontSize,
    this.imagePath,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'text': text,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'color': color,
        'fontSize': fontSize,
        'imagePath': imagePath,
      };

  factory MotivationSlide.fromMap(Map map) => MotivationSlide(
        id: (map['id'] as String?) ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        text: (map['text'] as String?) ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (map['createdAt'] as num?)?.toInt() ?? 0),
        color: (map['color'] as num?)?.toInt(),
        fontSize: (map['fontSize'] as num?)?.toDouble(),
        imagePath: map['imagePath'] as String?,
      );
}

/// Local storage for the "Motivation" slider — a personal deck of short
/// uplifting lines the user writes themselves. Plain dynamic Hive box, same
/// shape as the 10·10·10 lists, minus the "done" flag.
class MotivationRepository {
  MotivationRepository._();
  static final MotivationRepository instance = MotivationRepository._();

  static const _boxName = 'motivation';
  static const _slidesKey = 'slides';

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  List<MotivationSlide> get slides {
    final raw = _box.get(_slidesKey, defaultValue: <dynamic>[]) as List;
    return raw
        .map((e) =>
            MotivationSlide.fromMap(Map<dynamic, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _save(List<MotivationSlide> value) =>
      _box.put(_slidesKey, [for (final s in value) s.toMap()]);

  /// Adds a slide with [text], a photo, or both — at least one is required.
  /// Returns the new slide's id (so a caller can adopt a picked image into
  /// it afterward), or '' if both were empty and nothing was added.
  Future<String> add({String text = '', String? imagePath}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && imagePath == null) return '';
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final value = slides
      ..add(MotivationSlide(
        id: id,
        text: trimmed,
        createdAt: DateTime.now(),
        imagePath: imagePath,
      ));
    await _save(value);
    return id;
  }

  Future<void> edit(String id, String text) async {
    final value = slides;
    final i = value.indexWhere((s) => s.id == id);
    if (i < 0) return;
    value[i].text = text.trim();
    await _save(value);
  }

  /// Sets a custom colour for one slide, or clears it (back to the automatic
  /// per-slide colour) when [color] is null.
  Future<void> setColor(String id, Color? color) async {
    final value = slides;
    final i = value.indexWhere((s) => s.id == id);
    if (i < 0) return;
    value[i].color = color?.toARGB32();
    await _save(value);
  }

  /// Sets a custom text size for one slide, or clears it (back to the
  /// default card size) when [size] is null.
  Future<void> setFontSize(String id, double? size) async {
    final value = slides;
    final i = value.indexWhere((s) => s.id == id);
    if (i < 0) return;
    value[i].fontSize = size;
    await _save(value);
  }

  /// Sets (or clears, when [path] is null) the photo shown behind a slide's
  /// text. Doesn't touch the file on disk — callers own that via
  /// MotivationImageService.
  Future<void> setImage(String id, String? path) async {
    final value = slides;
    final i = value.indexWhere((s) => s.id == id);
    if (i < 0) return;
    value[i].imagePath = path;
    await _save(value);
  }

  Future<void> remove(String id) async {
    await _save(slides..removeWhere((s) => s.id == id));
  }

  /// Re-insert a removed slide (for undo).
  Future<void> insertAt(int index, MotivationSlide slide) async {
    final value = slides;
    value.insert(index.clamp(0, value.length), slide);
    await _save(value);
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    final value = slides;
    if (newIndex > oldIndex) newIndex -= 1;
    value.insert(newIndex, value.removeAt(oldIndex));
    await _save(value);
  }

  // ---- backup / restore ----

  Map<String, dynamic> exportRaw() {
    final out = <String, dynamic>{};
    for (final key in _box.keys) {
      out[key.toString()] = _box.get(key);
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
}
