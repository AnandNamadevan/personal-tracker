/// Offline, on-device parsing of a spoken expense entry like
/// "expense today fuel 500", "fuel 500", "yesterday I spent 200 on tea", or
/// "add 40 rupees for snacks" into a category name, an amount, and a date.
/// No network/API calls — this only ever sees the text speech_to_text
/// already recognized on-device.
class ParsedExpense {
  final String category;
  final double amount;
  final DateTime date;
  const ParsedExpense(
      {required this.category, required this.amount, required this.date});
}

class ExpenseVoiceParser {
  ExpenseVoiceParser._();

  // Filler/connector words that never form part of the category name.
  static const _stopWords = {
    'expense',
    'expenses',
    'add',
    'log',
    'record',
    'spent',
    'spend',
    'spending',
    'i',
    'on',
    'for',
    'of',
    'a',
    'an',
    'the',
    'in',
    'to',
    'today',
    'yesterday',
    'rs',
    'rupee',
    'rupees',
    'inr',
    'rp',
  };

  /// Returns null if no plausible amount could be found — the caller should
  /// treat that as "couldn't understand, please try again or edit manually".
  static ParsedExpense? parse(String text, {required DateTime now}) {
    final lower = text.trim().toLowerCase();
    if (lower.isEmpty) return null;

    final date = _extractDate(lower, now);

    final amountMatch =
        RegExp(r'(\d+(?:\.\d+)?)').firstMatch(lower.replaceAll(',', ''));
    if (amountMatch == null) return null;
    final amount = double.tryParse(amountMatch.group(1)!);
    if (amount == null || amount <= 0) return null;

    // Everything else, minus the matched number and filler words, is the
    // category — e.g. "expense today fuel 500" -> "fuel".
    var rest = lower.replaceRange(
        amountMatch.start, amountMatch.end, ' ');
    rest = rest.replaceAll(RegExp(r'\byesterday\b'), ' ');
    rest = rest.replaceAll(RegExp(r'\btoday\b'), ' ');
    final words = rest
        .split(RegExp(r'[^a-z]+'))
        .where((w) => w.isNotEmpty && !_stopWords.contains(w))
        .toList();
    if (words.isEmpty) return null;

    final category = words.join(' ');
    return ParsedExpense(
      category: _titleCase(category),
      amount: amount,
      date: date,
    );
  }

  static DateTime _extractDate(String lower, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (RegExp(r'\byesterday\b').hasMatch(lower)) {
      return today.subtract(const Duration(days: 1));
    }
    return today;
  }

  static String _titleCase(String s) => s
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}
