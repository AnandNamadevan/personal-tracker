import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/reminder.dart';

/// Local persistence for reminders, backed by Hive (pure Dart, no native DB).
class ReminderRepository {
  ReminderRepository._();
  static final ReminderRepository instance = ReminderRepository._();

  static const _boxName = 'reminders';
  static const _metaBoxName = 'reminder_meta';

  late Box<Reminder> _box;
  late Box _metaBox;

  Future<void> init() async {
    _box = await Hive.openBox<Reminder>(_boxName);
    _metaBox = await Hive.openBox(_metaBoxName);
  }

  /// Android notification IDs must be 32-bit ints; keep a simple counter
  /// so every reminder gets a stable, unique one.
  int nextNotificationId() {
    final current = _metaBox.get('notifCounter', defaultValue: 1000) as int;
    final next = current + 1;
    _metaBox.put('notifCounter', next);
    return next;
  }

  /// Current notification-id counter — persisted in a backup so restored
  /// reminders don't collide with new ones created afterwards.
  int get notifCounter =>
      _metaBox.get('notifCounter', defaultValue: 1000) as int;

  Future<void> setNotifCounter(int value) =>
      _metaBox.put('notifCounter', value);

  /// Every reminder, unordered — used by backup/restore and search.
  Iterable<Reminder> get all => _box.values;

  /// Wipe all reminders (used before a backup restore replaces them).
  Future<void> clearAll() => _box.clear();

  ValueListenable<Box<Reminder>> listenable() => _box.listenable();

  List<Reminder> getByType(ReminderType type) {
    final items = _box.values.where((r) => r.type == type).toList();
    if (type == ReminderType.weekly) {
      items.sort((a, b) {
        final wa = a.weekday ?? 0;
        final wb = b.weekday ?? 0;
        if (wa != wb) return wa.compareTo(wb);
        final ma = a.dateTime.hour * 60 + a.dateTime.minute;
        final mb = b.dateTime.hour * 60 + b.dateTime.minute;
        return ma.compareTo(mb);
      });
    } else if (type == ReminderType.daily) {
      items.sort((a, b) {
        final ma = a.dateTime.hour * 60 + a.dateTime.minute;
        final mb = b.dateTime.hour * 60 + b.dateTime.minute;
        return ma.compareTo(mb);
      });
    } else if (type == ReminderType.monthly) {
      items.sort((a, b) {
        if (a.dateTime.day != b.dateTime.day) {
          return a.dateTime.day.compareTo(b.dateTime.day);
        }
        final ma = a.dateTime.hour * 60 + a.dateTime.minute;
        final mb = b.dateTime.hour * 60 + b.dateTime.minute;
        return ma.compareTo(mb);
      });
    } else if (type == ReminderType.birthday) {
      items.sort((a, b) {
        if (a.dateTime.month != b.dateTime.month) {
          return a.dateTime.month.compareTo(b.dateTime.month);
        }
        return a.dateTime.day.compareTo(b.dateTime.day);
      });
    } else {
      items.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    }
    return items;
  }

  Future<void> put(Reminder reminder) => _box.put(reminder.id, reminder);

  Future<void> delete(String id) => _box.delete(id);

  /// "Every N days" reminders store their next fire time in [Reminder.dateTime]
  /// and have no OS-level recurrence. Call this on app open to roll any that
  /// have already passed forward to their next future occurrence; returns the
  /// ones that moved so the caller can re-schedule them.
  Future<List<Reminder>> advanceOverdueRepeats(DateTime now) async {
    final moved = <Reminder>[];
    for (final r in _box.values) {
      if (r.type != ReminderType.everyNDays || !r.active) continue;
      final interval = r.intervalDays ?? 1;
      if (interval < 1) continue;
      var dt = r.dateTime;
      var changed = false;
      while (dt.isBefore(now)) {
        dt = dt.add(Duration(days: interval));
        changed = true;
      }
      if (changed) {
        r.dateTime = dt;
        await _box.put(r.id, r);
        moved.add(r);
      }
    }
    return moved;
  }
}
