import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import '../services/activity_repository.dart';
import '../services/app_features.dart';
import '../services/app_shortcut_service.dart';
import '../services/app_theme.dart';
import '../services/happy_theme.dart';
import '../services/backup_service.dart';
import '../services/missed_reminder_service.dart';
import '../services/nlp_parser.dart';
import '../services/notification_service.dart';
import '../services/reminder_categories.dart';
import '../services/reminder_repository.dart';
import '../services/settings_repository.dart';
import '../services/shared_text_service.dart';
import '../services/bike_maintenance_service.dart';
import '../services/voice_recording_service.dart';
import '../services/today_widget_service.dart';
import '../services/tracker_widget_service.dart';
import '../services/expense_widget_service.dart';
import '../services/motivation_widget_service.dart';
import '../services/motivation_repository.dart';
import '../services/weekly_summary_service.dart';
import '../widgets/add_birthday_sheet.dart';
import '../widgets/confirm_reminder_sheet.dart';
import '../widgets/gradient_decor.dart';
import '../widgets/reminder_card.dart';
import '../widgets/voice_expense_sheet.dart';
import 'motivation_screen.dart';
import '../services/earning_repository.dart';
import '../services/expense_repository.dart';
import '../services/expense_summary_service.dart';
import 'earning_screen.dart';
import 'expense_screen.dart';
import 'pending_amount_screen.dart';
import 'bike_maintenance_screen.dart';
import 'insights_screen.dart';
import 'notes_screen.dart';
import 'settings_screen.dart';
import 'weekly_activity_screen.dart';
import 'yoga_screen.dart';
import 'wellbeing_screen.dart';
import '../services/wellbeing_repository.dart';

/// The reminder sub-tabs, in fixed left-to-right order. [agenda] and [oneTime]
/// are always shown; the rest map to an [AppFeature] key and can be hidden.
enum _RTab {
  agenda,
  oneTime,
  weekly,
  daily,
  monthly,
  repeating,
  interval,
  note,
  yoga,
}

const Map<_RTab, ({String label, String? featureKey})> _rtabMeta = {
  _RTab.agenda: (label: 'Agenda', featureKey: null),
  _RTab.oneTime: (label: 'One-time', featureKey: null),
  _RTab.weekly: (label: 'Weekly', featureKey: 'tab.weekly'),
  _RTab.daily: (label: 'Daily', featureKey: 'tab.daily'),
  _RTab.monthly: (label: 'Monthly', featureKey: 'tab.monthly'),
  _RTab.repeating: (label: 'Repeating', featureKey: 'tab.repeating'),
  _RTab.interval: (label: 'Interval', featureKey: 'tab.interval'),
  _RTab.note: (label: 'Note', featureKey: 'tab.note'),
  _RTab.yoga: (label: 'Yoga', featureKey: 'tab.yoga'),
};

/// A bottom-nav section. An empty [featureKey] means it can't be hidden.
class _NavSection {
  final String featureKey;
  final String title;
  final String emoji;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const _NavSection(this.featureKey, this.title, this.emoji, this.icon,
      this.selectedIcon, this.label);
}

