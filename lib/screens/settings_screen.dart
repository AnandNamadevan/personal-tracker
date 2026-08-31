import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_lock_service.dart';
import '../services/backup_service.dart';
import '../services/settings_repository.dart';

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
      appBar: AppBar(title: const Text('Settings')),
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
              const Divider(height: 1),
              _header('Security'),
              SwitchListTile(
                secondary: const Icon(Icons.lock_outline),
                title: const Text('App lock'),
                subtitle: const Text(
                    'Require fingerprint / PIN to open the app'),
                value: SettingsRepository.instance.appLockEnabled,
                onChanged: _busy ? null : _toggleAppLock,
              ),
              const Divider(height: 1),
              _header('Tracker'),
              SwitchListTile(
                secondary: const Icon(Icons.insights_outlined),
                title: const Text('Weekly summary'),
                subtitle: const Text(
                    'A "logged N/7 days" notification each week'),
                value: SettingsRepository.instance.weeklySummaryEnabled,
                onChanged: (v) =>
                    SettingsRepository.instance.setWeeklySummaryEnabled(v),
              ),
              const Divider(height: 1),
              _header('Backup & restore'),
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
                    'Paste the contents of a backup file to replace everything'),
                enabled: !_busy,
                onTap: _restore,
              ),
              const Divider(height: 1),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Text(
                  'Export creates a plain-text .json file you can save to '
                  'Drive, email or your files. To restore, open that file, '
                  'copy everything, and paste it here. Restoring replaces all '
                  'current data on this device.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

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

  Future<void> _toggleAppLock(bool enable) async {
    if (!enable) {
      await SettingsRepository.instance.setAppLockEnabled(false);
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
      } else {
        _snack('Could not verify — app lock not enabled.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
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
            TextButton.icon(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) controller.text = data!.text!;
              },
              icon: const Icon(Icons.content_paste),
              label: const Text('Paste from clipboard'),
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
