import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import 'notification_service.dart';
import 'reminder_repository.dart';

class IcsImportException implements Exception {
  final String message;
  const IcsImportException(this.message);
  @override
  String toString() => message;
}

class IcsImportResult {
  final int imported;
  const IcsImportResult(this.imported);
}

class _ParsedEvent {
  final String title;
  final String? description;
  final DateTime start;
  final String? rrule;
  const _ParsedEvent(
      {required this.title, this.description, required this.start, this.rrule});
}

/// Imports reminders from pasted .ics (iCalendar) text — the counterpart to
/// [IcsExportService]. Handles the common subset any calendar app exports:
/// VEVENT SUMMARY/DESCRIPTION/DTSTART and a simple RRULE (FREQ=DAILY/WEEKLY/
/// MONTHLY/YEARLY, BYDAY, BYMONTHDAY, INTERVAL). Ignores timezone (TZID)
/// correctness — DTSTART's clock time is taken as-is, which matches how the
/// reminder would already display it on this device in the common case.
class IcsImportService {
  IcsImportService._();

  static const _weekdayCodes = {
    'MO': DateTime.monday,
    'TU': DateTime.tuesday,
    'WE': DateTime.wednesday,
    'TH': DateTime.thursday,
    'FR': DateTime.friday,
    'SA': DateTime.saturday,
    'SU': DateTime.sunday,
  };

  static Future<IcsImportResult> importIcs(String raw) async {
    final events = _parse(raw);
    if (events.isEmpty) {
      throw const IcsImportException('No events found in that file.');
    }

    final repo = ReminderRepository.instance;
    const uuid = Uuid();
    var created = 0;

    for (final ev in events) {
      created += await _createFromEvent(ev, repo, uuid);
    }
    return IcsImportResult(created);
  }

  static Future<int> _createFromEvent(
      _ParsedEvent ev, ReminderRepository repo, Uuid uuid) async {
    final params = <String, String>{};
    if (ev.rrule != null) {
      for (final part in ev.rrule!.split(';')) {
        final kv = part.split('=');
        if (kv.length == 2) params[kv[0].toUpperCase()] = kv[1];
      }
    }

    Future<void> save({
      required ReminderType type,
      required DateTime dateTime,
      int? weekday,
      int? intervalDays,
    }) async {
      final reminder = Reminder(
        id: uuid.v4(),
        title: ev.title,
        rawText: ev.title,
        dateTime: dateTime,
        type: type,
        weekday: weekday,
        intervalDays: intervalDays,
        note: ev.description,
        notificationId: type == ReminderType.interval
            ? repo.nextNotificationIdBlock(Reminder.intervalIdBlock)
            : repo.nextNotificationId(),
      );
      await repo.put(reminder);
      await NotificationService.instance.schedule(reminder);
    }

    switch (params['FREQ']) {
      case 'DAILY':
        final interval = int.tryParse(params['INTERVAL'] ?? '1') ?? 1;
        if (interval > 1) {
          await save(
              type: ReminderType.everyNDays,
              dateTime: ev.start,
              intervalDays: interval);
        } else {
          await save(
              type: ReminderType.daily,
              dateTime: DateTime(2000, 1, 1, ev.start.hour, ev.start.minute));
        }
        return 1;
      case 'WEEKLY':
        final days = _weekdaysFromByDay(params['BYDAY']) ?? [ev.start.weekday];
        for (final wd in days) {
          await save(
              type: ReminderType.weekly,
              dateTime: DateTime(2000, 1, 1, ev.start.hour, ev.start.minute),
              weekday: wd);
        }
        return days.length;
      case 'MONTHLY':
        await save(
            type: ReminderType.monthly,
            dateTime: DateTime(
                2000, 1, ev.start.day, ev.start.hour, ev.start.minute));
        return 1;
      case 'YEARLY':
        await save(
            type: ReminderType.birthday,
            dateTime: DateTime(2000, ev.start.month, ev.start.day,
                ev.start.hour, ev.start.minute));
        return 1;
      default:
        await save(type: ReminderType.once, dateTime: ev.start);
        return 1;
    }
  }

  static List<int>? _weekdaysFromByDay(String? byDay) {
    if (byDay == null) return null;
    final days = <int>[];
    for (final code in byDay.split(',')) {
      final trimmed = code.trim().toUpperCase();
      final key =
          trimmed.length >= 2 ? trimmed.substring(trimmed.length - 2) : trimmed;
      final wd = _weekdayCodes[key];
      if (wd != null) days.add(wd);
    }
    return days.isEmpty ? null : days;
  }

  static List<_ParsedEvent> _parse(String raw) {
    // RFC5545 line folding: a line starting with a space/tab continues the
    // previous line.
    final unfolded = <String>[];
    for (final line in raw.split(RegExp(r'\r\n|\r|\n'))) {
      if (line.isEmpty) continue;
      if ((line.startsWith(' ') || line.startsWith('\t')) &&
          unfolded.isNotEmpty) {
        unfolded[unfolded.length - 1] += line.substring(1);
      } else {
        unfolded.add(line);
      }
    }

    final events = <_ParsedEvent>[];
    Map<String, String>? current;
    for (final line in unfolded) {
      final trimmed = line.trim();
      if (trimmed == 'BEGIN:VEVENT') {
        current = {};
        continue;
      }
      if (trimmed == 'END:VEVENT') {
        if (current != null) {
          final ev = _toEvent(current);
          if (ev != null) events.add(ev);
        }
        current = null;
        continue;
      }
      if (current == null) continue;
      final idx = line.indexOf(':');
      if (idx == -1) continue;
      final key = line.substring(0, idx).split(';').first.toUpperCase();
      current[key] = line.substring(idx + 1);
    }
    return events;
  }

  static _ParsedEvent? _toEvent(Map<String, String> fields) {
    final summary = fields['SUMMARY'];
    final dtstartRaw = fields['DTSTART'];
    if (summary == null || dtstartRaw == null) return null;
    final start = _parseDate(dtstartRaw);
    if (start == null) return null;
    final description = fields['DESCRIPTION'];
    return _ParsedEvent(
      title: _unescape(summary),
      description: description == null ? null : _unescape(description),
      start: start,
      rrule: fields['RRULE'],
    );
  }

  static DateTime? _parseDate(String raw) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?)?')
        .firstMatch(raw);
    if (m == null) return null;
    try {
      return DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
        m.group(4) != null ? int.parse(m.group(4)!) : 9,
        m.group(5) != null ? int.parse(m.group(5)!) : 0,
      );
    } catch (_) {
      return null;
    }
  }

  static String _unescape(String s) => s
      .replaceAll('\\n', ' ')
      .replaceAll('\\,', ',')
      .replaceAll('\\;', ';')
      .replaceAll('\\\\', '\\');
}
