import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/reminder.dart';
import 'activity_repository.dart';
import 'activity_voice_service.dart';
import 'bike_repository.dart';
import 'earning_repository.dart';
import 'expense_repository.dart';
import 'motivation_image_service.dart';
import 'motivation_repository.dart';
import 'notes_repository.dart';
import 'notification_service.dart';
import 'reminder_repository.dart';
import 'settings_repository.dart';
import 'voice_recording_service.dart';
import 'wellbeing_repository.dart';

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
  final _expenses = ExpenseRepository.instance;
  final _earnings = EarningRepository.instance;
  final _wellbeing = WellbeingRepository.instance;
  final _notes = NotesRepository.instance;
  final _bike = BikeRepository.instance;
  final _motivation = MotivationRepository.instance;
  final _settings = SettingsRepository.instance;

  // Voice clips up to this size are embedded in the backup (base64) so a
  // restore rebuilds them; larger ones are left out to keep the file sane.
  static const _maxEmbeddedClipBytes = 2 * 1024 * 1024;

  /// The backup as a pretty-printed JSON string. Voice recordings are
  /// inlined; the device-specific file path is not.
  Future<String> buildJson() async {
    final reminderMaps = <Map<String, dynamic>>[];
    for (final r in _reminders.all) {
      final map = r.toJson();
      map['voicePath'] = null;
      final path = r.voicePath;
      if (path != null) {
        try {
          final file = File(path);
          if (await file.exists() &&
              await file.length() <= _maxEmbeddedClipBytes) {
            map['voiceAudio'] = base64Encode(await file.readAsBytes());
          }
        } catch (_) {
          // Unreadable clip — export the reminder without it.
        }
      }
      reminderMaps.add(map);
    }
    final data = {
      'app': _magic,
      'schema': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'reminders': reminderMaps,
      'notifCounter': _reminders.notifCounter,
      'activity': await _activityExportRaw(),
      'expenses': _expenses.exportRaw(),
      'earnings': _earnings.exportRaw(),
      'wellbeing': _wellbeing.exportRaw(),
      'notes': _notes.exportRaw(),
      'bike': _bike.exportRaw(),
      'motivation': await _motivationExportRaw(),
      'settings': _settings.exportRaw(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Like [ActivityRepository.exportRaw], but every Voice-column cell's
  /// recording (if any) is inlined as base64 under a separate `_voiceClips`
  /// map (keyed `"date|column"`) and its device-specific path stripped from
  /// the day row itself — the same treatment every other clip gets above.
  Future<Map<String, dynamic>> _activityExportRaw() async {
    final raw = _activity.exportRaw();
    final columnTypes = _asStringMap(raw['columnTypes']);
    final voiceColumns = columnTypes.entries
        .where((e) => e.value == 'voice')
        .map((e) => e.key)
        .toSet();
    if (voiceColumns.isEmpty) return raw;

    final out = Map<String, dynamic>.from(raw);
    final voiceClips = <String, String>{};
    for (final entry in raw.entries) {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(entry.key)) continue;
      final value = entry.value;
      if (value is! Map) continue;
      final row = Map<String, dynamic>.from(value);
      var changed = false;
      for (final col in voiceColumns) {
        final path = row[col] as String?;
        if (path == null || path.isEmpty) continue;
        try {
          final file = File(path);
          if (await file.exists() &&
              await file.length() <= _maxEmbeddedClipBytes) {
            voiceClips['${entry.key}|$col'] =
                base64Encode(await file.readAsBytes());
          }
        } catch (_) {
          // Unreadable clip — export the row without it.
        }
        row[col] = ''; // strip the device-specific path either way
        changed = true;
      }
      if (changed) out[entry.key] = row;
    }
    if (voiceClips.isNotEmpty) out['_voiceClips'] = voiceClips;
    return out;
  }

  /// Like [MotivationRepository.exportRaw], but each slide's photo (if any)
  /// is inlined as base64 and its device-specific path dropped, the same way
  /// reminders' voice clips are handled above.
  Future<Map<String, dynamic>> _motivationExportRaw() async {
    final raw = _motivation.exportRaw();
    final slidesList = raw['slides'];
    if (slidesList is! List) return raw;
    final slides = <Map<String, dynamic>>[];
    for (final entry in slidesList) {
      if (entry is! Map) continue;
      final slide = Map<String, dynamic>.from(entry);
      final path = slide['imagePath'] as String?;
      slide['imagePath'] = null;
      if (path != null) {
        try {
          final file = File(path);
          if (await file.exists() &&
              await file.length() <= _maxEmbeddedClipBytes) {
            slide['imageData'] = base64Encode(await file.readAsBytes());
          }
        } catch (_) {
          // Unreadable image — export the slide as text-only.
        }
      }
      slides.add(slide);
    }
    return {...raw, 'slides': slides};
  }

  int get reminderCount => _reminders.all.length;

  /// Write the backup to a temp file and hand it to the system share sheet.
  ///
  /// The file holds every reminder, note, expense and wellbeing entry in
  /// plain JSON, so it's cleaned up afterwards rather than left sitting in
  /// the cache directory indefinitely.
  Future<void> shareBackup() async {
    final dir = await getTemporaryDirectory();
    await _deleteStaleShareFiles(dir);
    final stamp =
        DateTime.now().toIso8601String().replaceAll(':', '').split('.').first;
    final file = File('${dir.path}/smart_reminder_backup_$stamp.json');
    await file.writeAsString(await buildJson());
    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      subject: 'Personal Tracker backup',
    );
    // Give the receiving app time to finish reading the file (it's streamed
    // from this path via FileProvider) before removing it.
    Future.delayed(const Duration(minutes: 5), () {
      file.delete().catchError((_) => file);
    });
  }

  /// Remove backup files left behind by previous shares (e.g. the app was
  /// killed before the delayed cleanup above ran).
  Future<void> _deleteStaleShareFiles(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is File &&
            entity.path.contains('smart_reminder_backup_')) {
          await entity.delete().catchError((_) => entity);
        }
      }
    } catch (_) {
      // Best effort — leftover files aren't worth failing the share over.
    }
  }

  /// Silently write the backup to a local file — no share sheet, nothing
  /// leaves the device. Not a substitute for a real off-device backup (it's
  /// on the same storage as the live data), just a safety net against a
  /// mistake wiping the only copy between manual exports.
  Future<void> writeAutoBackup() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/auto_backup.json');
    await file.writeAsString(await buildJson());
  }

  /// The last silent auto-backup written by [writeAutoBackup], if any.
  Future<String?> readAutoBackup() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/auto_backup.json');
    if (!await file.exists()) return null;
    return file.readAsString();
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

  // A legitimate export of a personal-use amount of data (including a
  // handful of embedded voice clips) comes nowhere near this; it exists to
  // reject a maliciously huge file before it's decoded into memory.
  static const _maxBackupBytes = 200 * 1024 * 1024;

  Future<BackupResult> restoreFromJson(String raw) async {
    if (raw.length > _maxBackupBytes) {
      throw const BackupException('That file is too large to be a backup.');
    }

    late final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const BackupException('That file is not a valid backup.');
      }
      data = decoded;
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException('That file is not a valid backup.');
    }

    if (data['app'] != _magic) {
      throw const BackupException(
          'That file is not a Personal Tracker backup.');
    }
    final schema = (data['schema'] as num?)?.toInt() ?? 0;
    if (schema > schemaVersion) {
      throw const BackupException(
          'This backup was made by a newer version of the app.');
    }

    final reminderList = data['reminders'];
    final reminderJson = reminderList is List
        ? reminderList.whereType<Map>().map((m) => m.cast<String, dynamic>())
            .toList()
        : const <Map<String, dynamic>>[];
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
    await _restoreVoiceClips(reminderJson, reminders);
    final counter = (data['notifCounter'] as num?)?.toInt();
    if (counter != null) await _reminders.setNotifCounter(counter);

    final activityData = _asStringMap(data['activity']);
    await _activity.importRaw(activityData);
    await _restoreActivityVoiceClips(activityData);
    await _expenses.importRaw(_asStringMap(data['expenses']));
    await _earnings.importRaw(_asStringMap(data['earnings']));
    await _wellbeing.importRaw(_asStringMap(data['wellbeing']));
    await _notes.importRaw(_asStringMap(data['notes']));
    await _bike.importRaw(_asStringMap(data['bike']));
    final motivationData = _asStringMap(data['motivation']);
    await _motivation.importRaw(motivationData);
    await _restoreMotivationImages(motivationData);
    await _settings.importRaw(_asStringMap(data['settings']));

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

  /// Tolerates a field that's missing, null, or the wrong JSON type — a
  /// malformed/tampered "backup" file shouldn't crash the restore.
  static Map<String, dynamic> _asStringMap(dynamic value) =>
      value is Map ? value.cast<String, dynamic>() : const {};

  /// Rewrite any inlined voice recordings to local files and point the
  /// restored reminders at them.
  Future<void> _restoreVoiceClips(
    List<Map<String, dynamic>> reminderJson,
    List<Reminder> reminders,
  ) async {
    final byId = {for (final r in reminders) r.id: r};
    for (final j in reminderJson) {
      final audio = j['voiceAudio'] as String?;
      final id = j['id'] as String?;
      if (audio == null || id == null) continue;
      final reminder = byId[id];
      if (reminder == null) continue;
      try {
        final path = await VoiceRecordingService.instance.savedClipPath(id);
        await File(path).writeAsBytes(base64Decode(audio));
        reminder.voicePath = path;
        await _reminders.put(reminder);
      } catch (_) {
        // Couldn't materialise this clip — reminder keeps the normal sound.
      }
    }
  }

  /// Rewrite every inlined Voice-column clip to a local file and point that
  /// day/column's cell at it.
  Future<void> _restoreActivityVoiceClips(
      Map<String, dynamic> activityData) async {
    final clips = activityData['_voiceClips'];
    if (clips is! Map) return;
    for (final entry in clips.entries) {
      final parts = entry.key.toString().split('|');
      if (parts.length != 2) continue;
      final date = DateTime.tryParse(parts[0]);
      final audio = entry.value as String?;
      if (date == null || audio == null) continue;
      try {
        final path =
            await ActivityVoiceService.instance.saveBytes(base64Decode(audio));
        await _activity.setValue(date, parts[1], path);
      } catch (_) {
        // Couldn't materialise this clip — cell stays empty.
      }
    }
  }

  /// Rewrite any inlined slide photos to local files and point the freshly
  /// re-imported slides at them.
  Future<void> _restoreMotivationImages(Map<String, dynamic> motivationData) async {
    final slidesList = motivationData['slides'];
    if (slidesList is! List) return;
    for (final entry in slidesList) {
      if (entry is! Map) continue;
      final image = entry['imageData'] as String?;
      final id = entry['id'] as String?;
      if (image == null || id == null) continue;
      try {
        final path = await MotivationImageService.instance.savedImagePath(id);
        await File(path).writeAsBytes(base64Decode(image));
        await _motivation.setImage(id, path);
      } catch (_) {
        // Couldn't materialise this photo — slide keeps its gradient.
      }
    }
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
