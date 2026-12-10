/// Offline, on-device parsing of free-text reminders like
/// "today 4pm i want to eat dosa" or "every monday 9am gym".
/// No network/API calls — everything runs locally on the phone.
class ParsedReminder {
  final String title;
  final DateTime dateTime;
  final int? weekday; // set only by parseWeekly

  ParsedReminder({required this.title, required this.dateTime, this.weekday});
}

class _Span {
  final int start;
  final int end;
  const _Span(this.start, this.end);
}

class _TimeOfDay {
  final int hour;
  final int minute;
  final int start;
  final int end;
  const _TimeOfDay(this.hour, this.minute, this.start, this.end);
}

class _DateSpan {
  final DateTime date;
  final int start;
  final int end;
  const _DateSpan(this.date, this.start, this.end);
}

class _WeekdaySpan {
  final int value;
  final int start;
  final int end;
  const _WeekdaySpan(this.value, this.start, this.end);
}

class NlpParser {
  NlpParser._();

  static const Map<String, int> _weekdayMap = {
    'monday': DateTime.monday,
    'mon': DateTime.monday,
    'tuesday': DateTime.tuesday,
    'tue': DateTime.tuesday,
    'tues': DateTime.tuesday,
    'wednesday': DateTime.wednesday,
    'wed': DateTime.wednesday,
    'thursday': DateTime.thursday,
    'thu': DateTime.thursday,
    'thurs': DateTime.thursday,
    'friday': DateTime.friday,
    'fri': DateTime.friday,
    'saturday': DateTime.saturday,
    'sat': DateTime.saturday,
    'sunday': DateTime.sunday,
    'sun': DateTime.sunday,
  };

  static const Map<String, int> _monthMap = {
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };

  static final RegExp _hhmmRegex =
      RegExp(r'\b(\d{1,2})[:.](\d{2})\s*(am|pm)?\b', caseSensitive: false);
  static final RegExp _hourAmPmRegex =
      RegExp(r'\b(\d{1,2})\s*(am|pm)\b', caseSensitive: false);
  static final RegExp _noonRegex = RegExp(r'\bnoon\b', caseSensitive: false);
  static final RegExp _midnightRegex =
      RegExp(r'\bmidnight\b', caseSensitive: false);

  static final RegExp _relativeRegex = RegExp(
      r'\bin\s+(\d{1,3})\s+(hours?|hrs?|days?|weeks?|months?)\b',
      caseSensitive: false);

  static final RegExp _numericDateRegex =
      RegExp(r'\b(\d{1,2})[/\-](\d{1,2})(?:[/\-](\d{2,4}))?\b');
  static final RegExp _monthDayRegex = RegExp(
    r'\b(\d{1,2})(?:st|nd|rd|th)?\s+(jan|january|feb|february|mar|march|apr|april|may|jun|june|jul|july|aug|august|sep|sept|september|oct|october|nov|november|dec|december)\b',
    caseSensitive: false,
  );
  static final RegExp _dayMonthRegex = RegExp(
    r'\b(jan|january|feb|february|mar|march|apr|april|may|jun|june|jul|july|aug|august|sep|sept|september|oct|october|nov|november|dec|december)\s+(\d{1,2})(?:st|nd|rd|th)?\b',
    caseSensitive: false,
  );

  static const List<String> _fillerPhrases = [
    'remind me to',
    'reminder to',
    'remind me',
    'set a reminder to',
    'set a reminder',
    'i want to',
    'i need to',
    'i have to',
    'please',
    'note that',
    "don't forget to",
    'do not forget to',
  ];

