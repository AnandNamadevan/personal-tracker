import 'package:flutter/material.dart';

import '../models/reminder.dart';

/// A bright, distinct colour per reminder type — used for list icons, empty
/// states and accents so the app reads as colourful rather than monochrome.
const Map<ReminderType, Color> _typeColors = {
  ReminderType.once: Color(0xFF4C8DFF),
  ReminderType.weekly: Color(0xFF9B6BFF),
  ReminderType.daily: Color(0xFF17B5A6),
  ReminderType.monthly: Color(0xFFFF8A3D),
  ReminderType.everyNDays: Color(0xFF3FBF6F),
  ReminderType.interval: Color(0xFF23C4E0),
  ReminderType.birthday: Color(0xFFFF5C93),
};

Color reminderTypeColor(ReminderType type) =>
    _typeColors[type] ?? const Color(0xFF4C8DFF);

/// Optional labels a reminder can be tagged with. The list is a starting set;
/// a reminder may also carry any custom string (kept from an old backup or a
/// future editor) and still gets a stable colour.
const List<String> kReminderCategories = [
  'Work',
  'Personal',
  'Health',
  'Finance',
  'Family',
  'Study',
  'Errands',
];

const Map<String, Color> _fixedColors = {
  'Work': Color(0xFF4E79A7),
  'Personal': Color(0xFF59A14F),
  'Health': Color(0xFFE15759),
  'Finance': Color(0xFFF28E2B),
  'Family': Color(0xFFB07AA1),
  'Study': Color(0xFF76B7B2),
  'Errands': Color(0xFFEDC948),
};

/// A stable colour for [name]. Null / empty -> a neutral scheme colour.
Color categoryColor(String? name, ColorScheme scheme) {
  if (name == null || name.isEmpty) return scheme.outlineVariant;
  final fixed = _fixedColors[name];
  if (fixed != null) return fixed;
  // Deterministic hue for any other string.
  final hue = (name.hashCode % 360).abs().toDouble();
  return HSLColor.fromAHSL(1, hue, 0.45, 0.55).toColor();
}
