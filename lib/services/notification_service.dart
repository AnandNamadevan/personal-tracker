import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/reminder.dart';
import 'hive_encryption.dart';
import 'reminder_repository.dart';
import 'settings_repository.dart';
import 'voice_recording_service.dart';

const _snooze1ActionId = 'snooze_1';
const _snooze2ActionId = 'snooze_2';
const _stopActionId = 'stop_reminder';

/// Runs in a separate isolate when the user taps a notification action while
/// the app is backgrounded or killed. Must be a top-level function.
@pragma('vm:entry-point')
void notificationActionBackgroundHandler(NotificationResponse response) {
  if (response.actionId == _stopActionId) {
    NotificationService.stopReminder(
        payload: response.payload, id: response.id);
    return;
  }
  final minutes = NotificationService._snoozeMinutesForAction(
      response.actionId, response.payload);
  if (minutes == null) return;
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

  /// content:// URIs for reminders whose recorded voice clip has been
  /// published as a system sound, keyed by notification id. Populated by
  /// [_prepareVoice] just before (re)scheduling so the sync [_detailsFor]
  /// can reach it.
  final Map<int, String> _voiceSoundUris = {};

  /// "Snooze <m1>" / "Snooze <m2>" / "Stop" buttons shown on every reminder
  /// notification, with the two snooze durations the user picked in Settings
  /// (default 10m/1h). showsUserInterface:false keeps the app closed — the
  /// tap is handled in a background isolate. cancelNotification:true clears
  /// the original alert. "Stop" also turns the reminder off so it never
  /// fires again (see [stopReminder]).
  static List<AndroidNotificationAction> _snoozeActionsFor(int m1, int m2) => [
        AndroidNotificationAction(
            _snooze1ActionId, 'Snooze ${_minuteLabel(m1)}',
            showsUserInterface: false, cancelNotification: true),
        AndroidNotificationAction(
            _snooze2ActionId, 'Snooze ${_minuteLabel(m2)}',
            showsUserInterface: false, cancelNotification: true),
        const AndroidNotificationAction(_stopActionId, 'Stop',
            showsUserInterface: false, cancelNotification: true),
      ];

  static String _minuteLabel(int m) =>
      m < 60 ? '${m}m' : (m % 60 == 0 ? '${m ~/ 60}h' : '${m}m');

  /// Which slot's minutes to snooze for, read back out of the payload that
  /// was attached when the notification was scheduled (so it's correct even
  /// if the user changes the Settings durations afterwards). Null if
  /// [actionId] isn't a snooze action.
  static int? _snoozeMinutesForAction(String? actionId, String? payload) {
    if (actionId != _snooze1ActionId && actionId != _snooze2ActionId) {
      return null;
    }
    var m1 = 10, m2 = 60;
    if (payload != null && payload.isNotEmpty) {
      try {
        final map = jsonDecode(payload) as Map<String, dynamic>;
        m1 = (map['s1'] as num?)?.toInt() ?? 10;
        m2 = (map['s2'] as num?)?.toInt() ?? 60;
      } catch (_) {
        // Older payload from before durations were configurable.
      }
    }
    return actionId == _snooze1ActionId ? m1 : m2;
  }

  // NotificationCompat.FLAG_INSISTENT: repeats the sound/vibration on a
  // loop until the notification is tapped or dismissed, like a real alarm
  // or incoming call, instead of playing once. Used only when the
  // reminder's "ring like an alarm" toggle is on.
  // Channel ID has a "_v2" suffix because channel sound/importance are
  // locked in on first creation and can't be changed in code afterwards —
  // bumping the ID forces Android to create a fresh channel with this
  // config instead of reusing a stale one from an earlier install.
  static AndroidNotificationDetails _alarmDetails(
    List<AndroidNotificationAction> actions,
    bool hideOnLockScreen,
  ) =>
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
        actions: actions,
        visibility: hideOnLockScreen
            ? NotificationVisibility.private
            : NotificationVisibility.public,
      );

  // Plays the reminder's recorded voice clip ([soundUri], a MediaStore
  // content:// URI) on a loop until dismissed, in place of any ringtone.
  // A per-reminder channel because the sound is fixed when the channel is
  // first created; [notificationId] keeps each one distinct.
  static AndroidNotificationDetails _voiceDetails(
    int notificationId,
    String soundUri,
    List<AndroidNotificationAction> actions,
    bool hideOnLockScreen,
  ) =>
      AndroidNotificationDetails(
        'reminders_voice_${notificationId}_v1',
        'Voice reminders',
        channelDescription:
            'Reminders that play a voice clip you recorded, until dismissed',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        fullScreenIntent: true,
        playSound: true,
        sound: UriAndroidNotificationSound(soundUri),
        additionalFlags: Int32List.fromList(<int>[4]),
        actions: actions,
        visibility: hideOnLockScreen
            ? NotificationVisibility.private
            : NotificationVisibility.public,
      );

  // A single, quieter chime — the default Android notification behavior.
  static AndroidNotificationDetails _normalDetails(
    List<AndroidNotificationAction> actions,
    bool hideOnLockScreen,
  ) =>
      AndroidNotificationDetails(
        'reminders_channel',
        'Reminders',
        channelDescription: 'Personal reminders and to-dos',
        importance: Importance.high,
        priority: Priority.high,
        actions: actions,
        visibility: hideOnLockScreen
            ? NotificationVisibility.private
            : NotificationVisibility.public,
      );

  // System sound content URIs a category can be pinned to, overriding the
  // usual alarm/notification split.
  static const Map<String, String> _categorySoundUris = {
    'alarm': 'content://settings/system/alarm_alert',
    'ringtone': 'content://settings/system/ringtone',
    'notification': 'content://settings/system/notification_sound',
  };

  NotificationDetails _detailsFor(Reminder reminder) {
    final settings = SettingsRepository.instance;
    final category = reminder.category;
    final soundKey = (category == null || category.isEmpty)
        ? 'default'
        : settings.categorySound(category);
    final actions =
        _snoozeActionsFor(settings.snoozeMinutes1, settings.snoozeMinutes2);
    final hide = settings.hideLockScreenContent;
    // A voice clip is used only while the reminder's alarm toggle is on —
    // turning it off keeps the clip but reverts to the normal sound.
    final voiceUri =
        reminder.isAlarm ? _voiceSoundUris[reminder.notificationId] : null;
    final android = voiceUri != null
        ? _voiceDetails(reminder.notificationId, voiceUri, actions, hide)
        : soundKey == 'default'
            ? (reminder.isAlarm
                ? _alarmDetails(actions, hide)
                : _normalDetails(actions, hide))
            : _customSoundDetails(reminder.isAlarm, soundKey, actions, hide);
    return NotificationDetails(
      android: android,
      iOS: const DarwinNotificationDetails(
        categoryIdentifier: _iosSnoozeCategory,
      ),
    );
  }

  /// A channel for a category pinned to a specific system sound, distinct
  /// from the default alarm/normal channels since sound is locked in at
  /// channel-creation time and can't be changed afterwards.
  AndroidNotificationDetails _customSoundDetails(
    bool isAlarm,
    String soundKey,
    List<AndroidNotificationAction> actions,
    bool hideOnLockScreen,
  ) {
    final uri = _categorySoundUris[soundKey];
    return AndroidNotificationDetails(
      'reminders_${isAlarm ? 'alarm' : 'normal'}_${soundKey}_v1',
      'Reminders ($soundKey sound)',
      channelDescription: 'Reminders using the $soundKey sound',
      importance: isAlarm ? Importance.max : Importance.high,
      priority: isAlarm ? Priority.max : Priority.high,
      category: isAlarm ? AndroidNotificationCategory.alarm : null,
      audioAttributesUsage: isAlarm
          ? AudioAttributesUsage.alarm
          : AudioAttributesUsage.notification,
      fullScreenIntent: isAlarm,
      playSound: true,
      sound: uri == null ? null : UriAndroidNotificationSound(uri),
      additionalFlags: isAlarm ? Int32List.fromList(<int>[4]) : null,
      actions: actions,
      visibility: hideOnLockScreen
          ? NotificationVisibility.private
          : NotificationVisibility.public,
    );
  }

  static const _iosSnoozeCategory = 'reminder_snooze';

  /// Compact payload carried on every reminder notification: title, body,
  /// alarm flag and configured snooze durations (so a snooze can rebuild it
  /// without touching storage, even in a background isolate) and the
  /// reminder's id (so "Stop" can look it up and turn it off).
  String _payloadFor(Reminder reminder) {
    final voiceUri =
        reminder.isAlarm ? _voiceSoundUris[reminder.notificationId] : null;
    return jsonEncode({
      't': reminder.title,
      'b': reminder.rawText,
      'a': reminder.isAlarm,
      'id': reminder.id,
      's1': SettingsRepository.instance.snoozeMinutes1,
      's2': SettingsRepository.instance.snoozeMinutes2,
      if (voiceUri != null) 'v': voiceUri,
    });
  }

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
          // iOS registers action labels once here at app start, so unlike
          // Android these can't reflect a snooze duration changed later in
          // Settings without an app restart.
          actions: [
            DarwinNotificationAction.plain(_snooze1ActionId, 'Snooze'),
            DarwinNotificationAction.plain(_snooze2ActionId, 'Snooze longer'),
            DarwinNotificationAction.plain(_stopActionId, 'Stop',
                options: {DarwinNotificationActionOption.destructive}),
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

  /// "Drink water" style: fire [Reminder.repeatCount] daily notifications, the
  /// first at [Reminder.dateTime]'s time-of-day and each next one
  /// [Reminder.intervalMinutes] later. Each pulse is its own daily-repeating
  /// notification with id `notificationId + i`.
  Future<void> scheduleInterval(Reminder reminder) async {
    await cancelInterval(reminder);
    final count =
        (reminder.repeatCount ?? 1).clamp(1, Reminder.intervalIdBlock);
    final gap = reminder.intervalMinutes ?? 60;
    final startMinutes = reminder.dateTime.hour * 60 + reminder.dateTime.minute;
    for (var i = 0; i < count; i++) {
      final total = startMinutes + i * gap;
      final hour = (total ~/ 60) % 24;
      final minute = total % 60;
      await _plugin.zonedSchedule(
        reminder.notificationId + i,
        reminder.title,
        reminder.rawText,
        _nextDailyOccurrence(hour, minute),
        _detailsFor(reminder),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: _payloadFor(reminder),
        matchDateTimeComponents: DateTimeComponents.time,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  /// Clear every notification id an interval reminder might hold.
  Future<void> cancelInterval(Reminder reminder) async {
    for (var i = 0; i < Reminder.intervalIdBlock; i++) {
      await _plugin.cancel(reminder.notificationId + i);
    }
  }

  /// Cancel [reminder]'s pending notification(s), whatever its type.
  Future<void> cancelReminder(Reminder reminder) {
    if (reminder.type == ReminderType.interval) return cancelInterval(reminder);
    return _plugin.cancel(reminder.notificationId);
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

  /// Skip the very next firing of a daily/weekly/monthly reminder without
  /// changing its recurring pattern — re-anchors the OS-level notification
  /// on the occurrence *after* the next one; it then keeps recurring at the
  /// usual time/day from there on. everyNDays/interval already advance their
  /// own anchor as they fire and don't need this. once/birthday aren't
  /// "skippable" the same way (once has no next; skip a birthday by editing
  /// the date instead).
  Future<void> skipNextOccurrence(Reminder reminder) async {
    final next = reminder.nextOccurrence(DateTime.now());
    if (next == null) return;
    final after = reminder.nextOccurrence(next);
    if (after == null) return;

    final components = switch (reminder.type) {
      ReminderType.daily => DateTimeComponents.time,
      ReminderType.weekly => DateTimeComponents.dayOfWeekAndTime,
      ReminderType.monthly => DateTimeComponents.dayOfMonthAndTime,
      _ => null,
    };
    if (components == null) return;

    await _plugin.cancel(reminder.notificationId);
    await _plugin.zonedSchedule(
      reminder.notificationId,
      reminder.title,
      reminder.rawText,
      tz.TZDateTime.from(after, tz.local),
      _detailsFor(reminder),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: _payloadFor(reminder),
      matchDateTimeComponents: components,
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

    var scheduled = tz.TZDateTime(tz.local, now.year, now.month,
        clampedDay(now.year, now.month), hour, minute);
    if (scheduled.isBefore(now)) {
      final nextMonth = now.month == 12 ? 1 : now.month + 1;
      final nextYear = now.month == 12 ? now.year + 1 : now.year;
      scheduled = tz.TZDateTime(tz.local, nextYear, nextMonth,
          clampedDay(nextYear, nextMonth), hour, minute);
    }
    return scheduled;
  }

  tz.TZDateTime _nextYearlyOccurrence(
      int month, int day, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(tz.local, now.year, month, day, hour, minute);
    if (scheduled.isBefore(now)) {
      scheduled =
          tz.TZDateTime(tz.local, now.year + 1, month, day, hour, minute);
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

  /// Publish (or refresh) [reminder]'s recorded voice clip as a system sound
  /// so [_detailsFor] can point the notification channel at it. Safe to call
  /// for reminders without a clip — it just clears any stale registration.
  Future<void> _prepareVoice(Reminder reminder) async {
    final path = reminder.voicePath;
    final key = reminder.notificationId.toString();
    if (path == null || !File(path).existsSync()) {
      _voiceSoundUris.remove(reminder.notificationId);
      return;
    }
    final uri = await VoiceRecordingService.instance.registerSound(key, path);
    if (uri != null) {
      _voiceSoundUris[reminder.notificationId] = uri;
    } else {
      _voiceSoundUris.remove(reminder.notificationId);
    }
  }

  /// Remove a reminder's published voice sound and its dedicated channel —
  /// call when the clip is deleted or the reminder is removed.
  Future<void> unregisterVoice(Reminder reminder) async {
    _voiceSoundUris.remove(reminder.notificationId);
    await VoiceRecordingService.instance
        .unregisterSound(reminder.notificationId.toString());
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.deleteNotificationChannel(
            'reminders_voice_${reminder.notificationId}_v1');
  }

  /// Schedule [reminder] according to its type. No-op if it's inactive or if
  /// the user has paused all reminders in Settings.
  Future<void> schedule(Reminder reminder) async {
    if (!reminder.active) return;
    if (SettingsRepository.instance.remindersPaused) return;
    if (reminder.isPaused(DateTime.now())) return;
    await _prepareVoice(reminder);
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
      case ReminderType.interval:
        return scheduleInterval(reminder);
    }
  }

  /// Foreground tap on a notification / its action buttons.
  void _onForegroundResponse(NotificationResponse response) {
    if (response.actionId == _stopActionId) {
      stopReminder(payload: response.payload, id: response.id);
      return;
    }
    final minutes =
        _snoozeMinutesForAction(response.actionId, response.payload);
    if (minutes != null) {
      scheduleSnooze(minutes, payload: response.payload, id: response.id);
    }
  }

  /// Turn a reminder off so it never fires again, and cancel whatever of it
  /// is still pending. Safe to call from a background isolate (app killed) —
  /// it opens the same Hive box the running app uses directly rather than
  /// going through [ReminderRepository], whose singleton wouldn't be
  /// initialized in a fresh isolate.
  static Future<void> stopReminder({String? payload, int? id}) async {
    String? reminderId;
    if (payload != null && payload.isNotEmpty) {
      try {
        final map = jsonDecode(payload) as Map<String, dynamic>;
        reminderId = map['id'] as String?;
      } catch (_) {
        // Older payload from before "Stop" existed — no reminder id to key on.
      }
    }

    final plugin = FlutterLocalNotificationsPlugin();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await plugin.initialize(const InitializationSettings(android: androidInit));

    if (reminderId == null) {
      if (id != null) await plugin.cancel(id);
      return;
    }

    if (!Hive.isBoxOpen(ReminderRepository.boxName)) {
      await Hive.initFlutter();
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(ReminderAdapter());
      }
    }
    final box = Hive.isBoxOpen(ReminderRepository.boxName)
        ? Hive.box<Reminder>(ReminderRepository.boxName)
        : await HiveEncryption.openBox<Reminder>(ReminderRepository.boxName);

    final reminder = box.get(reminderId);
    if (reminder == null) {
      if (id != null) await plugin.cancel(id);
      return;
    }

    reminder.active = false;
    await box.put(reminder.id, reminder);

    if (reminder.type == ReminderType.interval) {
      for (var i = 0; i < Reminder.intervalIdBlock; i++) {
        await plugin.cancel(reminder.notificationId + i);
      }
    } else {
      await plugin.cancel(reminder.notificationId);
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
    String? voiceUri;
    var m1 = 10, m2 = 60;
    if (payload != null && payload.isNotEmpty) {
      try {
        final map = jsonDecode(payload) as Map<String, dynamic>;
        title = map['t'] as String? ?? title;
        body = map['b'] as String? ?? body;
        alarm = map['a'] as bool? ?? true;
        voiceUri = map['v'] as String?;
        m1 = (map['s1'] as num?)?.toInt() ?? 10;
        m2 = (map['s2'] as num?)?.toInt() ?? 60;
      } catch (_) {
        // Keep the generic fallback text.
      }
    }
    final hideOnLockScreen = await _readHideLockScreenSafely();

    final plugin = FlutterLocalNotificationsPlugin();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await plugin.initialize(
      const InitializationSettings(android: androidInit),
    );

    final actions = _snoozeActionsFor(m1, m2);
    final when = tz.TZDateTime.now(tz.UTC).add(Duration(minutes: minutes));
    final androidDetails = (voiceUri != null && id != null)
        ? _voiceDetails(id, voiceUri, actions, hideOnLockScreen)
        : alarm
            ? _alarmDetails(actions, hideOnLockScreen)
            : _normalDetails(actions, hideOnLockScreen);
    await plugin.zonedSchedule(
      id ?? DateTime.now().millisecondsSinceEpoch ~/ 1000 & 0x7fffffff,
      title,
      body,
      when,
      NotificationDetails(
        android: androidDetails,
        iOS: const DarwinNotificationDetails(
            categoryIdentifier: _iosSnoozeCategory),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: payload,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  /// Safe to call from a background isolate where [SettingsRepository]'s
  /// singleton box was never opened — reads the raw Hive box directly, same
  /// approach [stopReminder] uses for the reminders box.
  static Future<bool> _readHideLockScreenSafely() async {
    try {
      if (!Hive.isBoxOpen(SettingsRepository.boxName)) {
        await Hive.initFlutter();
      }
      final box = Hive.isBoxOpen(SettingsRepository.boxName)
          ? Hive.box(SettingsRepository.boxName)
          : await HiveEncryption.openBox(SettingsRepository.boxName);
      return box.get('hideLockScreenContent', defaultValue: false) as bool;
    } catch (_) {
      return false;
    }
  }

  /// Post a notification immediately (used for the computed weekly/missed
  /// summaries). Always called from the main isolate, so it's safe to read
  /// [SettingsRepository.instance] directly.
  Future<void> showNow(int id, String title, String body) {
    final settings = SettingsRepository.instance;
    final actions =
        _snoozeActionsFor(settings.snoozeMinutes1, settings.snoozeMinutes2);
    return _plugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: _normalDetails(actions, settings.hideLockScreenContent),
        iOS: const DarwinNotificationDetails(),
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
