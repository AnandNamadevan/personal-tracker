import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import 'bike_repository.dart';
import 'notification_service.dart';
import 'reminder_repository.dart';

/// Keeps a background reminder in sync with every due maintenance item and
/// every dated document, so a notification fires when something needs doing.
///
/// Maintenance items are km-based, and the app can't read the odometer — so
/// the fire date is an *estimate* from the recorded usage (km/day). It's
/// re-derived whenever the odometer is updated or a service is logged.
class BikeMaintenanceService {
  BikeMaintenanceService._();
  static final BikeMaintenanceService instance = BikeMaintenanceService._();

  final _bike = BikeRepository.instance;
  final _reminders = ReminderRepository.instance;
  final _uuid = const Uuid();

  Reminder? _byId(String? id) {
    if (id == null) return null;
    for (final r in _reminders.all) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> _cancel(String? id) async {
    final r = _byId(id);
    if (r == null) return;
    await NotificationService.instance.cancelReminder(r);
    await _reminders.delete(r.id);
  }

  /// Cancel the linked reminder for an item/document that's being deleted.
  Future<void> dropReminder(String? id) => _cancel(id);

  Future<String?> _sync(String? existingId, String title, DateTime when) async {
    // Nothing sensible to schedule if the moment is far in the past — surface
    // it in-app instead. A slightly-past date still fires a catch-up nudge.
    final now = DateTime.now();
    var fireAt = when;
    if (fireAt.isBefore(now)) {
      fireAt = DateTime(now.year, now.month, now.day)
          .add(const Duration(days: 1, hours: 9));
      if (when.isBefore(now.subtract(const Duration(days: 45)))) {
        await _cancel(existingId);
        return null;
      }
    } else {
      // Fire at 9am on the due day rather than midnight.
      fireAt = DateTime(fireAt.year, fireAt.month, fireAt.day, 9);
      if (fireAt.isBefore(now)) fireAt = now.add(const Duration(minutes: 30));
    }

    final existing = _byId(existingId);
    if (existing != null) {
      existing
        ..title = title
        ..dateTime = fireAt
        ..active = true;
      await _reminders.put(existing);
      await NotificationService.instance.cancelReminder(existing);
      await NotificationService.instance.schedule(existing);
      return existing.id;
    }

    final reminder = Reminder(
      id: _uuid.v4(),
      title: title,
      rawText: '',
      dateTime: fireAt,
      type: ReminderType.once,
      notificationId: _reminders.nextNotificationId(),
      isAlarm: false,
      category: 'Bike',
    );
    await _reminders.put(reminder);
    await NotificationService.instance.schedule(reminder);
    return reminder.id;
  }

  /// Re-derive every linked reminder. Call after any bike mutation and on app
  /// open.
  Future<void> refreshAll() async {
    if (!_bike.hasBike) {
      for (final item in _bike.items) {
        await _cancel(item.reminderId);
      }
      for (final doc in _bike.documents) {
        await _cancel(doc.reminderId);
        await _cancel(doc.reminderId2);
      }
      return;
    }

    for (final item in _bike.items) {
      // Resolve when the reminder should fire, per the item's chosen mode.
      DateTime? target;
      String title;

      if (!item.enabled || item.reminderMode == MaintenanceReminderMode.off) {
        target = null;
        title = '';
      } else if (item.reminderMode == MaintenanceReminderMode.onDate) {
        final picked = item.reminderDate;
        target = picked?.subtract(Duration(days: item.leadDays));
        title = 'Bike: ${item.name}'
            '${picked != null ? ' — planned ${_d(picked)}' : ''}';
      } else {
        final status = _bike.statusOf(item);
        final due = status.dueDate;
        target = due?.subtract(Duration(days: item.leadDays));
        final kmPart =
            status.dueKm != null ? ' (~${status.dueKm!.round()} km)' : '';
        title = 'Bike: ${item.name} due$kmPart';
      }

      final newId =
          target == null ? null : await _sync(item.reminderId, title, target);
      if (target == null) await _cancel(item.reminderId);
      if (newId != item.reminderId) {
        item.reminderId = newId;
        await _bike.upsertItem(item);
      }
    }

    for (final doc in _bike.documents) {
      final lead = doc.expiry.subtract(Duration(days: doc.leadDays));
      final id1 = await _sync(
        doc.reminderId,
        '${doc.type} expires in ${doc.leadDays} days (${_d(doc.expiry)})',
        lead,
      );
      final id2 = await _sync(
        doc.reminderId2,
        '${doc.type} expires today — renew it',
        DateTime(doc.expiry.year, doc.expiry.month, doc.expiry.day, 9),
      );
      if (id1 != doc.reminderId || id2 != doc.reminderId2) {
        doc.reminderId = id1;
        doc.reminderId2 = id2;
        await _bike.upsertDocument(doc);
      }
    }
  }

  static String _d(DateTime d) {
    const m = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }
}