  /// Parses text typed in the "Reminders" (one-off) tab, e.g.
  /// "today 4pm i want to eat dosa" -> title "Eat dosa" at today 16:00.
  static ParsedReminder parseOnce(String input, {DateTime? now}) {
    now ??= DateTime.now();
    final lower = input.toLowerCase();
    final removeSpans = <_Span>[];

    final time = _extractTime(lower);
    if (time != null) removeSpans.add(_Span(time.start, time.end));

    // "in 3 days", "in 2 weeks", "in 5 hours" — relative offsets from now.
    final relative = _relativeRegex.firstMatch(lower);
    if (relative != null) {
      final n = int.parse(relative.group(1)!);
      final unit = relative.group(2)!;
      removeSpans.add(_Span(relative.start, relative.end));
      DateTime base;
      if (unit.startsWith('h')) {
        base = now.add(Duration(hours: n));
      } else if (unit.startsWith('w')) {
        base = now.add(Duration(days: n * 7));
      } else if (unit.startsWith('mon')) {
        base = DateTime(now.year, now.month + n, now.day, now.hour, now.minute);
      } else {
        base = now.add(Duration(days: n));
      }
      final h = time?.hour ?? (unit.startsWith('h') ? base.hour : 9);
      final m = time?.minute ?? (unit.startsWith('h') ? base.minute : 0);
      final result = DateTime(base.year, base.month, base.day, h, m);
      return ParsedReminder(
          title: _cleanTitle(input, removeSpans), dateTime: result);
    }

    DateTime datePart;
    var matchedExplicitDate = false;

    final dateSpan =
        _extractNumericDate(lower, now) ?? _extractMonthDayDate(lower, now);

    if (dateSpan != null) {
      datePart = dateSpan.date;
      matchedExplicitDate = true;
      removeSpans.add(_Span(dateSpan.start, dateSpan.end));
    } else if (lower.contains('tomorrow')) {
      datePart = now.add(const Duration(days: 1));
      matchedExplicitDate = true;
      final span = _spanOf(lower, 'tomorrow');
      if (span != null) removeSpans.add(span);
    } else if (lower.contains('today')) {
      datePart = now;
      matchedExplicitDate = true;
      final span = _spanOf(lower, 'today');
      if (span != null) removeSpans.add(span);
    } else {
      final weekdaySpan = _extractWeekday(lower);
      if (weekdaySpan != null) {
        datePart =
            _nextDateForWeekday(now, weekdaySpan.value, includeToday: true);
        matchedExplicitDate = true;
        removeSpans.add(_Span(weekdaySpan.start, weekdaySpan.end));
      } else {
        datePart = now;
      }
    }

    final hour = time?.hour ?? 9;
    final minute = time?.minute ?? 0;
    var result =
        DateTime(datePart.year, datePart.month, datePart.day, hour, minute);

    // No explicit date and the time already passed today -> assume tomorrow.
    if (!matchedExplicitDate && result.isBefore(now)) {
      result = result.add(const Duration(days: 1));
    }

    final title = _cleanTitle(input, removeSpans);
    return ParsedReminder(title: title, dateTime: result);
  }

  /// Parses text typed in the "Weekly" (recurring) tab, e.g.
  /// "every monday 9am gym" -> title "Gym", repeats every Monday at 09:00.
  static ParsedReminder parseWeekly(String input, {DateTime? now}) {
    now ??= DateTime.now();
    final lower = input.toLowerCase();
    final removeSpans = <_Span>[];

    final time = _extractTime(lower);
    if (time != null) removeSpans.add(_Span(time.start, time.end));

    final weekdaySpan = _extractWeekday(lower);
    final weekday = weekdaySpan?.value ?? now.weekday;
    if (weekdaySpan != null) {
      removeSpans.add(_Span(weekdaySpan.start, weekdaySpan.end));
    }

    for (final word in ['every week', 'each week', 'weekly', 'every']) {
      final span = _spanOf(lower, word);
      if (span != null) removeSpans.add(span);
    }

    final hour = time?.hour ?? 9;
    final minute = time?.minute ?? 0;
    final refDate = _nextDateForWeekday(now, weekday, includeToday: true);
    final result =
        DateTime(refDate.year, refDate.month, refDate.day, hour, minute);

    final title = _cleanTitle(input, removeSpans);
    return ParsedReminder(title: title, dateTime: result, weekday: weekday);
  }

