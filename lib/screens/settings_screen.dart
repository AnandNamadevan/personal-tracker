import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_features.dart';
import '../services/app_lock_service.dart';
import '../services/app_theme.dart';
import '../services/backup_service.dart';
import '../services/battery_optimization_service.dart';
import '../services/file_import_service.dart';
import '../services/money_format.dart';
import '../services/ics_export_service.dart';
import '../services/ics_import_service.dart';
import '../services/notification_service.dart';
import '../services/reminder_categories.dart';
import '../services/reminder_repository.dart';
import '../services/settings_repository.dart';
import '../services/today_widget_service.dart';
import '../services/tracker_widget_service.dart';
import '../services/expense_widget_service.dart';
import '../services/motivation_widget_service.dart';
import '../widgets/color_picker_sheet.dart';
import '../widgets/gradient_decor.dart';
import 'trash_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        flexibleSpace: const AppBarGradient(),
      ),
      body: ValueListenableBuilder(
        valueListenable: SettingsRepository.instance.listenable(),
        builder: (context, _, __) {
          return ListView(
            children: [
              _header('Appearance'),
              RadioGroup<ThemeMode>(
                groupValue: SettingsRepository.instance.themeMode,
                onChanged: (m) {
                  if (m != null) SettingsRepository.instance.setThemeMode(m);
                },
                child: Column(
                  children: [
                    for (final mode in ThemeMode.values)
                      RadioListTile<ThemeMode>(
                        value: mode,
                        title: Text(switch (mode) {
                          ThemeMode.system => 'Match device',
                          ThemeMode.light => 'Light',
                          ThemeMode.dark => 'Dark',
                        }),
                      ),
                  ],
                ),
              ),
              _themePicker(),
              _clockPicker(),
              _weekStartPicker(),
              _textSizeSlider(),
              const Divider(height: 1),
              _header('Control panel'),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  'Switch off anything you don\'t use. It disappears from the '
                  'bottom bar and the Reminders tabs — nothing is deleted, and '
                  'you can switch it back on any time.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 2),
                child: Text('Sections',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              for (final f in kSectionFeatures) _featureSwitch(f),
              _startupSectionPicker(),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 2),
                child: Text('Reminder tabs',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              for (final f in kReminderTabFeatures) _featureSwitch(f),
              const Divider(height: 1),
              _header('Security'),
              SwitchListTile(
                secondary: const Icon(Icons.lock_outline),
                title: const Text('App lock'),
                subtitle:
                    const Text('Require fingerprint / PIN to open the app'),
                value: SettingsRepository.instance.appLockEnabled,
                onChanged: _busy ? null : _toggleAppLock,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.visibility_off_outlined),
                title: const Text('Hide details on lock screen'),
                subtitle: const Text(
                    'Show a generic alert instead of the reminder text when the phone is locked'),
                value: SettingsRepository.instance.hideLockScreenContent,
                onChanged: _busy ? null : _toggleHideLockScreen,
              ),
              FutureBuilder<bool>(
                future: BatteryOptimizationService.instance.isExempt(),
                builder: (context, snapshot) {
                  final exempt = snapshot.data;
                  return ListTile(
                    leading: const Icon(Icons.battery_alert_outlined),
                    title: const Text('Battery optimization'),
                    subtitle: Text(exempt == null
                        ? 'Checking…'
                        : exempt
                            ? 'Unrestricted — reminders can fire reliably in the background'
                            : 'Restricted — the OS may delay or kill reminders. Tap to fix.'),
                    onTap: exempt == false
                        ? () async {
                            await BatteryOptimizationService.instance
                                .requestExemption();
                            if (mounted) setState(() {});
                          }
                        : null,
                  );
                },
              ),
              const Divider(height: 1),
              _header('Reminders'),
              SwitchListTile(
                secondary: const Icon(Icons.do_not_disturb_on_outlined),
                title: const Text('Pause all reminders'),
                subtitle: Text(
                  SettingsRepository.instance.remindersPaused
                      ? SettingsRepository.instance.pausedUntil != null
                          ? 'Paused — resumes automatically on '
                              '${_dateLabel(SettingsRepository.instance.pausedUntil!)}'
                          : 'Paused — no reminders will alert you'
                      : 'Temporarily silence every reminder without turning '
                          'each one off',
                ),
                value: SettingsRepository.instance.remindersPaused,
                onChanged: _busy ? null : _togglePauseAll,
              ),
              if (SettingsRepository.instance.remindersPaused)
                ListTile(
                  contentPadding: const EdgeInsets.only(left: 56, right: 16),
                  leading: const SizedBox.shrink(),
                  title: const Text('Auto-resume date'),
                  subtitle: Text(
                    SettingsRepository.instance.pausedUntil == null
                        ? 'Not set — stays paused until you turn it back on'
                        : _dateLabel(SettingsRepository.instance.pausedUntil!),
                  ),
                  trailing: TextButton(
                    onPressed: _pickResumeDate,
                    child: const Text('Set'),
                  ),
                ),
              SwitchListTile(
                secondary: const Icon(Icons.notification_important_outlined),
                title: const Text('Missed reminder digest'),
                subtitle: const Text(
                    'Once a day, notify me about overdue one-time reminders'),
                value: SettingsRepository.instance.missedDigestEnabled,
                onChanged: (v) =>
                    SettingsRepository.instance.setMissedDigestEnabled(v),
              ),
              ListTile(
                leading: const Icon(Icons.snooze_outlined),
                title: const Text('Snooze durations'),
                subtitle: Row(
                  children: [
                    _snoozeDropdown(SettingsRepository.instance.snoozeMinutes1,
                        (m) => _setSnooze(1, m)),
                    const SizedBox(width: 16),
                    _snoozeDropdown(SettingsRepository.instance.snoozeMinutes2,
                        (m) => _setSnooze(2, m)),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Recently deleted'),
                subtitle: Text(
                    '${ReminderRepository.instance.trash.length} deleted reminder(s) — kept for ${ReminderRepository.trashRetentionDays} days'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const TrashScreen()),
                ),
              ),
              const Divider(height: 1),
              _header('Notification sound by category'),
              for (final category in kReminderCategories)
                ListTile(
                  title: Text(category),
                  trailing: DropdownButton<String>(
                    value: SettingsRepository.instance.categorySound(category),
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(
                          value: 'default', child: Text('Default')),
                      DropdownMenuItem(value: 'alarm', child: Text('Alarm')),
                      DropdownMenuItem(
                          value: 'ringtone', child: Text('Ringtone')),
                      DropdownMenuItem(
                          value: 'notification', child: Text('Notification')),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) =>
                            v == null ? null : _setCategorySound(category, v),
                  ),
                ),
              const Divider(height: 1),
              _header('Tracker'),
              SwitchListTile(
                secondary: const Icon(Icons.insights_outlined),
                title: const Text('Weekly summary'),
                subtitle:
                    const Text('A "logged N/7 days" notification each week'),
                value: SettingsRepository.instance.weeklySummaryEnabled,
                onChanged: (v) =>
                    SettingsRepository.instance.setWeeklySummaryEnabled(v),
              ),
              const Divider(height: 1),
              _header('Manage Expense'),
              ListTile(
                leading: const Icon(Icons.currency_exchange_outlined),
                title: const Text('Currency symbol'),
                trailing: Text(
                  SettingsRepository.instance.currencySymbol,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                onTap: _pickCurrencySymbol,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.savings_outlined),
                title: const Text('Weekly expense summary'),
                subtitle: const Text('A "you spent X last week" notification'),
                value: SettingsRepository.instance.expenseWeeklySummary,
                onChanged: (v) =>
                    SettingsRepository.instance.setExpenseWeeklySummary(v),
              ),
              const Divider(height: 1),
              _header('Backup & restore'),
              SwitchListTile(
                secondary: const Icon(Icons.cloud_sync_outlined),
                title: const Text('Auto backup'),
                subtitle: Text(SettingsRepository.instance.lastAutoBackup ==
                        null
                    ? 'Silently save a local copy each day the app is opened'
                    : 'Last saved '
                        '${_dateLabel(SettingsRepository.instance.lastAutoBackup!)} — silent, on-device only'),
                value: SettingsRepository.instance.autoBackupEnabled,
                onChanged: (v) =>
                    SettingsRepository.instance.setAutoBackupEnabled(v),
              ),
              ListTile(
                leading: const Icon(Icons.upload_file_outlined),
                title: const Text('Export backup'),
                subtitle: Text(
                    'Save all reminders, tracker data and settings to a file'
                    ' (${BackupService.instance.reminderCount} reminders)'),
                enabled: !_busy,
                onTap: _export,
              ),
              ListTile(
                leading: const Icon(Icons.restore_page_outlined),
                title: const Text('Restore from backup'),
                subtitle: const Text(
                    'Pick a backup file (or paste it) to replace everything'),
                enabled: !_busy,
                onTap: _restore,
              ),
              ListTile(
                leading: const Icon(Icons.settings_backup_restore_outlined),
                title: const Text('Restore from last auto backup'),
                subtitle: const Text(
                    'Use the silent on-device copy if something went wrong'),
                enabled: !_busy,
                onTap: _restoreAutoBackup,
              ),
              ListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: const Text('Export as calendar (.ics)'),
                subtitle: Text('Share your active reminders to any calendar app'
                    ' (${IcsExportService.instance.exportableCount} reminders)'),
                enabled: !_busy,
                onTap: _exportIcs,
              ),
              ListTile(
                leading: const Icon(Icons.event_note_outlined),
                title: const Text('Import calendar (.ics)'),
                subtitle: const Text(
                    'Pick an .ics file (or paste it) to bulk-create reminders'),
                enabled: !_busy,
                onTap: _importIcs,
              ),
              const Divider(height: 1),
              _header('About'),
              ListTile(
                leading: const Icon(Icons.slideshow_outlined),
                title: const Text('Show the intro again'),
                onTap: () async {
                  await SettingsRepository.instance.setOnboardingDone(false);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Text(
                  'Export creates a plain-text .json file you can save to '
                  'Drive, email or your files. To restore, tap "Restore from '
                  'backup" and choose that file. Restoring replaces all '
                  'current data on this device.\n\n'
                  'Note: the silent auto backup lives inside the app and is '
                  'erased if you uninstall or clear the app. Export a file and '
                  'keep it somewhere safe to survive that.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _themePicker() {
    final settings = SettingsRepository.instance;
    final current = settings.appTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 4),
            child: Text('Colour theme',
                style: Theme.of(context).textTheme.labelMedium),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final theme in AppTheme.values)
                ChoiceChip(
                  avatar: CircleAvatar(
                    backgroundColor: theme == AppTheme.custom
                        ? settings.customThemeColor
                        : theme.seed,
                    radius: 9,
                  ),
                  label: Text('${theme.emoji} ${theme.label}'),
                  selected: current == theme,
                  onSelected: (_) {
                    if (theme == AppTheme.custom) {
                      _openCustomColorPicker();
                    } else {
                      settings.setAppTheme(theme);
                    }
                  },
                ),
            ],
          ),
          if (current == AppTheme.custom)
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 2),
              child: OutlinedButton.icon(
                onPressed: _openCustomColorPicker,
                icon: Icon(Icons.palette_outlined,
                    color: settings.customThemeColor),
                label: const Text('Change custom colour'),
              ),
            ),
          if (current.isPlayful)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                'Playful themes add emoji to titles and lists 🎈',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).hintColor,
                    ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickCurrencySymbol() async {
    final symbol = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            for (final s in kCurrencySymbols)
              ListTile(
                title: Text(s, style: const TextStyle(fontSize: 18)),
                trailing: s == SettingsRepository.instance.currencySymbol
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (symbol != null) {
      await SettingsRepository.instance.setCurrencySymbol(symbol);
      ExpenseWidgetService.refresh();
    }
  }

  void _openCustomColorPicker() {
    final settings = SettingsRepository.instance;
    showColorPickerSheet(
      context,
      initial: settings.appTheme == AppTheme.custom
          ? settings.customThemeColor
          : Theme.of(context).colorScheme.primary,
      onChanged: settings.setCustomThemeColor,
    );
  }

  Widget _clockPicker() {
    final s = SettingsRepository.instance;
    return ListTile(
      leading: const Icon(Icons.schedule_outlined),
      title: const Text('Clock format'),
      trailing: DropdownButton<String>(
        value: s.clock24h == null ? 'system' : (s.clock24h! ? '24' : '12'),
        underline: const SizedBox.shrink(),
        items: const [
          DropdownMenuItem(value: 'system', child: Text('Match device')),
          DropdownMenuItem(value: '12', child: Text('12-hour')),
          DropdownMenuItem(value: '24', child: Text('24-hour')),
        ],
        onChanged: (v) => s.setClock24h(switch (v) {
          '12' => false,
          '24' => true,
          _ => null,
        }),
      ),
    );
  }

  Widget _weekStartPicker() {
    final s = SettingsRepository.instance;
    const names = {
      DateTime.saturday: 'Saturday',
      DateTime.sunday: 'Sunday',
      DateTime.monday: 'Monday',
    };
    return ListTile(
      leading: const Icon(Icons.calendar_view_week_outlined),
      title: const Text('Week starts on'),
      subtitle: const Text('Used by the tracker and weekly summary'),
      trailing: DropdownButton<int>(
        value: names.containsKey(s.weekStart) ? s.weekStart : DateTime.monday,
        underline: const SizedBox.shrink(),
        items: [
          for (final e in names.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => v == null ? null : s.setWeekStart(v),
      ),
    );
  }

  /// Which bottom-nav section opens when the app is launched — restricted
  /// to sections currently switched on above, since a hidden one couldn't be
  /// selected anyway.
  Widget _startupSectionPicker() {
    final s = SettingsRepository.instance;
    final options = <String, String>{
      '': 'Reminders',
      for (final f in kSectionFeatures)
        if (s.featureEnabled(f.key)) f.key: f.label,
    };
    final current = options.containsKey(s.startupSection)
        ? s.startupSection
        : '';
    return ListTile(
      leading: const Icon(Icons.home_outlined),
      title: const Text('Open app to'),
      subtitle: const Text('Which screen shows first when you launch it'),
      trailing: DropdownButton<String>(
        value: current,
        underline: const SizedBox.shrink(),
        items: [
          for (final e in options.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => v == null ? null : s.setStartupSection(v),
      ),
    );
  }

  Widget _textSizeSlider() {
    final s = SettingsRepository.instance;
    final scale = s.textScale.clamp(0.85, 1.4);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.format_size_outlined),
              const SizedBox(width: 12),
              const Expanded(child: Text('Text size')),
              Text('${(scale * 100).round()}%',
                  style: Theme.of(context).textTheme.labelLarge),
            ],
          ),
          Slider(
            value: scale,
            min: 0.85,
            max: 1.4,
            divisions: 11,
            label: '${(scale * 100).round()}%',
            onChanged: (v) =>
                s.setTextScale(double.parse(v.toStringAsFixed(2))),
          ),
        ],
      ),
    );
  }

  Widget _featureSwitch(AppFeature f) => SwitchListTile(
        dense: true,
        title: Text(f.label),
        subtitle: Text(f.description),
        value: SettingsRepository.instance.featureEnabled(f.key),
        onChanged: (v) =>
            SettingsRepository.instance.setFeatureEnabled(f.key, v),
      );

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(
          text.toUpperCase(),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
        ),
      );

  void _refreshAllWidgets() {
    TodayWidgetService.refresh();
    TrackerWidgetService.refresh();
    ExpenseWidgetService.refresh();
    MotivationWidgetService.refresh();
  }

  Future<void> _toggleAppLock(bool enable) async {
    if (!enable) {
      await SettingsRepository.instance.setAppLockEnabled(false);
      _refreshAllWidgets();
      return;
    }
    setState(() => _busy = true);
    try {
      if (!await AppLockService.instance.isAvailable) {
        _snack('No fingerprint or screen lock is set up on this device.');
        return;
      }
      // Confirm the user can actually pass the prompt before turning it on.
      if (await AppLockService.instance.authenticate()) {
        await SettingsRepository.instance.setAppLockEnabled(true);
        _refreshAllWidgets();
      } else {
        _snack('Could not verify — app lock not enabled.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _dateLabel(DateTime d) {
    const months = [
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
      'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  Future<void> _togglePauseAll(bool paused) async {
    setState(() => _busy = true);
    try {
      await SettingsRepository.instance.setRemindersPaused(paused);
      if (paused) {
        await NotificationService.instance.cancelAll();
      } else {
        await NotificationService.instance
            .rescheduleAll(ReminderRepository.instance.all);
      }
      if (mounted) {
        _snack(paused
            ? 'All reminders paused'
            : 'Reminders resumed and re-scheduled');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickResumeDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    await SettingsRepository.instance.setPausedUntil(picked);
    if (mounted) {
      _snack(
          'Will auto-resume on ${_dateLabel(picked)} next time you open the app');
    }
  }

  Future<void> _toggleHideLockScreen(bool hide) async {
    setState(() => _busy = true);
    try {
      await SettingsRepository.instance.setHideLockScreenContent(hide);
      await NotificationService.instance
          .rescheduleAll(ReminderRepository.instance.all);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _snoozeDropdown(int value, ValueChanged<int> onChanged) {
    const choices = [5, 10, 15, 20, 30, 45, 60, 90, 120];
    return DropdownButton<int>(
      value: value,
      underline: const SizedBox.shrink(),
      items: [
        for (final m in choices)
          DropdownMenuItem(
            value: m,
            child: Text(m < 60
                ? '${m}m'
                : '${m ~/ 60}h${m % 60 == 0 ? '' : ' ${m % 60}m'}'),
          ),
      ],
      onChanged: _busy ? null : (v) => v == null ? null : onChanged(v),
    );
  }

  Future<void> _setSnooze(int slot, int minutes) async {
    setState(() => _busy = true);
    try {
      if (slot == 1) {
        await SettingsRepository.instance.setSnoozeMinutes1(minutes);
      } else {
        await SettingsRepository.instance.setSnoozeMinutes2(minutes);
      }
      await NotificationService.instance
          .rescheduleAll(ReminderRepository.instance.all);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreAutoBackup() async {
    final json = await BackupService.instance.readAutoBackup();
    if (json == null) {
      _snack('No auto backup found yet.');
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore from auto backup?'),
        content: const Text(
            'This replaces every reminder, all tracker data and your settings with the last silent on-device backup. This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore')),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final result = await BackupService.instance.restoreFromJson(json);
      if (mounted) {
        _snack(
            '${result.reminders} reminders and ${result.activityDays} tracker days restored.');
      }
    } on BackupException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setCategorySound(String category, String soundKey) async {
    setState(() => _busy = true);
    try {
      await SettingsRepository.instance.setCategorySound(category, soundKey);
      // Channel/sound is locked in at schedule time, so re-apply immediately.
      await NotificationService.instance
          .rescheduleAll(ReminderRepository.instance.all);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportIcs() async {
    setState(() => _busy = true);
    try {
      await IcsExportService.instance.shareIcs();
    } catch (e) {
      _snack('Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importIcs() async {
    final controller = TextEditingController();
    final ics = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import calendar (.ics)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
                'Paste the contents of an .ics file. Each event becomes a '
                'reminder — daily/weekly/monthly/yearly recurrence is '
                'detected automatically where possible.'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _pickFileInto(controller),
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Choose a file'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) controller.text = data!.text!;
                    },
                    icon: const Icon(Icons.content_paste),
                    label: const Text('Paste'),
                  ),
                ),
              ],
            ),
            TextField(
              controller: controller,
              maxLines: 6,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              decoration: const InputDecoration(
                hintText: 'BEGIN:VCALENDAR\n...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Import')),
        ],
      ),
    );
    if (ics == null || ics.trim().isEmpty) return;

    setState(() => _busy = true);
    try {
      final result = await IcsImportService.importIcs(ics);
      if (mounted) _snack('Imported ${result.imported} reminder(s).');
    } on IcsImportException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Import failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Open the system file picker and drop the chosen file's text into
  /// [controller]. No-op if the user cancels.
  Future<void> _pickFileInto(TextEditingController controller) async {
    try {
      final text = await FileImportService.instance.pickTextFile();
      if (text == null) return; // cancelled
      if (text.trim().isEmpty) {
        _snack('That file is empty.');
        return;
      }
      controller.text = text;
    } on PlatformException catch (e) {
      _snack(e.code == 'no_picker'
          ? 'No file app available to pick from.'
          : 'Could not read that file.');
    } on MissingPluginException {
      // No native handler for this channel at all (e.g. iOS, where the file
      // picker is deliberately Android-only) — not the same as a
      // PlatformException, so it needs its own catch.
      _snack('File picking isn\'t available on this device.');
    }
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      await BackupService.instance.shareBackup();
    } catch (e) {
      _snack('Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final controller = TextEditingController();
    final json = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore from backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
                'Paste the full contents of your backup .json file. This '
                'replaces every reminder, all tracker data and your settings, '
                'and cannot be undone.'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _pickFileInto(controller),
                    icon: const Icon(Icons.folder_open),
                    label: const Text('Choose a file'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) controller.text = data!.text!;
                    },
                    icon: const Icon(Icons.content_paste),
                    label: const Text('Paste'),
                  ),
                ),
              ],
            ),
            TextField(
              controller: controller,
              maxLines: 6,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              decoration: const InputDecoration(
                hintText: '{ "app": "smart_reminder", ... }',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Restore')),
        ],
      ),
    );
    if (json == null || json.trim().isEmpty) return;

    setState(() => _busy = true);
    try {
      final result = await BackupService.instance.restoreFromJson(json);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restore complete'),
          content: Text(
            '${result.reminders} reminders and ${result.activityDays} '
            'tracker days restored.'
            '${result.exportedAt != null ? '\n\nBackup date: '
                '${result.exportedAt!.toLocal().toString().split('.').first}' : ''}',
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK')),
          ],
        ),
      );
    } on BackupException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Restore failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}