const List<_NavSection> _allNavSections = [
  _NavSection('', 'Reminders', '🔔', Icons.notifications_outlined,
      Icons.notifications, 'Reminders'),
  _NavSection('sec.tracker', 'Activity Tracker', '📊', Icons.insights_outlined,
      Icons.insights, 'Tracker'),
  _NavSection('sec.birthdays', 'Birthdays', '🎂', Icons.cake_outlined,
      Icons.cake, 'Birthdays'),
  _NavSection(
      'sec.expense',
      'Manage Expense',
      '💰',
      Icons.account_balance_wallet_outlined,
      Icons.account_balance_wallet,
      'Expense'),
  _NavSection('sec.earning', 'Manage Earning', '💵', Icons.savings_outlined,
      Icons.savings, 'Earning'),
  _NavSection('sec.wellbeing', '10·10·10', '🌱', Icons.spa_outlined, Icons.spa,
      '10·10·10'),
  _NavSection('sec.bike', 'Bike Maintenance', '🏍️',
      Icons.two_wheeler_outlined, Icons.two_wheeler, 'Bike'),
  _NavSection('sec.motivation', 'Motivation', '🌟', Icons.auto_awesome_outlined,
      Icons.auto_awesome, 'Motivation'),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _reminderTabs;
  late final TabController _trackerTabs;
  late final TabController _expenseTabs;
  late final TabController _earningTabs;
  late final TabController _wellbeingTabs;
  final TextEditingController _inputController = TextEditingController();
  final _uuid = const Uuid();
  final _repo = ReminderRepository.instance;

  /// Index into [_sections] (the *enabled* bottom-nav sections).
  int _section = 0;
  bool _notificationsBlocked = false;

  final _settings = SettingsRepository.instance;

  /// The bottom-nav sections currently switched on (Reminders always first).
  List<_NavSection> get _sections => _allNavSections
      .where(
          (s) => s.featureKey.isEmpty || _settings.featureEnabled(s.featureKey))
      .toList();

  /// The reminder sub-tabs currently switched on.
  List<_RTab> get _rtabs => _RTab.values.where((t) {
        final key = _rtabMeta[t]!.featureKey;
        return key == null || _settings.featureEnabled(key);
      }).toList();

  _RTab get _currentRTab {
    final tabs = _rtabs;
    return tabs[_reminderTabs.index.clamp(0, tabs.length - 1)];
  }

  void _onReminderTabChanged() {
    if (mounted) setState(() {});
  }

  /// Rebuilds so the "Add expense" FAB can hide outside the Week sub-tab
  /// (Month/Year are read-only rollups; Pending is a different kind of list).
  void _onExpenseTabChanged() {
    if (mounted) setState(() {});
  }

  /// Keep [_reminderTabs] and [_section] consistent with the enabled feature
  /// set — called at the top of [build] so a toggle in Settings takes effect
  /// immediately.
  void _syncControllers() {
    final rtabs = _rtabs;
    if (_reminderTabs.length != rtabs.length) {
      final keep = _reminderTabs.index.clamp(0, rtabs.length - 1);
      final old = _reminderTabs;
      old.removeListener(_onReminderTabChanged);
      _reminderTabs =
          TabController(length: rtabs.length, vsync: this, initialIndex: keep)
            ..addListener(_onReminderTabChanged);
      // The old TabBar / TabBarView detach from `old` during this frame's
      // update; only dispose it once that has happened.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    if (_section >= _sections.length) _section = 0;
  }

  int _sectionIndexFor(String featureKey) {
    final i = _sections.indexWhere((s) => s.featureKey == featureKey);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    _reminderTabs = TabController(length: _rtabs.length, vsync: this)
      ..addListener(_onReminderTabChanged);
    _trackerTabs = TabController(length: 3, vsync: this);
    _expenseTabs = TabController(length: 4, vsync: this)
      ..addListener(_onExpenseTabChanged);
    _earningTabs = TabController(length: 3, vsync: this);
    _wellbeingTabs = TabController(length: 3, vsync: this);
    _section = _sectionIndexFor(SettingsRepository.instance.startupSection);
    WidgetsBinding.instance.addObserver(this);
    _repo.listenable().addListener(_refreshWidget);
    ActivityRepository.instance.listenable().addListener(_refreshTrackerWidget);
    ExpenseRepository.instance.listenable().addListener(_refreshExpenseWidget);
    MotivationRepository.instance
        .listenable()
        .addListener(_refreshMotivationWidget);
    _checkNotificationPermission();
    _topUpRepeats();
    WeeklySummaryService.maybeShow();
    ExpenseSummaryService.maybeShow();
    MissedReminderService.maybeShow();
    BikeMaintenanceService.instance.refreshAll();
    _checkSharedText();
    _checkPendingShortcut();
    TodayWidgetService.refresh();
    TrackerWidgetService.refresh();
    ExpenseWidgetService.refresh();
    MotivationWidgetService.refresh();
  }

  void _refreshWidget() => TodayWidgetService.refresh();
  void _refreshTrackerWidget() => TrackerWidgetService.refresh();
  void _refreshExpenseWidget() => ExpenseWidgetService.refresh();
  void _refreshMotivationWidget() => MotivationWidgetService.refresh();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkSharedText();
      _checkPendingShortcut();
      _topUpRepeats();
    }
  }

  /// Launched via a long-press launcher-icon shortcut ("Add reminder" /
  /// "Open tracker") — jump straight to that section/tab.
  Future<void> _checkPendingShortcut() async {
    final action = await AppShortcutService.consume();
    if (action == null || !mounted) return;
    setState(() {
      if (action == 'open_tracker') {
        _section = _sectionIndexFor('sec.tracker');
      } else if (action == 'add_reminder') {
        _section = 0;
        _reminderTabs.index = 1; // One-time (0 is the Agenda overview)
      }
    });
  }

  /// Roll any past-due "every N days" reminders forward, turn off any that
  /// reached their end date, and auto-lift an expired reminder pause — all
  /// run on app open/resume since there's no reliable offline background
  /// trigger to do it exactly on time.
  Future<void> _topUpRepeats() async {
    for (final r in await _repo.purgeOldTrash(DateTime.now())) {
      if (r.voicePath != null) {
        await NotificationService.instance.unregisterVoice(r);
        await VoiceRecordingService.instance.deleteClip(r.id);
      }
    }

    final moved = await _repo.advanceOverdueRepeats(DateTime.now());
    for (final r in moved) {
      await _trySchedule(r);
    }

    final expired = await _repo.deactivateExpired(DateTime.now());
    for (final r in expired) {
      await NotificationService.instance.cancelReminder(r);
    }
    if (expired.isNotEmpty && mounted) {
      _toast(expired.length == 1
          ? '"${expired.first.title}" reached its end date and was turned off'
          : '${expired.length} reminders reached their end date and were turned off');
    }

    final resumed = await _repo.resumeExpiredPauses(DateTime.now());
    for (final r in resumed) {
      await _trySchedule(r);
    }

    final settings = SettingsRepository.instance;
    if (settings.remindersPaused) {
      final until = settings.pausedUntil;
      if (until != null && DateTime.now().isAfter(until)) {
        await settings.setRemindersPaused(false);
        await NotificationService.instance.rescheduleAll(_repo.all);
        if (mounted) _toast('Reminders resumed');
      }
    }

    if (settings.autoBackupEnabled) {
      final last = settings.lastAutoBackup;
      final today = DateTime.now();
      if (last == null ||
          last.day != today.day ||
          last.month != today.month ||
          last.year != today.year) {
        try {
          await BackupService.instance.writeAutoBackup();
          await settings.setLastAutoBackup(today);
        } catch (_) {
          // Best-effort — a failed silent backup shouldn't interrupt the app.
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _repo.listenable().removeListener(_refreshWidget);
    ActivityRepository.instance
        .listenable()
        .removeListener(_refreshTrackerWidget);
    ExpenseRepository.instance.listenable().removeListener(_refreshExpenseWidget);
    MotivationRepository.instance
        .listenable()
        .removeListener(_refreshMotivationWidget);
    _reminderTabs.dispose();
    _trackerTabs.dispose();
    _expenseTabs.dispose();
    _earningTabs.dispose();
    _wellbeingTabs.dispose();
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _checkNotificationPermission() async {
    final enabled =
        await NotificationService.instance.areNotificationsEnabled();
    if (mounted) setState(() => _notificationsBlocked = !enabled);
  }

  ReminderType get _composeType => switch (_currentRTab) {
        _RTab.weekly => ReminderType.weekly,
        _RTab.daily => ReminderType.daily,
        _RTab.monthly => ReminderType.monthly,
        _RTab.repeating => ReminderType.everyNDays,
        _RTab.interval => ReminderType.interval,
        _ => ReminderType.once, // agenda, one-time, note, yoga
      };

  /// True on the tabs that are actual reminder lists (not Note / Yoga).
  bool get _onReminderList =>
      _currentRTab != _RTab.note && _currentRTab != _RTab.yoga;

  // ---- create / edit / delete ----

  Future<void> _handleSubmit() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    final saved = await _createFromText(text, _composeType);
    if (saved) {
      _inputController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    }
  }

  /// Run the parse → confirm sheet → save flow for [text]. Returns true if a
  /// reminder was actually created. Shared by the compose bar and the
  /// Android "share text into the app" entry point.
  Future<bool> _createFromText(String text, ReminderType type) async {
    final parsed = switch (type) {
      ReminderType.once => NlpParser.parseOnce(text),
      ReminderType.weekly => NlpParser.parseWeekly(text),
      ReminderType.daily => NlpParser.parseDaily(text),
      ReminderType.monthly => NlpParser.parseMonthly(text),
      ReminderType.everyNDays => NlpParser.parseOnce(text),
      ReminderType.interval => NlpParser.parseDaily(text),
      ReminderType.birthday => NlpParser.parseOnce(text),
    };

    if (!mounted) return false;
    final confirmed = await showConfirmReminderSheet(
      context: context,
      type: type,
      parsed: parsed,
    );
    if (confirmed == null) return false;

    // "Weekdays" / "Weekend" / "Every day" presets pick more than one day —
    // create one weekly reminder per day rather than inventing a new
    // multi-day recurrence type.
    if (confirmed.weekdays != null && confirmed.weekdays!.length > 1) {
      for (final wd in confirmed.weekdays!) {
        final reminder = Reminder(
          id: _uuid.v4(),
          title: confirmed.title,
          rawText: text,
          dateTime: confirmed.dateTime,
          type: type,
          weekday: wd,
          notificationId: _repo.nextNotificationId(),
          isAlarm: confirmed.isAlarm,
          category: confirmed.category,
          note: confirmed.note,
          repeatUntil: confirmed.repeatUntil,
        );
        await _repo.put(reminder);
        await _attachNewVoice(reminder,
            isNew: confirmed.voiceIsNew, draftPath: confirmed.voicePath);
        await _trySchedule(reminder);
      }
      if (mounted) {
        _toast('${confirmed.weekdays!.length} reminders saved');
      }
      return true;
    }

    final reminder = Reminder(
      id: _uuid.v4(),
      title: confirmed.title,
      rawText: text,
      dateTime: confirmed.dateTime,
      type: type,
      weekday: confirmed.weekday,
      notificationId: type == ReminderType.interval
          ? _repo.nextNotificationIdBlock(Reminder.intervalIdBlock)
          : _repo.nextNotificationId(),
      isAlarm: confirmed.isAlarm,
      category: confirmed.category,
      intervalDays: confirmed.intervalDays,
      intervalMinutes: confirmed.intervalMinutes,
      repeatCount: confirmed.repeatCount,
      note: confirmed.note,
      repeatUntil: confirmed.repeatUntil,
    );

    await _repo.put(reminder);
    await _attachNewVoice(reminder,
        isNew: confirmed.voiceIsNew, draftPath: confirmed.voicePath);
    await _trySchedule(reminder);
    if (mounted) _toast('Reminder saved');
    return true;
  }

  /// Persist a freshly recorded voice clip alongside its reminder. The clip
  /// was recorded to a temp file in the confirm sheet; move it to the
  /// reminder's stable location so [NotificationService] can publish it as
  /// the alert sound.
  Future<void> _attachNewVoice(
    Reminder reminder, {
    required bool isNew,
    required String? draftPath,
  }) async {
    if (!isNew || draftPath == null) return;
    try {
      final saved =
          await VoiceRecordingService.instance.adopt(reminder.id, draftPath);
      reminder.voicePath = saved;
      await _repo.put(reminder);
    } catch (_) {
      // Couldn't save the clip — the reminder still works, just with the
      // normal alert sound.
    }
  }

  /// Delete a reminder's voice clip and drop its published system sound.
  Future<void> _removeVoice(Reminder reminder) async {
    await NotificationService.instance.unregisterVoice(reminder);
    await VoiceRecordingService.instance.deleteClip(reminder.id);
    reminder.voicePath = null;
  }

  /// If another app shared text into us, drop the user on the Reminders tab
  /// with the confirm sheet open on that text.
  Future<void> _checkSharedText() async {
    final text = await SharedTextService.consume();
    if (text == null || !mounted) return;
    setState(() {
      _section = 0;
      _reminderTabs.index = 1; // One-time (index 0 is the Agenda overview)
    });
    await _createFromText(text, ReminderType.once);
  }

  /// Type a phrase like "friday 5pm" / "tomorrow 9am" / "in 3 days" to move an
  /// existing reminder without opening the full editor.
  Future<void> _rescheduleReminder(Reminder reminder) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reschedule "${reminder.title}"'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.none,
          decoration: InputDecoration(
            hintText: switch (reminder.type) {
              ReminderType.weekly => 'e.g. friday 6pm',
              ReminderType.daily => 'e.g. 7:30am',
              ReminderType.monthly => 'e.g. 15th 9am',
              ReminderType.interval => 'e.g. 8am (new start time)',
              _ => 'e.g. friday 5pm, tomorrow, in 3 days',
            },
          ),
          onSubmitted: (_) => Navigator.pop(context, controller.text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Move')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final t = text.trim();

    switch (reminder.type) {
      case ReminderType.weekly:
        final p = NlpParser.parseWeekly(t);
        reminder
          ..weekday = p.weekday ?? reminder.weekday
          ..dateTime = DateTime(2000, 1, 1, p.dateTime.hour, p.dateTime.minute);
      case ReminderType.daily:
      case ReminderType.interval:
        final p = NlpParser.parseDaily(t);
        reminder.dateTime =
            DateTime(2000, 1, 1, p.dateTime.hour, p.dateTime.minute);
      case ReminderType.monthly:
        final p = NlpParser.parseMonthly(t);
        reminder.dateTime = DateTime(
            2000, 1, p.dateTime.day, p.dateTime.hour, p.dateTime.minute);
      case ReminderType.birthday:
        final p = NlpParser.parseOnce(t);
        reminder.dateTime = DateTime(2000, p.dateTime.month, p.dateTime.day,
            p.dateTime.hour, p.dateTime.minute);
      case ReminderType.once:
      case ReminderType.everyNDays:
        reminder.dateTime = NlpParser.parseOnce(t).dateTime;
    }

    await _repo.put(reminder);
    await NotificationService.instance.cancelReminder(reminder);
    if (reminder.active) await _trySchedule(reminder);
    if (mounted) _toast('Rescheduled');
  }

  Future<void> _editReminder(Reminder reminder) async {
    if (reminder.type == ReminderType.birthday) {
      final data = await showAddBirthdaySheet(
        context,
        initialVoicePath: reminder.voicePath,
        initial: BirthdayData(
          name: reminder.title,
          month: reminder.dateTime.month,
          day: reminder.dateTime.day,
          hour: reminder.dateTime.hour,
          minute: reminder.dateTime.minute,
          isAlarm: reminder.isAlarm,
        ),
      );
      if (data == null) return;
      reminder
        ..title = data.name
        ..rawText = '🎂 Happy Birthday, ${data.name}!'
        ..dateTime =
            DateTime(2000, data.month, data.day, data.hour, data.minute)
        ..isAlarm = data.isAlarm;
      if (data.voiceRemoved) await _removeVoice(reminder);
      await _repo.put(reminder);
      await _attachNewVoice(reminder,
          isNew: data.voiceIsNew, draftPath: data.voicePath);
      await NotificationService.instance.cancelReminder(reminder);
      if (reminder.active) await _trySchedule(reminder);
      if (mounted) _toast('Birthday updated');
      return;
    }

    final parsed = ParsedReminder(
      title: reminder.title,
      dateTime: reminder.dateTime,
      weekday: reminder.weekday,
    );
    final confirmed = await showConfirmReminderSheet(
      context: context,
      type: reminder.type,
      parsed: parsed,
      isEdit: true,
      initialIsAlarm: reminder.isAlarm,
      initialCategory: reminder.category,
      initialIntervalDays: reminder.intervalDays,
      initialIntervalMinutes: reminder.intervalMinutes,
      initialRepeatCount: reminder.repeatCount,
      initialNote: reminder.note,
      initialRepeatUntil: reminder.repeatUntil,
      initialVoicePath: reminder.voicePath,
    );
    if (confirmed == null) return;

    reminder
      ..title = confirmed.title
      ..dateTime = confirmed.dateTime
      ..weekday = confirmed.weekday
      ..isAlarm = confirmed.isAlarm
      ..category = confirmed.category
      ..intervalDays = confirmed.intervalDays ?? reminder.intervalDays
      ..intervalMinutes = confirmed.intervalMinutes ?? reminder.intervalMinutes
      ..repeatCount = confirmed.repeatCount ?? reminder.repeatCount
      ..note = confirmed.note
      ..repeatUntil = confirmed.repeatUntil;
    if (confirmed.voiceRemoved) await _removeVoice(reminder);
    await _repo.put(reminder);
    await _attachNewVoice(reminder,
        isNew: confirmed.voiceIsNew, draftPath: confirmed.voicePath);

    await NotificationService.instance.cancelReminder(reminder);
    if (reminder.active) await _trySchedule(reminder);
    if (mounted) _toast('Reminder updated');
  }

  Future<void> _addBirthday() async {
    final data = await showAddBirthdaySheet(context);
    if (data == null) return;

    final reminder = Reminder(
      id: _uuid.v4(),
      title: data.name,
      rawText: '🎂 Happy Birthday, ${data.name}!',
      dateTime: DateTime(2000, data.month, data.day, data.hour, data.minute),
      type: ReminderType.birthday,
      notificationId: _repo.nextNotificationId(),
      isAlarm: data.isAlarm,
    );

    await _repo.put(reminder);
    await _attachNewVoice(reminder,
        isNew: data.voiceIsNew, draftPath: data.voicePath);
    await _trySchedule(reminder);
    if (mounted) _toast('Birthday saved');
  }

  Future<void> _trySchedule(Reminder reminder) async {
    try {
      await _scheduleReminder(reminder);
    } catch (e) {
      if (mounted) _toast('Could not schedule notification: $e');
    }
  }

  Future<void> _scheduleReminder(Reminder reminder) =>
      NotificationService.instance.schedule(reminder);

  Future<void> _toggleActive(Reminder reminder, bool active) async {
    reminder.active = active;
    await _repo.put(reminder);
    if (active) {
      await _trySchedule(reminder);
    } else {
      await NotificationService.instance.cancelReminder(reminder);
    }
  }

  Future<void> _deleteReminder(Reminder reminder) async {
    await NotificationService.instance.cancelReminder(reminder);
    if (reminder.voicePath != null) {
      // Drop the published system sound + channel now; the clip file stays
      // in Trash with the reminder so Undo can bring it back.
      await NotificationService.instance.unregisterVoice(reminder);
    }
    await _repo.moveToTrash(reminder);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
              'Deleted "${reminder.title}" · kept in Trash for ${ReminderRepository.trashRetentionDays} days'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await _repo.restoreFromTrash(reminder.id);
              if (reminder.active) await _trySchedule(reminder);
            },
          ),
        ),
      );
  }

  Future<void> _duplicateReminder(Reminder reminder) async {
    final copy = Reminder(
      id: _uuid.v4(),
      title: '${reminder.title} (copy)',
      rawText: reminder.rawText,
      dateTime: reminder.dateTime,
      type: reminder.type,
      weekday: reminder.weekday,
      notificationId: reminder.type == ReminderType.interval
          ? _repo.nextNotificationIdBlock(Reminder.intervalIdBlock)
          : _repo.nextNotificationId(),
      active: reminder.active,
      isAlarm: reminder.isAlarm,
      category: reminder.category,
      intervalDays: reminder.intervalDays,
      intervalMinutes: reminder.intervalMinutes,
      repeatCount: reminder.repeatCount,
      note: reminder.note,
      repeatUntil: reminder.repeatUntil,
    );
    await _repo.put(copy);
    if (reminder.voicePath != null) {
      try {
        copy.voicePath = await VoiceRecordingService.instance
            .adopt(copy.id, reminder.voicePath!);
        await _repo.put(copy);
      } catch (_) {
        // Copy failed — the duplicate just uses the normal alert sound.
      }
    }
    if (copy.active) await _trySchedule(copy);
    if (mounted) _toast('Duplicated "${reminder.title}"');
  }

  /// Silence one reminder until a chosen date without turning it off —
  /// distinct from the app-wide pause in Settings (e.g. "skip my gym
  /// reminder for 2 weeks while traveling").
  Future<void> _pauseReminderUntil(Reminder reminder) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    reminder.pausedUntil = picked;
    await _repo.put(reminder);
    await NotificationService.instance.cancelReminder(reminder);
    if (mounted) {
      _toast('Paused until ${picked.day}/${picked.month}/${picked.year}');
    }
  }

  Future<void> _resumeReminderNow(Reminder reminder) async {
    reminder.pausedUntil = null;
    await _repo.put(reminder);
    await _trySchedule(reminder);
    if (mounted) _toast('Resumed');
  }

  /// Skip the very next firing without disabling the whole recurring series.
  Future<void> _skipNextReminder(Reminder reminder) async {
    final next = reminder.nextOccurrence(DateTime.now());
    if (next == null) return;
    final after = reminder.nextOccurrence(next);
    if (after == null) return;

    if (reminder.type == ReminderType.everyNDays) {
      reminder.dateTime = after;
      await _repo.put(reminder);
      await NotificationService.instance.cancelReminder(reminder);
      await _trySchedule(reminder);
    } else {
      await NotificationService.instance.skipNextOccurrence(reminder);
    }
    if (mounted) {
      _toast('Skipped — next one is ${after.day}/${after.month}');
    }
  }

  /// Push a one-time reminder's date forward by a day, e.g. from the list
  /// without opening the full editor.
  Future<void> _postponeReminder(Reminder reminder) async {
    reminder.dateTime = reminder.dateTime.add(const Duration(days: 1));
    await _repo.put(reminder);
    await NotificationService.instance.cancelReminder(reminder);
    if (reminder.active) await _trySchedule(reminder);
    if (mounted) _toast('Postponed to tomorrow');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _fillExample(String text) async {
    _inputController.text = text;
    _inputController.selection = TextSelection.collapsed(offset: text.length);
    setState(() {});
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    _syncControllers();
    final playful = SettingsRepository.instance.appTheme.isPlayful;
    final sections = _sections;
    final current = sections[_section];
    final rtabs = _rtabs;

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const AppBarGradient(),
        title:
            Text(playful ? '${current.title} ${current.emoji}' : current.title),
        bottom: _appBarTabs(current.featureKey, rtabs),
        actions: [
          if (current.featureKey.isEmpty && _onReminderList)
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: 'Search reminders',
              onPressed: () => showSearch(
                context: context,
                delegate: _ReminderSearchDelegate(
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                ),
              ),
            ),
          if (current.featureKey == 'sec.tracker')
            IconButton(
              icon: const Icon(Icons.query_stats_outlined),
              tooltip: 'Insights',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const InsightsScreen()),
                );
              },
            ),
          if (current.featureKey == 'sec.motivation') ...[
            IconButton(
              icon: Icon(_settings.motivationAutoAdvance
                  ? Icons.pause_circle_outline
                  : Icons.play_circle_outline),
              tooltip: _settings.motivationAutoAdvance
                  ? 'Turn off auto-advance'
                  : 'Turn on auto-advance',
              onPressed: () => _settings
                  .setMotivationAutoAdvance(!_settings.motivationAutoAdvance),
            ),
            IconButton(
              icon: const Icon(Icons.reorder),
              tooltip: 'Reorder',
              onPressed: () => showMotivationReorderSheet(context),
            ),
          ],
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
        ],
      ),
      floatingActionButton: switch (current.featureKey) {
        'sec.birthdays' => GradientFab(
            onPressed: _addBirthday,
            icon: Icons.add,
            label: 'Birthday',
          ),
        'sec.expense' when _expenseTabs.index == 0 => GradientFab(
            onPressed: () => showAddExpenseSheet(context),
            icon: Icons.add,
            label: 'Add expense',
          ),
        _ => null,
      },
      // NavigationBar needs at least two destinations. If every optional
      // section is switched off, there's only "Reminders" — so drop the bar
      // entirely and let it fill the screen.
      bottomNavigationBar: sections.length < 2 ? null : _bottomNav(sections),
      // A persistent bottomSheet (rather than body content) so the compose
      // bar can't be covered by a SnackBar — Scaffold reserves space for it
      // when positioning one, unlike arbitrary widgets inside body.
      bottomSheet:
          current.featureKey.isEmpty && _onReminderList ? _composeBar() : null,
      body: Column(
        children: [
          if (_notificationsBlocked) _permissionBanner(),
          Expanded(
            child: IndexedStack(
              index: _section,
              children: [for (final s in sections) _sectionBody(s, rtabs)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomNav(List<_NavSection> sections) {
    final bar = NavigationBar(
      selectedIndex: _section,
      onDestinationSelected: (i) => setState(() => _section = i),
      // With every optional section on there are 7 destinations — showing
      // every label at once is what was wrapping/clipping them. Only the
      // selected one gets a label now, the standard fix for a bar this size.
      labelBehavior: sections.length > 5
          ? NavigationDestinationLabelBehavior.onlyShowSelected
          : NavigationDestinationLabelBehavior.alwaysShow,
      destinations: [
        for (final s in sections)
          NavigationDestination(
            icon: Icon(s.icon),
            selectedIcon: Icon(s.selectedIcon),
            label: s.label,
          ),
      ],
    );
    if (!isHappyTheme) {
      return GradientBox(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        child: bar,
      );
    }
    // Happy Hub: a dark floating pill above the page.
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Happy.navBgOf(context),
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
                color: Color(0x40000000), blurRadius: 30, offset: Offset(0, 10)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: bar,
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget? _appBarTabs(String sectionKey, List<_RTab> rtabs) {
    if (sectionKey.isEmpty) {
      return TabBar(
        controller: _reminderTabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        tabs: [for (final t in rtabs) Tab(text: _rtabMeta[t]!.label)],
      );
    }
    if (sectionKey == 'sec.tracker') {
      return TabBar(
        controller: _trackerTabs,
        tabs: const [
          Tab(text: 'Week'),
          Tab(text: 'Month'),
          Tab(text: 'Year'),
        ],
      );
    }
    if (sectionKey == 'sec.expense') {
      return TabBar(
        controller: _expenseTabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        tabs: const [
          Tab(text: 'Week'),
          Tab(text: 'Month'),
          Tab(text: 'Year'),
          Tab(text: 'Pending'),
        ],
      );
    }
    if (sectionKey == 'sec.earning') {
      return TabBar(
        controller: _earningTabs,
        tabs: const [
          Tab(text: 'Week'),
          Tab(text: 'Month'),
          Tab(text: 'Year'),
        ],
      );
    }
    if (sectionKey == 'sec.wellbeing') {
      return TabBar(
        controller: _wellbeingTabs,
        tabs: const [
          Tab(text: 'Desires'),
          Tab(text: 'Gratitude'),
          Tab(text: 'Love to do'),
        ],
      );
    }
    return null;
  }

  Widget _sectionBody(_NavSection s, List<_RTab> rtabs) {
    switch (s.featureKey) {
      case 'sec.tracker':
        return _trackerSection();
      case 'sec.birthdays':
        return _ReminderList(
          type: ReminderType.birthday,
          repo: _repo,
          onToggle: _toggleActive,
          onDelete: _deleteReminder,
          onEdit: _editReminder,
          onReschedule: _rescheduleReminder,
          onDuplicate: _duplicateReminder,
          onPauseUntil: _pauseReminderUntil,
          onResumeNow: _resumeReminderNow,
          onSkipNext: _skipNextReminder,
          onPostpone: _postponeReminder,
        );
      case 'sec.expense':
        return _expenseSection();
      case 'sec.earning':
        return _earningSection();
      case 'sec.wellbeing':
        return _wellbeingSection();
      case 'sec.bike':
        return const BikeMaintenanceView();
      case 'sec.motivation':
        return const MotivationView();
      default:
        return _remindersSection(rtabs);
    }
  }

  Widget _wellbeingSection() {
    return TabBarView(
      controller: _wellbeingTabs,
      children: const [
        WellbeingListView(list: WellbeingList.desires),
        WellbeingListView(list: WellbeingList.gratitude),
        WellbeingListView(list: WellbeingList.loveToDo),
      ],
    );
  }

  Widget _expenseSection() {
    return TabBarView(
      controller: _expenseTabs,
      children: const [
        ExpenseView(period: ExpensePeriod.weekly),
        ExpenseView(period: ExpensePeriod.monthly),
        ExpenseView(period: ExpensePeriod.yearly),
        PendingAmountView(),
      ],
    );
  }

  Widget _earningSection() {
    return TabBarView(
      controller: _earningTabs,
      children: const [
        EarningView(period: EarningPeriod.weekly),
        EarningView(period: EarningPeriod.monthly),
        EarningView(period: EarningPeriod.yearly),
      ],
    );
  }

  Widget _permissionBanner() {
    return MaterialBanner(
      content: const Text(
          'Notifications are turned off — reminders won\'t alert you.'),
      leading: const Icon(Icons.notifications_off_outlined),
      actions: [
        TextButton(
          onPressed: () async {
            await NotificationService.instance.requestPermission();
            _checkNotificationPermission();
          },
          child: const Text('Turn on'),
        ),
      ],
    );
  }

  Widget _remindersSection(List<_RTab> rtabs) {
    return TabBarView(
      controller: _reminderTabs,
      children: [for (final t in rtabs) _rtabBody(t)],
    );
  }

  Widget _rtabBody(_RTab tab) {
    switch (tab) {
      case _RTab.agenda:
        return _AgendaList(
          repo: _repo,
          onToggle: _toggleActive,
          onDelete: _deleteReminder,
          onEdit: _editReminder,
          onReschedule: _rescheduleReminder,
          onDuplicate: _duplicateReminder,
          onPauseUntil: _pauseReminderUntil,
          onResumeNow: _resumeReminderNow,
          onSkipNext: _skipNextReminder,
          onPostpone: _postponeReminder,
        );
      case _RTab.note:
        return const NotesView();
      case _RTab.yoga:
        return const YogaView();
      case _RTab.oneTime:
        return _reminderListFor(ReminderType.once);
      case _RTab.weekly:
        return _reminderListFor(ReminderType.weekly);
      case _RTab.daily:
        return _reminderListFor(ReminderType.daily);
      case _RTab.monthly:
        return _reminderListFor(ReminderType.monthly);
      case _RTab.repeating:
        return _reminderListFor(ReminderType.everyNDays);
      case _RTab.interval:
        return _reminderListFor(ReminderType.interval);
    }
  }

  Widget _reminderListFor(ReminderType type) => _ReminderList(
        type: type,
        repo: _repo,
        onToggle: _toggleActive,
        onDelete: _deleteReminder,
        onEdit: _editReminder,
        onReschedule: _rescheduleReminder,
        onDuplicate: _duplicateReminder,
        onPauseUntil: _pauseReminderUntil,
        onResumeNow: _resumeReminderNow,
        onSkipNext: _skipNextReminder,
        onPostpone: _postponeReminder,
      );

  Future<void> _toggleFavorite(String phrase) async {
    final settings = SettingsRepository.instance;
    final typeName = _composeType.name;
    if (settings.favoritePhrases(typeName).contains(phrase)) {
      await settings.removeFavoritePhrase(typeName, phrase);
      if (mounted) _toast('Removed from favorites');
    } else {
      await settings.addFavoritePhrase(typeName, phrase);
      if (mounted) _toast('Saved as favorite');
    }
  }

  Widget _composeBar() {
    return ValueListenableBuilder(
      valueListenable: SettingsRepository.instance.listenable(),
      builder: (context, _, __) => _ComposeBar(
        controller: _inputController,
        favorites:
            SettingsRepository.instance.favoritePhrases(_composeType.name),
        onToggleFavorite: _toggleFavorite,
        hintText: switch (_composeType) {
          ReminderType.once => 'e.g. tomorrow 4pm eat dosa',
          ReminderType.weekly => 'e.g. every monday 9am gym',
          ReminderType.daily => 'e.g. every day 9am take medicine',
          ReminderType.monthly => 'e.g. 1st 10am pay rent',
          ReminderType.everyNDays => 'e.g. water plants 8am',
          ReminderType.interval => 'e.g. drink water 8am',
          ReminderType.birthday => '',
        },
        examples: switch (_composeType) {
          ReminderType.once => const [
              'tomorrow 9am call bank',
              'today 6pm gym',
              '25 dec buy gifts',
            ],
          ReminderType.weekly => const [
              'every monday 7am gym',
              'every friday 6pm call home',
            ],
          ReminderType.daily => const [
              'every day 9am take medicine',
              'every day 11pm sleep',
            ],
          ReminderType.monthly => const [
              '1st 10am pay rent',
              '15th 9am pay bills',
            ],
          ReminderType.everyNDays => const [
              'water plants 8am',
              'change bedsheet 9am',
            ],
          ReminderType.interval => const [
              'drink water 8am',
              'stand up and stretch 9am',
              'eye drops 10am',
            ],
          ReminderType.birthday => const [],
        },
        onExample: _fillExample,
        onSubmit: _handleSubmit,
      ),
    );
  }

  Widget _trackerSection() {
    return TabBarView(
      controller: _trackerTabs,
      children: const [
        ActivityView(period: ActivityPeriod.weekly),
        ActivityView(period: ActivityPeriod.monthly),
        ActivityView(period: ActivityPeriod.yearly),
      ],
    );
  }
}

/// A reminder list for one [type]. One-time reminders are grouped by when
/// they fire (Overdue / Today / Tomorrow / …); recurring ones stay flat.
/// A category filter row appears when more than one category is in use.
class _ReminderList extends StatefulWidget {
  final ReminderType type;
  final ReminderRepository repo;
  final Future<void> Function(Reminder, bool) onToggle;
  final Future<void> Function(Reminder) onDelete;
  final Future<void> Function(Reminder) onEdit;
  final Future<void> Function(Reminder) onReschedule;
  final Future<void> Function(Reminder) onDuplicate;
  final Future<void> Function(Reminder) onPauseUntil;
  final Future<void> Function(Reminder) onResumeNow;
  final Future<void> Function(Reminder) onSkipNext;
  final Future<void> Function(Reminder) onPostpone;

  const _ReminderList({
    required this.type,
    required this.repo,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
    required this.onReschedule,
    required this.onDuplicate,
    required this.onPauseUntil,
    required this.onResumeNow,
    required this.onSkipNext,
    required this.onPostpone,
  });

  @override
  State<_ReminderList> createState() => _ReminderListState();
}

class _ReminderListState extends State<_ReminderList> {
  // null = show all; '' = show only uncategorized; otherwise a category name.
  String? _filter;
  final Set<String> _selectedIds = {};
  Map<String, Reminder> _byId = {};

  bool get _selecting => _selectedIds.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: widget.repo.listenable(),
      builder: (context, box, _) {
        final all = widget.repo.getByType(widget.type);
        if (all.isEmpty) return _EmptyState(type: widget.type);
        _byId = {for (final r in all) r.id: r};
        _selectedIds.removeWhere((id) => !_byId.containsKey(id));

        final usedCategories = {
          for (final r in all) r.category ?? '',
        };
        final showFilter = usedCategories.length > 1;
        if (_filter != null && !usedCategories.contains(_filter)) {
          _filter = null; // a filtered category disappeared
        }

        final items = _filter == null
            ? all
            : all.where((r) => (r.category ?? '') == _filter).toList();

        final children = <Widget>[];
        if (widget.type == ReminderType.once) {
          for (final group in _groupOnce(items)) {
            children.add(_SectionHeader(group.label));
            for (final r in group.items) {
              children.add(_card(r));
            }
          }
        } else {
          for (final r in items) {
            children.add(_card(r));
          }
        }

        return Column(
          children: [
            if (_selecting) _selectionBar(),
            if (showFilter && !_selecting) _filterRow(usedCategories),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 96),
                children: children,
              ),
            ),
          ],
        );
      },
    );
  }

  void _toggleSelect(String id) {
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  Widget _selectionBar() {
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Cancel selection',
              onPressed: () => setState(_selectedIds.clear),
            ),
            Expanded(child: Text('${_selectedIds.length} selected')),
            IconButton(
              icon: const Icon(Icons.label_outline),
              tooltip: 'Set category',
              onPressed: _bulkSetCategory,
            ),
            IconButton(
              icon: const Icon(Icons.notifications_off_outlined),
              tooltip: 'Turn off',
              onPressed: () => _bulkSetActive(false),
            ),
            IconButton(
              icon: const Icon(Icons.notifications_active_outlined),
              tooltip: 'Turn on',
              onPressed: () => _bulkSetActive(true),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete',
              onPressed: _bulkDelete,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _bulkSetActive(bool active) async {
    final ids = _selectedIds.toList();
    for (final id in ids) {
      final r = _byId[id];
      if (r != null) await widget.onToggle(r, active);
    }
    if (mounted) setState(_selectedIds.clear);
  }

  Future<void> _bulkSetCategory() async {
    final selected = await showModalBottomSheet<String?>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Set category for selected reminders'),
            ),
            ListTile(
              title: const Text('None'),
              onTap: () => Navigator.pop(context, ''),
            ),
            for (final c in kReminderCategories)
              ListTile(
                title: Text(c),
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    final category = selected.isEmpty ? null : selected;
    final ids = _selectedIds.toList();
    for (final id in ids) {
      final r = _byId[id];
      if (r == null) continue;
      r.category = category;
      await widget.repo.put(r);
    }
    if (mounted) setState(_selectedIds.clear);
  }

  Future<void> _bulkDelete() async {
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete reminders?'),
        content: Text('This deletes $count reminder${count == 1 ? '' : 's'}.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ids = _selectedIds.toList();
    for (final id in ids) {
      final r = _byId[id];
      if (r != null) await widget.onDelete(r);
    }
    if (mounted) setState(_selectedIds.clear);
  }

  Widget _filterRow(Set<String> used) {
    final ordered = [
      for (final c in kReminderCategories)
        if (used.contains(c)) c,
      if (used.contains('')) '',
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: const Text('All'),
              selected: _filter == null,
              onSelected: (_) => setState(() => _filter = null),
            ),
          ),
          for (final c in ordered)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(c.isEmpty ? 'None' : c),
                selected: _filter == c,
                onSelected: (_) => setState(() => _filter = c),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(Reminder r) {
    final selected = _selectedIds.contains(r.id);
    final skippable = {
      ReminderType.daily,
      ReminderType.weekly,
      ReminderType.monthly,
      ReminderType.everyNDays,
    }.contains(r.type);
    final pausable =
        r.type != ReminderType.once && r.type != ReminderType.birthday;
    final paused = r.isPaused(DateTime.now());
    final card = ReminderCard(
      reminder: r,
      onActiveChanged: (v) => widget.onToggle(r, v),
      onDelete: () => widget.onDelete(r),
      onEdit: _selecting ? () => _toggleSelect(r.id) : () => widget.onEdit(r),
      onReschedule: _selecting ? null : () => widget.onReschedule(r),
      onDuplicate: _selecting ? null : () => widget.onDuplicate(r),
      onPostpone: _selecting || r.type != ReminderType.once
          ? null
          : () => widget.onPostpone(r),
      onSkipNext: _selecting || !skippable ? null : () => widget.onSkipNext(r),
      onPauseUntil: _selecting || !pausable || paused
          ? null
          : () => widget.onPauseUntil(r),
      onResumeNow: _selecting || !pausable || !paused
          ? null
          : () => widget.onResumeNow(r),
    );
    return GestureDetector(
      onLongPress: () => _toggleSelect(r.id),
      child: selected
          ? ColoredBox(
              color: Theme.of(context)
                  .colorScheme
                  .primaryContainer
                  .withValues(alpha: 0.5),
              child: card,
            )
          : card,
    );
  }

  List<_ReminderGroup> _groupOnce(List<Reminder> items) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final weekEnd = today.add(const Duration(days: 7));

    final overdue = <Reminder>[];
    final todayItems = <Reminder>[];
    final tomorrowItems = <Reminder>[];
    final thisWeek = <Reminder>[];
    final later = <Reminder>[];

    for (final r in items) {
      final d = r.dateTime;
      final day = DateTime(d.year, d.month, d.day);
      if (d.isBefore(now)) {
        overdue.add(r);
      } else if (day == today) {
        todayItems.add(r);
      } else if (day == tomorrow) {
        tomorrowItems.add(r);
      } else if (day.isBefore(weekEnd)) {
        thisWeek.add(r);
      } else {
        later.add(r);
      }
    }

    return [
      if (overdue.isNotEmpty) _ReminderGroup('Overdue', overdue),
      if (todayItems.isNotEmpty) _ReminderGroup('Today', todayItems),
      if (tomorrowItems.isNotEmpty) _ReminderGroup('Tomorrow', tomorrowItems),
      if (thisWeek.isNotEmpty) _ReminderGroup('This week', thisWeek),
      if (later.isNotEmpty) _ReminderGroup('Later', later),
    ];
  }
}

class _ReminderGroup {
  final String label;
  final List<Reminder> items;
  _ReminderGroup(this.label, this.items);
}

/// One chronological list of every active reminder's next occurrence, across
/// all types — "what's next" without checking each type's own tab.
class _AgendaList extends StatelessWidget {
  final ReminderRepository repo;
  final Future<void> Function(Reminder, bool) onToggle;
  final Future<void> Function(Reminder) onDelete;
  final Future<void> Function(Reminder) onEdit;
  final Future<void> Function(Reminder) onReschedule;
  final Future<void> Function(Reminder) onDuplicate;
  final Future<void> Function(Reminder) onPauseUntil;
  final Future<void> Function(Reminder) onResumeNow;
  final Future<void> Function(Reminder) onSkipNext;
  final Future<void> Function(Reminder) onPostpone;

  const _AgendaList({
    required this.repo,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
    required this.onReschedule,
    required this.onDuplicate,
    required this.onPauseUntil,
    required this.onResumeNow,
    required this.onSkipNext,
    required this.onPostpone,
  });

  static const _skippable = {
    ReminderType.daily,
    ReminderType.weekly,
    ReminderType.monthly,
    ReminderType.everyNDays,
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: repo.listenable(),
      builder: (context, box, _) {
        final now = DateTime.now();
        final upcoming = <(DateTime, Reminder)>[];
        for (final r in repo.all) {
          if (!r.active) continue;
          final at = r.nextOccurrence(now);
          if (at != null) upcoming.add((at, r));
        }
        upcoming.sort((a, b) => a.$1.compareTo(b.$1));
        if (upcoming.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _EmptyIcon(Icons.event_note_outlined,
                      Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 16),
                  Text('Nothing upcoming',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'Active reminders across every type show up here, soonest first.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ],
              ),
            ),
          );
        }

        final today = DateTime(now.year, now.month, now.day);
        final tomorrow = today.add(const Duration(days: 1));
        final weekEnd = today.add(const Duration(days: 7));
        final todayItems = <Reminder>[];
        final tomorrowItems = <Reminder>[];
        final thisWeek = <Reminder>[];
        final later = <Reminder>[];
        for (final (at, r) in upcoming) {
          final day = DateTime(at.year, at.month, at.day);
          if (day == today) {
            todayItems.add(r);
          } else if (day == tomorrow) {
            tomorrowItems.add(r);
          } else if (day.isBefore(weekEnd)) {
            thisWeek.add(r);
          } else {
            later.add(r);
          }
        }
        final groups = [
          if (todayItems.isNotEmpty) _ReminderGroup('Today', todayItems),
          if (tomorrowItems.isNotEmpty)
            _ReminderGroup('Tomorrow', tomorrowItems),
          if (thisWeek.isNotEmpty) _ReminderGroup('This week', thisWeek),
          if (later.isNotEmpty) _ReminderGroup('Later', later),
        ];

        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            for (final g in groups) ...[
              _SectionHeader(g.label),
              for (final r in g.items) _card(context, r),
            ],
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, Reminder r) {
    final pausable =
        r.type != ReminderType.once && r.type != ReminderType.birthday;
    final paused = r.isPaused(DateTime.now());
    return ReminderCard(
      reminder: r,
      onActiveChanged: (v) => onToggle(r, v),
      onDelete: () => onDelete(r),
      onEdit: () => onEdit(r),
      onReschedule: () => onReschedule(r),
      onDuplicate: () => onDuplicate(r),
      onPostpone: r.type == ReminderType.once ? () => onPostpone(r) : null,
      onSkipNext: _skippable.contains(r.type) ? () => onSkipNext(r) : null,
      onPauseUntil: pausable && !paused ? () => onPauseUntil(r) : null,
      onResumeNow: pausable && paused ? () => onResumeNow(r) : null,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    final playful = SettingsRepository.instance.appTheme.isPlayful;
    final emoji = playful ? kPlayfulHeaderEmoji[text] : null;
    return GradientListener(
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 20, 8),
        child: Row(
          children: [
            Container(
              width: 5,
              height: 18,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                gradient: currentAppGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            ShaderMask(
              shaderCallback: (rect) => currentAppGradient().createShader(rect),
              child: Text(
                emoji == null
                    ? text.toUpperCase()
                    : '$emoji  ${text.toUpperCase()}',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final ReminderType type;
  const _EmptyState({required this.type});

  @override
  Widget build(BuildContext context) {
    final (icon, title, subtitle) = switch (type) {
      ReminderType.once => (
          Icons.event_available_outlined,
          'No one-time reminders',
          'Type something like "tomorrow 4pm eat dosa" below.'
        ),
      ReminderType.weekly => (
          Icons.repeat,
          'No weekly reminders',
          'Type something like "every monday 9am gym" below.'
        ),
      ReminderType.daily => (
          Icons.today_outlined,
          'No daily reminders',
          'Type something like "every day 9am take medicine" below.'
        ),
      ReminderType.monthly => (
          Icons.calendar_month_outlined,
          'No monthly reminders',
          'Type something like "1st 10am pay rent" below.'
        ),
      ReminderType.everyNDays => (
          Icons.autorenew,
          'No repeating reminders',
          'Type a reminder, then pick "every 2 days", "every week", etc.'
        ),
      ReminderType.interval => (
          Icons.local_drink_outlined,
          'No interval reminders',
          'Type something like "drink water 8am", then pick how many '
              'times a day and how far apart.'
        ),
      ReminderType.birthday => (
          Icons.cake_outlined,
          'No birthdays yet',
          'Tap the + button to add one.'
        ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _EmptyIcon(icon, reminderTypeColor(type)),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
          ],
        ),
      ),
    );
  }
}

/// A big, friendly circular icon for empty states — a soft colour wash
/// behind the glyph so a blank screen still has some life to it.
class _EmptyIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _EmptyIcon(this.icon, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 46, color: color),
    );
  }
}

/// Searches every reminder's title, typed text, note and category.
class _ReminderSearchDelegate extends SearchDelegate<void> {
  final ReminderRepository repo;
  final Future<void> Function(Reminder, bool) onToggle;
  final Future<void> Function(Reminder) onDelete;
  final Future<void> Function(Reminder) onEdit;

  _ReminderSearchDelegate({
    required this.repo,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
  });

  @override
  List<Widget> buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.clear),
            onPressed: () => query = '',
          ),
      ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => close(context, null),
      );

  // Filter state persists across query keystrokes within one search session.
  ReminderType? _typeFilter;
  String? _categoryFilter;
  _StatusFilter _statusFilter = _StatusFilter.any;

  @override
  Widget buildResults(BuildContext context) => _results(context);

  @override
  Widget buildSuggestions(BuildContext context) => _results(context);

  Widget _results(BuildContext context) {
    return _SearchResults(
      repo: repo,
      query: query,
      typeFilter: _typeFilter,
      categoryFilter: _categoryFilter,
      statusFilter: _statusFilter,
      onFiltersChanged: (type, category, status) {
        _typeFilter = type;
        _categoryFilter = category;
        _statusFilter = status;
        // Re-run the delegate's builders with the new filter state.
        showSuggestions(context);
      },
      onToggle: onToggle,
      onDelete: (r) {
        close(context, null);
        onDelete(r);
      },
      onEdit: (r) {
        close(context, null);
        onEdit(r);
      },
    );
  }
}

