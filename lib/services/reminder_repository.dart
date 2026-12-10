import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/reminder.dart';
import 'hive_encryption.dart';

/// Local persistence for reminders, backed by Hive (pure Dart, no native DB).
class ReminderRepository {
  ReminderRepository._();
  static final ReminderRepository instance = ReminderRepository._();

  // Public so NotificationService's background notification-action isolate
  // (which can't reach this singleton — it's a fresh isolate) can open the
  // same underlying box directly.
  static const String boxName = 'reminders';
  static const _metaBoxName = 'reminder_meta';
  static const _trashBoxName = 'reminders_trash';
  static const trashRetentionDays = 7;

  late Box<Reminder> _box;
  late Box _metaBox;
  late Box<Reminder> _trashBox;

  Future<void> init() async {
    _box = await HiveEncryption.openBox<Reminder>(boxName);
    _metaBox = await HiveEncryption.openBox(_metaBoxName);
    _trashBox = await HiveEncryption.openBox<Reminder>(_trashBoxName);
  }

  /// Android notification IDs must be 32-bit ints; keep a simple counter
  /// so every reminder gets a stable, unique one.
  int nextNotificationId() => nextNotificationIdBlock(1);

  /// Reserve [size] consecutive notification IDs and return the first. Interval
  /// reminders need a contiguous block, one ID per daily pulse.
  int nextNotificationIdBlock(int size) {
    final current = _metaBox.get('notifCounter', defaultValue: 1000) as int;
    final first = current + 1;
    _metaBox.put('notifCounter', current + size);
    return first;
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

  // ---- trash ----

  /// Every trashed reminder, most recently deleted first.
  List<Reminder> get trash {
    final items = _trashBox.values.toList();
    items.sort(
        (a, b) => (_trashedAtMs(b.id) ?? 0).compareTo(_trashedAtMs(a.id) ?? 0));
    return items;
  }

  ValueListenable<Box<Reminder>> trashListenable() => _trashBox.listenable();

  int? _trashedAtMs(String id) => _metaBox.get('trashedAt_$id') as int?;

  DateTime? trashedAt(String id) {
    final ms = _trashedAtMs(id);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Move a reminder out of the active list and into the trash, where it
  /// stays for [trashRetentionDays] days before being purged for good.
  Future<void> moveToTrash(Reminder reminder) async {
    await _box.delete(reminder.id);
    await _trashBox.put(reminder.id, reminder);
    await _metaBox.put(
        'trashedAt_${reminder.id}', DateTime.now().millisecondsSinceEpoch);
  }

  /// Move a trashed reminder back to the active list.
  Future<void> restoreFromTrash(String id) async {
    final reminder = _trashBox.get(id);
    if (reminder == null) return;
    await _trashBox.delete(id);
    await _metaBox.delete('trashedAt_$id');
    await _box.put(id, reminder);
  }

  /// Permanently remove one trashed reminder.
  Future<void> deleteForever(String id) async {
    await _trashBox.delete(id);
    await _metaBox.delete('trashedAt_$id');
  }

  /// Permanently remove anything that's been in the trash longer than
  /// [trashRetentionDays]. Call on app open. Returns the purged reminders so
  /// the caller can clean up any side data (e.g. voice clips).
  Future<List<Reminder>> purgeOldTrash(DateTime now) async {
    final cutoff = now.subtract(const Duration(days: trashRetentionDays));
    final purged = <Reminder>[];
    for (final id in _trashBox.keys.toList()) {
      final at = trashedAt(id as String);
      if (at != null && at.isBefore(cutoff)) {
        final r = _trashBox.get(id);
        if (r != null) purged.add(r);
        await deleteForever(id);
      }
    }
    return purged;
  }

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

  /// Turn off any active reminder whose [Reminder.repeatUntil] end date has
  /// passed. Returns the ones that were turned off so the caller can also
  /// cancel their pending notifications.
  Future<List<Reminder>> deactivateExpired(DateTime now) async {
    final expired = <Reminder>[];
    for (final r in _box.values) {
      if (!r.active || !r.isExpired(now)) continue;
      r.active = false;
      await _box.put(r.id, r);
      expired.add(r);
    }
    return expired;
  }

  /// Clear [Reminder.pausedUntil] on anything whose pause has lapsed.
  /// Returns the ones that resumed so the caller can re-schedule them.
  Future<List<Reminder>> resumeExpiredPauses(DateTime now) async {
    final resumed = <Reminder>[];
    for (final r in _box.values) {
      final until = r.pausedUntil;
      if (until == null || now.isBefore(until)) continue;
      r.pausedUntil = null;
      await _box.put(r.id, r);
      resumed.add(r);
    }
    return resumed;
  }
}
