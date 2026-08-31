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
}
