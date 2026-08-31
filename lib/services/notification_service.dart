import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/reminder.dart';

const _snooze10ActionId = 'snooze_10';
const _snooze60ActionId = 'snooze_60';

/// Runs in a separate isolate when the user taps a notification action while
/// the app is backgrounded or killed. Must be a top-level function.
@pragma('vm:entry-point')
void notificationActionBackgroundHandler(NotificationResponse response) {
  final minutes = switch (response.actionId) {
    _snooze10ActionId => 10,
    _snooze60ActionId => 60,
    _ => 0,
  };
  if (minutes == 0) return;
  NotificationService.scheduleSnooze(
    minutes,
    payload: response.payload,
    id: response.id,
  );
}

/// Wraps flutter_local_notifications to schedule one-off and weekly
/// recurring local notifications entirely on-device.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  // "Snooze 10m" / "Snooze 1h" buttons shown on every reminder notification.
  // showsUserInterface:false keeps the app closed — the tap is handled in a
  // background isolate. cancelNotification:true clears the original alert.
  static const List<AndroidNotificationAction> _snoozeActions = [
    AndroidNotificationAction(_snooze10ActionId, 'Snooze 10m',
        showsUserInterface: false, cancelNotification: true),
    AndroidNotificationAction(_snooze60ActionId, 'Snooze 1h',
        showsUserInterface: false, cancelNotification: true),
  ];

  // NotificationCompat.FLAG_INSISTENT: repeats the sound/vibration on a
  // loop until the notification is tapped or dismissed, like a real alarm
  // or incoming call, instead of playing once. Used only when the
  // reminder's "ring like an alarm" toggle is on.
  // Channel ID has a "_v2" suffix because channel sound/importance are
  // locked in on first creation and can't be changed in code afterwards —
  // bumping the ID forces Android to create a fresh channel with this
  // config instead of reusing a stale one from an earlier install.
  static final AndroidNotificationDetails _alarmAndroidDetails =
      AndroidNotificationDetails(
    'reminders_alarm_channel_v2',
    'Reminders (alarm)',
    channelDescription: 'Reminders that ring like an alarm until dismissed',
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    fullScreenIntent: true,
    playSound: true,
    sound: const UriAndroidNotificationSound(
        'content://settings/system/alarm_alert'),
    additionalFlags: Int32List.fromList(<int>[4]),
    actions: _snoozeActions,
  );

  // A single, quieter chime — the default Android notification behavior.
  static const AndroidNotificationDetails _normalAndroidDetails =
      AndroidNotificationDetails(
    'reminders_channel',
    'Reminders',
    channelDescription: 'Personal reminders and to-dos',
    importance: Importance.high,
    priority: Priority.high,
    actions: _snoozeActions,
  );

  NotificationDetails _detailsFor(Reminder reminder) => NotificationDetails(
        android:
            reminder.isAlarm ? _alarmAndroidDetails : _normalAndroidDetails,
        iOS: const DarwinNotificationDetails(
          categoryIdentifier: _iosSnoozeCategory,
        ),
      );

  static const _iosSnoozeCategory = 'reminder_snooze';

  /// Compact payload carried on every reminder notification so a snooze can
  /// rebuild it without touching storage: title, body, alarm flag.
  static String _payloadFor(Reminder reminder) => jsonEncode({
        't': reminder.title,
        'b': reminder.rawText,
        'a': reminder.isAlarm,
      });

  Future<void> init() async {
    tz_data.initializeTimeZones();
    try {
      final timeZoneInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timeZoneInfo.identifier));
    } catch (_) {
      // Fall back to whatever default location the timezone package picked.
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    final iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
      notificationCategories: [
        DarwinNotificationCategory(
          _iosSnoozeCategory,
          actions: [
            DarwinNotificationAction.plain(_snooze10ActionId, 'Snooze 10m'),
            DarwinNotificationAction.plain(_snooze60ActionId, 'Snooze 1h'),
          ],
        ),
      ],
    );
    await _plugin.initialize(
      InitializationSettings(android: androidInit, iOS: iosInit),
      onDidReceiveNotificationResponse: _onForegroundResponse,
      onDidReceiveBackgroundNotificationResponse:
          notificationActionBackgroundHandler,
    );

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
    await androidImpl?.requestExactAlarmsPermission();

    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    await iosImpl?.requestPermissions(alert: true, badge: true, sound: true);
  }

  Future<void> scheduleOnce(Reminder reminder) async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime.from(reminder.dateTime, tz.local);
    if (scheduled.isBefore(now)) {
      scheduled = now.add(const Duration(seconds: 5));
    }
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      scheduled,
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  /// "Every N days" has no native recurrence — schedule the next fire as a
  /// one-off. [Reminder.dateTime] already holds that next time; it's advanced
  /// by the app on open (see ReminderRepository.advanceOverdueRepeats).
  Future<void> scheduleEveryNDays(Reminder reminder) async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime.from(reminder.dateTime, tz.local);
    final step = Duration(days: reminder.intervalDays ?? 1);
    while (scheduled.isBefore(now)) {
      scheduled = scheduled.add(step);
    }
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      scheduled,
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> scheduleWeekly(Reminder reminder) async {
    final next = _nextWeekdayOccurrence(
      reminder.weekday!,
      reminder.dateTime.hour,
      reminder.dateTime.minute,
    );
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      next,
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> scheduleDaily(Reminder reminder) async {
    final next = _nextDailyOccurrence(
      reminder.dateTime.hour,
      reminder.dateTime.minute,
    );
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      next,
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      matchDateTimeComponents: DateTimeComponents.time,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> scheduleBirthday(Reminder reminder) async {
    final next = _nextYearlyOccurrence(
      reminder.dateTime.month,
      reminder.dateTime.day,
      reminder.dateTime.hour,
      reminder.dateTime.minute,
    );
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      next,
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      matchDateTimeComponents: DateTimeComponents.dateAndTime,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  Future<void> scheduleMonthly(Reminder reminder) async {
    final next = _nextMonthlyOccurrence(
      reminder.dateTime.day,
      reminder.dateTime.hour,
      reminder.dateTime.minute,
    );
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      next,
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  tz.TZDateTime _nextMonthlyOccurrence(int day, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    // Clamp the target day to the current month's length (e.g. 31 -> 30).
    int clampedDay(int year, int month) {
      final lastDay = DateTime(year, month + 1, 0).day;
      return day > lastDay ? lastDay : day;
    }

    var scheduled = tz.TZDateTime(
        tz.local, now.year, now.month, clampedDay(now.year, now.month), hour, minute);
    if (scheduled.isBefore(now)) {
      final nextMonth = now.month == 12 ? 1 : now.month + 1;
      final nextYear = now.month == 12 ? now.year + 1 : now.year;
      scheduled = tz.TZDateTime(tz.local, nextYear, nextMonth,
          clampedDay(nextYear, nextMonth), hour, minute);
    }
    return scheduled;
  }

  tz.TZDateTime _nextYearlyOccurrence(int month, int day, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled =
        tz.TZDateTime(tz.local, now.year, month, day, hour, minute);
    if (scheduled.isBefore(now)) {
      scheduled = tz.TZDateTime(tz.local, now.year + 1, month, day, hour, minute);
    }
    return scheduled;
  }

  tz.TZDateTime _nextDailyOccurrence(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  tz.TZDateTime _nextWeekdayOccurrence(int weekday, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled =
        tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    while (scheduled.weekday != weekday || scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  /// Schedule [reminder] according to its type. No-op if it's inactive.
  Future<void> schedule(Reminder reminder) {
    if (!reminder.active) return Future.value();
    switch (reminder.type) {
      case ReminderType.once:
        return scheduleOnce(reminder);
      case ReminderType.weekly:
        return scheduleWeekly(reminder);
      case ReminderType.daily:
        return scheduleDaily(reminder);
      case ReminderType.birthday:
        return scheduleBirthday(reminder);
      case ReminderType.monthly:
        return scheduleMonthly(reminder);
      case ReminderType.everyNDays:
        return scheduleEveryNDays(reminder);
    }
  }

  /// Foreground tap on a notification / its action buttons.
  void _onForegroundResponse(NotificationResponse response) {
    final minutes = switch (response.actionId) {
      _snooze10ActionId => 10,
      _snooze60ActionId => 60,
      _ => 0,
    };
    if (minutes > 0) {
      scheduleSnooze(minutes, payload: response.payload, id: response.id);
    }
  }

  /// Re-post a reminder [minutes] from now. Safe to call from a background
  /// isolate — it stands up its own plugin instance and uses a UTC-relative
  /// fire time, so it doesn't depend on the timezone database being loaded.
  static Future<void> scheduleSnooze(
    int minutes, {
    String? payload,
    int? id,
  }) async {
    String title = 'Reminder';
    String body = 'Snoozed reminder';
    bool alarm = true;
    if (payload != null && payload.isNotEmpty) {
      try {
        final map = jsonDecode(payload) as Map<String, dynamic>;
        title = map['t'] as String? ?? title;
        body = map['b'] as String? ?? body;
        alarm = map['a'] as bool? ?? true;
      } catch (_) {
        // Keep the generic fallback text.
      }
    }

    final plugin = FlutterLocalNotificationsPlugin();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await plugin.initialize(
      const InitializationSettings(android: androidInit),
    );

    final when = tz.TZDateTime.now(tz.UTC).add(Duration(minutes: minutes));
    await plugin.zonedSchedule(
      id ?? DateTime.now().millisecondsSinceEpoch ~/ 1000 & 0x7fffffff,
      title,
      body,
      when,
      NotificationDetails(
        android: alarm ? _alarmAndroidDetails : _normalAndroidDetails,
        iOS: const DarwinNotificationDetails(
            categoryIdentifier: _iosSnoozeCategory),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: payload,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  /// Post a notification immediately (used for the computed weekly summary).
  Future<void> showNow(int id, String title, String body) {
    return _plugin.show(
      id,
      title,
      body,
      const NotificationDetails(
        android: _normalAndroidDetails,
        iOS: DarwinNotificationDetails(),
      ),
      payload: jsonEncode({'t': title, 'b': body, 'a': false}),
    );
  }

  Future<void> cancel(int notificationId) => _plugin.cancel(notificationId);

  /// Drop every pending notification (used before a backup restore).
  Future<void> cancelAll() => _plugin.cancelAll();

  /// Cancel then re-schedule every active reminder — used after a restore
  /// and (later) after the device reboots.
  Future<void> rescheduleAll(Iterable<Reminder> reminders) async {
    await _plugin.cancelAll();
    for (final reminder in reminders) {
      if (reminder.active) {
        try {
          await schedule(reminder);
        } catch (_) {
          // One bad reminder shouldn't abort the whole re-sync.
        }
      }
    }
  }

  /// Whether the OS currently lets the app post notifications. Returns true
  /// when the platform can't tell us (e.g. iOS pre-check), so we don't nag
  /// unnecessarily.
  Future<bool> areNotificationsEnabled() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      return await androidImpl.areNotificationsEnabled() ?? true;
    }
    return true;
  }

  /// Ask the OS for notification permission again (Android 13+ / iOS). Returns
  /// the granted state afterwards.
  Future<bool> requestPermission() async {
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      final granted = await androidImpl.requestNotificationsPermission();
      await androidImpl.requestExactAlarmsPermission();
      return granted ?? await areNotificationsEnabled();
    }
    final iosImpl = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (iosImpl != null) {
      return await iosImpl.requestPermissions(
              alert: true, badge: true, sound: true) ??
          false;
    }
    return true;
  }
}
