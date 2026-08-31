import 'package:flutter/material.dart';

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