  /// Parses text typed in the "Daily" (recurring) tab, e.g.
  /// "every day 9am take medicine" -> title "Take medicine", repeats daily
  /// at 09:00.
  static ParsedReminder parseDaily(String input, {DateTime? now}) {
    now ??= DateTime.now();
    final lower = input.toLowerCase();
    final removeSpans = <_Span>[];

    final time = _extractTime(lower);
    if (time != null) removeSpans.add(_Span(time.start, time.end));

    for (final word in [
      'every day',
      'each day',
      'everyday',
      'daily',
      'every',
    ]) {
      final span = _spanOf(lower, word);
      if (span != null) removeSpans.add(span);
    }

    final hour = time?.hour ?? 9;
    final minute = time?.minute ?? 0;
    final result = DateTime(now.year, now.month, now.day, hour, minute);

    final title = _cleanTitle(input, removeSpans);
    return ParsedReminder(title: title, dateTime: result);
  }

  /// Parses text typed in the "Monthly" tab, e.g.
  /// "15th 9am pay rent" -> title "Pay rent", repeats on the 15th at 09:00.
  /// The day-of-month is stored in the returned dateTime's day field.
  static ParsedReminder parseMonthly(String input, {DateTime? now}) {
    now ??= DateTime.now();
    final lower = input.toLowerCase();
    final removeSpans = <_Span>[];

    final time = _extractTime(lower);
    if (time != null) removeSpans.add(_Span(time.start, time.end));

    final daySpan = _extractDayOfMonth(lower, exclude: time);
    final day = daySpan?.value ?? now.day;
    if (daySpan != null) removeSpans.add(_Span(daySpan.start, daySpan.end));

    for (final word in [
      'every month',
      'each month',
      'monthly',
      'on the',
      'every',
    ]) {
      final span = _spanOf(lower, word);
      if (span != null) removeSpans.add(span);
    }

    final hour = time?.hour ?? 9;
    final minute = time?.minute ?? 0;
    // Year/month here are placeholders — only day + time matter for monthly.
    final result = DateTime(2000, 1, day, hour, minute);

    final title = _cleanTitle(input, removeSpans);
    return ParsedReminder(title: title, dateTime: result);
  }

  static final RegExp _dayOfMonthRegex =
      RegExp(r'\b([12]?\d|3[01])(?:st|nd|rd|th)?\b');

  static _WeekdaySpan? _extractDayOfMonth(String lower, {_TimeOfDay? exclude}) {
    for (final m in _dayOfMonthRegex.allMatches(lower)) {
      // Skip a number that's actually inside the matched time span.
      if (exclude != null &&
          m.start >= exclude.start &&
          m.start < exclude.end) {
        continue;
      }
      final value = int.parse(m.group(1)!);
      if (value < 1 || value > 31) continue;
      return _WeekdaySpan(value, m.start, m.end);
    }
    return null;
  }

  // ---- helpers ----

  static _TimeOfDay? _extractTime(String lower) {
    final candidates = <_TimeOfDay>[];

    for (final m in _hhmmRegex.allMatches(lower)) {
      var hour = int.parse(m.group(1)!);
      final minute = int.parse(m.group(2)!);
      hour = _normalizeHour(hour, m.group(3));
      candidates.add(_TimeOfDay(hour, minute, m.start, m.end));
    }
    for (final m in _hourAmPmRegex.allMatches(lower)) {
      if (candidates.any((c) => m.start >= c.start && m.start < c.end)) {
        continue;
      }
      var hour = int.parse(m.group(1)!);
      hour = _normalizeHour(hour, m.group(2));
      candidates.add(_TimeOfDay(hour, 0, m.start, m.end));
    }
    final noon = _noonRegex.firstMatch(lower);
    if (noon != null) candidates.add(_TimeOfDay(12, 0, noon.start, noon.end));
    final midnight = _midnightRegex.firstMatch(lower);
    if (midnight != null) {
      candidates.add(_TimeOfDay(0, 0, midnight.start, midnight.end));
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => a.start.compareTo(b.start));
    return candidates.first;
  }

