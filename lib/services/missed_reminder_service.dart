import '../models/reminder.dart';
import 'notification_service.dart';
import 'reminder_repository.dart';
import 'settings_repository.dart';

/// Posts a "you missed N reminders" notification once per day, computed on
/// app open, when active one-time reminders are still overdue. Opt-out via
/// settings.
class MissedReminderService {
  MissedReminderService._();

  static const _notificationId = 987656;

  /// Call on app start/resume. Cheap no-op when disabled or already shown
  /// today.
  static Future<void> maybeShow() async {
    final settings = SettingsRepository.instance;
    if (!settings.missedDigestEnabled) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final last = settings.lastMissedDigest;
    if (last != null && !last.isBefore(today)) return; // already shown today

    final overdue = ReminderRepository.instance.all
        .where((r) =>
            r.active && r.type == ReminderType.once && r.dateTime.isBefore(now))
        .toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    if (overdue.isEmpty) return;

    final titles = overdue.take(3).map((r) => r.title).join(', ');
    final body = overdue.length <= 3
        ? 'You missed: $titles'
        : 'You missed: $titles and ${overdue.length - 3} more';

    await NotificationService.instance.showNow(
      _notificationId,
      'You missed ${overdue.length} '
      '${overdue.length == 1 ? 'reminder' : 'reminders'}',
      body,
    );
    await settings.setLastMissedDigest(today);
  }
}
