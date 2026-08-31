import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/reminder.dart';

/// Wraps flutter_local_notifications to schedule one-off and weekly
/// recurring local notifications entirely on-device.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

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
  );

  // A single, quieter chime — the default Android notification behavior.
  static const AndroidNotificationDetails _normalAndroidDetails =
      AndroidNotificationDetails(
    'reminders_channel',
    'Reminders',
    channelDescription: 'Personal reminders and to-dos',
    importance: Importance.high,
    priority: Priority.high,
  );

  NotificationDetails _detailsFor(Reminder reminder) => NotificationDetails(
        android:
            reminder.isAlarm ? _alarmAndroidDetails : _normalAndroidDetails,
        iOS: const DarwinNotificationDetails(),
      );

  Future<void> init() async {
    tz_data.initializeTimeZones();
    try {
      final timeZoneInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timeZoneInfo.identifier));
    } catch (_) {
      // Fall back to whatever default location the timezone package picked.
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    await _plugin.initialize(
      const InitializationSettings(android: androidInit, iOS: iosInit),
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
      matchDateTimeComponents: DateTimeComponents.dateAndTime,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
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

  Future<void> cancel(int notificationId) => _plugin.cancel(notificationId);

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
