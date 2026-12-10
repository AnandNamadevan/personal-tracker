import 'package:intl/intl.dart';

import 'settings_repository.dart';

/// Formats [n] with the user's chosen currency symbol and a thousands
/// separator, dropping the decimals when the amount is whole (₹4,500 vs
/// ₹4,500.50).
String formatMoney(double n) {
  final symbol = SettingsRepository.instance.currencySymbol;
  final whole = n == n.roundToDouble();
  final f = NumberFormat(whole ? '#,##0' : '#,##0.00');
  return '$symbol${f.format(n)}';
}

/// Common currency symbols offered in Settings.
const List<String> kCurrencySymbols = [
  '₹',
  r'$',
  '€',
  '£',
  '¥',
  '₩',
  '฿',
  'R\$'
];
