import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/reminder.dart';
import 'reminder_repository.dart';

/// Exports active reminders as a standard .ics (iCalendar) file that any
/// calendar app can import — a read-only snapshot, not a two-way sync.
class IcsExportService {
  IcsExportService._();
  static final IcsExportService instance = IcsExportService._();

  static const _weekdayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  int get exportableCount =>
      ReminderRepository.instance.all.where((r) => r.active).length;

  String buildIcs() {
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//smart_reminder//EN',
      'CALSCALE:GREGORIAN',
    ];
    final stamp = _fmt(DateTime.now().toUtc(), utc: true);
    var seq = 0;
    for (final r in ReminderRepository.instance.all) {
      if (!r.active) continue;
      for (final start in _starts(r)) {
        seq++;
        lines.add('BEGIN:VEVENT');
        lines.add('UID:${r.id}-$seq@smart-reminder');
        lines.add('DTSTAMP:$stamp');
        lines.add('DTSTART:${_fmt(start)}');
        lines.add('SUMMARY:${_escape(r.title)}');
        if ((r.note ?? '').isNotEmpty) {
          lines.add('DESCRIPTION:${_escape(r.note!)}');
        }
        final rrule = _rrule(r);
        if (rrule != null) lines.add('RRULE:$rrule');
        lines.add('END:VEVENT');
      }
    }
    lines.add('END:VCALENDAR');
    return lines.join('\r\n');
  }

  /// One DTSTART per event a reminder needs — usually one, but an "interval"
  /// reminder needs one per daily pulse (a single RRULE can't express
  /// "N times a day").
  List<DateTime> _starts(Reminder r) {
    if (r.type == ReminderType.interval) {
      final count = r.repeatCount ?? 1;
      final gap = r.intervalMinutes ?? 60;
      final startMin = r.dateTime.hour * 60 + r.dateTime.minute;
      final now = DateTime.now();
      final base = DateTime(now.year, now.month, now.day);
      return [
        for (var i = 0; i < count; i++)
          base.add(Duration(minutes: startMin + i * gap)),
      ];
    }
    return [r.nextOccurrence(DateTime.now()) ?? r.dateTime];
  }

  String? _rrule(Reminder r) {
    switch (r.type) {
      case ReminderType.once:
        return null;
      case ReminderType.daily:
      case ReminderType.interval:
        return 'FREQ=DAILY';
      case ReminderType.everyNDays:
        return 'FREQ=DAILY;INTERVAL=${r.intervalDays ?? 1}';
      case ReminderType.weekly:
        return 'FREQ=WEEKLY;BYDAY=${_weekdayCodes[(r.weekday ?? 1) - 1]}';
      case ReminderType.monthly:
        return 'FREQ=MONTHLY;BYMONTHDAY=${r.dateTime.day}';
      case ReminderType.birthday:
        return 'FREQ=YEARLY';
    }
  }

  String _fmt(DateTime dt, {bool utc = false}) {
    String p2(int n) => n.toString().padLeft(2, '0');
    final base = '${dt.year}${p2(dt.month)}${p2(dt.day)}T'
        '${p2(dt.hour)}${p2(dt.minute)}${p2(dt.second)}';
    return utc ? '${base}Z' : base;
  }

  String _escape(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll(',', '\\,')
      .replaceAll(';', '\\;')
      .replaceAll('\n', '\\n');

  Future<void> shareIcs() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/smart_reminder.ics');
    await file.writeAsString(buildIcs());
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/calendar')],
      subject: 'Personal Tracker — calendar export',
    );
  }
}