  static int _normalizeHour(int hour, String? ampm) {
    if (ampm == null) return hour % 24;
    final isPm = ampm.toLowerCase() == 'pm';
    hour = hour % 12;
    if (isPm) hour += 12;
    return hour;
  }

  static _DateSpan? _extractNumericDate(String lower, DateTime now) {
    final m = _numericDateRegex.firstMatch(lower);
    if (m == null) return null;
    final a = int.parse(m.group(1)!);
    final b = int.parse(m.group(2)!);
    final yearGroup = m.group(3);
    var year = now.year;
    if (yearGroup != null) {
      year = int.parse(yearGroup);
      if (year < 100) year += 2000;
    }
    // Assume day/month order; fall back to month/day if day can't be valid.
    var day = a;
    var month = b;
    if (a > 31 || (a > 12 && b <= 12)) {
      day = b;
      month = a;
    }
    if (month < 1 || month > 12) return null;
    try {
      var date = DateTime(year, month, day);
      if (yearGroup == null &&
          date.isBefore(DateTime(now.year, now.month, now.day))) {
        date = DateTime(year + 1, month, day);
      }
      return _DateSpan(date, m.start, m.end);
    } catch (_) {
      return null;
    }
  }

  static _DateSpan? _extractMonthDayDate(String lower, DateTime now) {
    var m = _monthDayRegex.firstMatch(lower);
    int day, month;
    if (m != null) {
      day = int.parse(m.group(1)!);
      month = _monthMap[m.group(2)!.toLowerCase()]!;
    } else {
      m = _dayMonthRegex.firstMatch(lower);
      if (m == null) return null;
      month = _monthMap[m.group(1)!.toLowerCase()]!;
      day = int.parse(m.group(2)!);
    }
    try {
      var date = DateTime(now.year, month, day);
      if (date.isBefore(DateTime(now.year, now.month, now.day))) {
        date = DateTime(now.year + 1, month, day);
      }
      return _DateSpan(date, m.start, m.end);
    } catch (_) {
      return null;
    }
  }

  static _WeekdaySpan? _extractWeekday(String lower) {
    for (final entry in _weekdayMap.entries) {
      final regex = RegExp(r'\b' + entry.key + r'\b', caseSensitive: false);
      final m = regex.firstMatch(lower);
      if (m != null) return _WeekdaySpan(entry.value, m.start, m.end);
    }
    return null;
  }

  static DateTime _nextDateForWeekday(DateTime from, int weekday,
      {bool includeToday = false}) {
    final today = DateTime(from.year, from.month, from.day);
    var diff = (weekday - today.weekday) % 7;
    if (diff == 0 && !includeToday) diff = 7;
    return today.add(Duration(days: diff));
  }

  static _Span? _spanOf(String lower, String phrase) {
    final index = lower.indexOf(phrase);
    if (index == -1) return null;
    return _Span(index, index + phrase.length);
  }

  static String _cleanTitle(String original, List<_Span> removeSpans) {
    final sorted = [...removeSpans]..sort((a, b) => b.start.compareTo(a.start));
    var result = original;
    for (final span in sorted) {
      if (span.start < 0 || span.end > result.length || span.start > span.end) {
        continue;
      }
      result = result.replaceRange(span.start, span.end, '');
    }

    var lower = result.toLowerCase();
    for (final phrase in _fillerPhrases) {
      final index = lower.indexOf(phrase);
      if (index != -1) {
        result = result.replaceRange(index, index + phrase.length, '');
        lower = result.toLowerCase();
      }
    }

    result = result.replaceAll(RegExp(r'\s+'), ' ').trim();
    result = result.replaceAll(
        RegExp(r'^(at|on|to|for|,|-)\s+', caseSensitive: false), '');
    result = result.replaceAll(
        RegExp(r'\s+(at|on|to|for)$', caseSensitive: false), '');
    result = result.trim();

    if (result.isEmpty) return 'Reminder';
    return result[0].toUpperCase() + result.substring(1);
  }
}
