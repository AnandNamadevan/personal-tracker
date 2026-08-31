import 'package:flutter_test/flutter_test.dart';
import 'package:smart_reminder/services/nlp_parser.dart';

void main() {
  group('parseMonthly', () {
    test('pulls day-of-month and time out of the text', () {
      final r = NlpParser.parseMonthly('1st 10am pay rent');
      expect(r.dateTime.day, 1);
      expect(r.dateTime.hour, 10);
      expect(r.title, 'Pay rent');
    });

    test('handles "15th" without am/pm', () {
      final r = NlpParser.parseMonthly('15th 9am pay bills');
      expect(r.dateTime.day, 15);
      expect(r.dateTime.hour, 9);
      expect(r.title, 'Pay bills');
    });

    test('day 31 is kept as-is (clamped later when scheduling)', () {
      final r = NlpParser.parseMonthly('31 8pm review budget');
      expect(r.dateTime.day, 31);
      expect(r.dateTime.hour, 20);
    });

    test('falls back to a sensible title when nothing else is left', () {
      final r = NlpParser.parseMonthly('5th');
      expect(r.dateTime.day, 5);
      expect(r.title, isNotEmpty);
    });
  });

  group('parseOnce relative offsets', () {
    final base = DateTime(2026, 1, 10, 12, 0);

    test('"in 3 days" moves the date forward 3 days', () {
      final r = NlpParser.parseOnce('call plumber in 3 days', now: base);
      expect(r.dateTime.day, 13);
      expect(r.title, 'Call plumber');
    });

    test('"in 2 weeks" lands on the date 14 days later', () {
      final r = NlpParser.parseOnce('review in 2 weeks', now: base);
      final d = DateTime(r.dateTime.year, r.dateTime.month, r.dateTime.day);
      expect(d, DateTime(2026, 1, 24));
    });

    test('"in 5 hours" keeps the same day and shifts the time', () {
      final r = NlpParser.parseOnce('stretch in 5 hours', now: base);
      expect(r.dateTime.hour, 17);
      expect(r.dateTime.day, 10);
    });
  });
}
