import 'package:flutter/material.dart';

/// Preset category packs offered on the empty Manage Expense screen.
class ExpensePreset {
  final String name;
  final IconData icon;
  final List<String> categories;
  const ExpensePreset(this.name, this.icon, this.categories);
}

const List<ExpensePreset> kExpensePresets = [
  ExpensePreset('Daily essentials', Icons.local_cafe_outlined,
      ['Tea/Coffee', 'Food', 'Travel', 'Snacks']),
  ExpensePreset('Monthly bills', Icons.receipt_long_outlined,
      ['Rent', 'Electricity', 'Water', 'Internet', 'Phone']),
  ExpensePreset('Shopping', Icons.shopping_bag_outlined,
      ['Groceries', 'Clothes', 'Household', 'Personal care']),
  ExpensePreset('Getting around', Icons.directions_bus_outlined,
      ['Fuel', 'Auto/Cab', 'Parking', 'Maintenance']),
];

const _fixedColors = <String, Color>{
  'Tea/Coffee': Color(0xFF8D6E63),
  'Food': Color(0xFFFF7043),
  'Travel': Color(0xFF42A5F5),
  'Snacks': Color(0xFFFFB300),
  'Rent': Color(0xFF7E57C2),
  'Electricity': Color(0xFFFFCA28),
  'Water': Color(0xFF26C6DA),
  'Internet': Color(0xFF5C6BC0),
  'Phone': Color(0xFF26A69A),
  'Groceries': Color(0xFF66BB6A),
  'Clothes': Color(0xFFEC407A),
  'Household': Color(0xFF9CCC65),
  'Personal care': Color(0xFFAB47BC),
  'Fuel': Color(0xFFEF5350),
  'Auto/Cab': Color(0xFFFFA726),
  'Parking': Color(0xFF78909C),
  'Maintenance': Color(0xFF8D6E63),
};

/// A stable colour for an expense category.
Color expenseCategoryColor(String name) {
  final fixed = _fixedColors[name];
  if (fixed != null) return fixed;
  final hue = (name.hashCode % 360).abs().toDouble();
  return HSLColor.fromAHSL(1, hue, 0.55, 0.55).toColor();
}
