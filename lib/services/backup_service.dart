import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/reminder.dart';
import 'activity_repository.dart';
import 'notification_service.dart';
import 'reminder_repository.dart';
import 'settings_repository.dart';

/// Full offline backup: bundles every box (reminders, activity tracker,
/// settings, notification counter) into one JSON file the user can save
/// anywhere, and restores from such a file — replacing all current data.
class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  static const _magic = 'smart_reminder';
  static const schemaVersion = 1;

  final _reminders = ReminderRepository.instance;
  final _activity = ActivityRepository.instance;
  final _settings = SettingsRepository.instance;

  /// The backup as a pretty-printed JSON string.
  String buildJson() {
    final data = {
      'app': _magic,
      'schema': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'reminders': [for (final r in _reminders.all) r.toJson()],
      'notifCounter': _reminders.notifCounter,
      'activity': _activity.exportRaw(),
      'settings': _settings.exportRaw(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  int get reminderCount => _reminders.all.length;

  /// Write the backup to a temp file and hand it to the system share sheet.
  Future<void> shareBackup() async {
    final dir = await getTemporaryDirectory();
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .split('.')
        .first;
    final file = File('${dir.path}/smart_reminder_backup_$stamp.json');
    await file.writeAsString(buildJson());
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      subject: 'Smart Reminder backup',
    );
  }

  /// Parse and apply a backup file. Throws [BackupException] on a malformed
  /// or foreign file — callers should show the message to the user.
  Future<BackupResult> restoreFromFile(File file) async {
    final String raw;
    try {
      raw = await file.readAsString();
    } catch (_) {
      throw const BackupException('Could not read that file.');
    }
    return restoreFromJson(raw);
  }

  Future<BackupResult> restoreFromJson(String raw) async {
    late final Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      throw const BackupException('That file is not a valid backup.');
    }

    if (data['app'] != _magic) {
      throw const BackupException(
          'That file is not a Smart Reminder backup.');
    }
    final schema = (data['schema'] as num?)?.toInt() ?? 0;
    if (schema > schemaVersion) {
      throw const BackupException(
          'This backup was made by a newer version of the app.');
    }

    final reminderJson =
        (data['reminders'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final reminders = <Reminder>[];
    for (final j in reminderJson) {
      try {
        reminders.add(Reminder.fromJson(j));
      } catch (_) {
        // Skip any single corrupt record rather than failing the whole import.
      }
    }

    // Wipe and repopulate every box.
    await _reminders.clearAll();
    for (final r in reminders) {
      await _reminders.put(r);
    }
    final counter = (data['notifCounter'] as num?)?.toInt();
    if (counter != null) await _reminders.setNotifCounter(counter);

    await _activity.importRaw(
        (data['activity'] as Map?)?.cast<String, dynamic>() ?? const {});
    await _settings.importRaw(
        (data['settings'] as Map?)?.cast<String, dynamic>() ?? const {});

    // Re-arm notifications for the freshly restored set.
    await NotificationService.instance.rescheduleAll(_reminders.all);

    return BackupResult(
      reminders: reminders.length,
      activityDays: (data['activity'] as Map?)
              ?.keys
              .where((k) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch('$k'))
              .length ??
          0,
      exportedAt: DateTime.tryParse(data['exportedAt'] as String? ?? ''),
    );
  }
}

class BackupResult {
  final int reminders;
  final int activityDays;
  final DateTime? exportedAt;
  const BackupResult({
    required this.reminders,
    required this.activityDays,
    this.exportedAt,
  });
}

class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}