enum _StatusFilter { any, active, off, overdue }

class _SearchResults extends StatelessWidget {
  final ReminderRepository repo;
  final String query;
  final ReminderType? typeFilter;
  final String? categoryFilter;
  final _StatusFilter statusFilter;
  final void Function(ReminderType?, String?, _StatusFilter) onFiltersChanged;
  final Future<void> Function(Reminder, bool) onToggle;
  final void Function(Reminder) onDelete;
  final void Function(Reminder) onEdit;

  const _SearchResults({
    required this.repo,
    required this.query,
    required this.typeFilter,
    required this.categoryFilter,
    required this.statusFilter,
    required this.onFiltersChanged,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
  });

  static const _typeLabels = {
    ReminderType.once: 'One-time',
    ReminderType.weekly: 'Weekly',
    ReminderType.daily: 'Daily',
    ReminderType.monthly: 'Monthly',
    ReminderType.everyNDays: 'Repeating',
    ReminderType.interval: 'Interval',
    ReminderType.birthday: 'Birthday',
  };

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final now = DateTime.now();
    final usedCategories = {
      for (final r in repo.all)
        if (r.category != null && r.category!.isNotEmpty) r.category!,
    }.toList()
      ..sort();

    var matches = repo.all.where((r) {
      if (q.isNotEmpty &&
          !r.title.toLowerCase().contains(q) &&
          !r.rawText.toLowerCase().contains(q) &&
          !(r.note ?? '').toLowerCase().contains(q) &&
          !(r.category ?? '').toLowerCase().contains(q)) {
        return false;
      }
      if (typeFilter != null && r.type != typeFilter) return false;
      if (categoryFilter != null && (r.category ?? '') != categoryFilter) {
        return false;
      }
      switch (statusFilter) {
        case _StatusFilter.active:
          if (!r.active) return false;
        case _StatusFilter.off:
          if (r.active) return false;
        case _StatusFilter.overdue:
          if (!r.active || r.nextOccurrence(now) != null) return false;
        case _StatusFilter.any:
          break;
      }
      return true;
    }).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    final hasFilter = typeFilter != null ||
        categoryFilter != null ||
        statusFilter != _StatusFilter.any;

