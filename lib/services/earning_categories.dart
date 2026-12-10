import 'package:flutter/material.dart';

/// Preset source packs offered on the empty Manage Earning screen.
class EarningPreset {
  final String name;
  final IconData icon;
  final List<String> categories;
  const EarningPreset(this.name, this.icon, this.categories);
}

const List<EarningPreset> kEarningPresets = [
  EarningPreset('Job', Icons.work_outline, ['Salary', 'Bonus', 'Overtime']),
  EarningPreset('Freelance', Icons.laptop_mac_outlined,
      ['Freelance', 'Consulting', 'Tips']),
  EarningPreset('Investing', Icons.show_chart,
      ['Sharemarket', 'Dividends', 'Interest']),
  EarningPreset('Side income', Icons.storefront_outlined,
      ['Zepto', 'Rental', 'Cashback', 'Gifts']),
];

const _fixedColors = <String, Color>{
  'Salary': Color(0xFF66BB6A),
  'Bonus': Color(0xFFFFCA28),
  'Overtime': Color(0xFF26A69A),
  'Freelance': Color(0xFF42A5F5),
  'Consulting': Color(0xFF5C6BC0),
  'Tips': Color(0xFFFFB300),
  'Sharemarket': Color(0xFF7E57C2),
  'Dividends': Color(0xFFAB47BC),
  'Interest': Color(0xFF26C6DA),
  'Zepto': Color(0xFFEC407A),
  'Rental': Color(0xFF8D6E63),
  'Cashback': Color(0xFFEF5350),
  'Gifts': Color(0xFFFFA726),
};

/// A stable colour for an earning source.
Color earningCategoryColor(String name) {
  final fixed = _fixedColors[name];
  if (fixed != null) return fixed;
  final hue = (name.hashCode % 360).abs().toDouble();
  return HSLColor.fromAHSL(1, hue, 0.55, 0.55).toColor();
}