    return Column(
      children: [
        _filterBar(context, usedCategories),
        Expanded(
          child: (q.isEmpty && !hasFilter)
              ? const Center(child: Text('Type to search, or pick a filter'))
              : matches.isEmpty
                  ? const Center(child: Text('No matching reminders'))
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      children: [
                        for (final r in matches)
                          ReminderCard(
                            reminder: r,
                            onActiveChanged: (v) => onToggle(r, v),
                            onDelete: () => onDelete(r),
                            onEdit: () => onEdit(r),
                          ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _filterBar(BuildContext context, List<String> categories) {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          for (final st in _StatusFilter.values)
            if (st != _StatusFilter.any)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: Text(switch (st) {
                    _StatusFilter.active => 'Active',
                    _StatusFilter.off => 'Off',
                    _StatusFilter.overdue => 'Overdue',
                    _StatusFilter.any => '',
                  }),
                  selected: statusFilter == st,
                  onSelected: (sel) => onFiltersChanged(
                      typeFilter, categoryFilter, sel ? st : _StatusFilter.any),
                ),
              ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: VerticalDivider(width: 1),
          ),
          for (final t in _typeLabels.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(t.value),
                selected: typeFilter == t.key,
                onSelected: (sel) => onFiltersChanged(
                    sel ? t.key : null, categoryFilter, statusFilter),
              ),
            ),
          for (final c in categories)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                avatar: CircleAvatar(
                  radius: 6,
                  backgroundColor:
                      categoryColor(c, Theme.of(context).colorScheme),
                ),
                label: Text(c),
                selected: categoryFilter == c,
                onSelected: (sel) =>
                    onFiltersChanged(typeFilter, sel ? c : null, statusFilter),
              ),
            ),
        ],
      ),
    );
  }
}

class _ComposeBar extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final List<String> examples;
  final List<String> favorites;
  final ValueChanged<String> onExample;
  final VoidCallback onSubmit;
  final ValueChanged<String> onToggleFavorite;

  const _ComposeBar({
    required this.controller,
    required this.hintText,
    required this.examples,
    required this.favorites,
    required this.onExample,
    required this.onSubmit,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final chips = [
      ...favorites,
      ...examples.where((e) => !favorites.contains(e)),
    ];
    return Material(
      elevation: 3,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chips.isNotEmpty)
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: chips.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final isFavorite = favorites.contains(chips[i]);
                      return GestureDetector(
                        onLongPress: () => onToggleFavorite(chips[i]),
                        child: ActionChip(
                          avatar: isFavorite
                              ? const Icon(Icons.star, size: 16)
                              : null,
                          label: Text(chips[i]),
                          onPressed: () => onExample(chips[i]),
                          visualDensity: VisualDensity.compact,
                        ),
                      );
                    },
                  ),
                ),
              if (chips.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 6),
                  child: Text(
                    'Long-press a chip to save or remove it as a favorite',
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: hintText,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                      ),
                      onSubmitted: (_) => onSubmit(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: onSubmit,
                    tooltip: 'Add reminder',
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
