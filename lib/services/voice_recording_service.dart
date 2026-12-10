import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Records short voice clips on-device and publishes them (via a platform
/// channel, see VoiceSound.kt) as system notification sounds so a reminder
/// can play the user's own voice when it fires. Nothing here touches the
/// network — the app holds no INTERNET permission.
class VoiceRecordingService {
  VoiceRecordingService._();
  static final VoiceRecordingService instance = VoiceRecordingService._();

  static const _platform = MethodChannel('app/voice');
  final AudioRecorder _recorder = AudioRecorder();

  Future<Directory> _clipDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/voice_reminders');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Stable path for a saved reminder's clip (may not exist yet).
  Future<String> savedClipPath(String reminderId) async =>
      '${(await _clipDir()).path}/$reminderId.m4a';

  /// A throwaway path for a clip being recorded in the compose sheet, before
  /// the reminder (and its id) exists.
  Future<String> draftClipPath() async {
    final dir = await getTemporaryDirectory();
    return '${dir.path}/voice_draft_${DateTime.now().millisecondsSinceEpoch}.m4a';
  }

  Future<bool> hasMicPermission() => _recorder.hasPermission();

  Future<void> start(String toPath) => _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
        path: toPath,
      );

  Future<String?> stop() => _recorder.stop();

  Future<void> cancel() => _recorder.cancel();

  Future<bool> isRecording() => _recorder.isRecording();

  Stream<Amplitude> amplitudeStream() =>
      _recorder.onAmplitudeChanged(const Duration(milliseconds: 200));

  Future<void> disposeRecorder() => _recorder.dispose();

  /// Copy a clip (a freshly recorded draft, or another reminder's saved clip)
  /// into [reminderId]'s stable location and return that path. The source is
  /// left in place — draft files live in the OS temp dir and are reclaimed
  /// automatically; a duplicated reminder must not disturb the original.
  Future<String> adopt(String reminderId, String sourcePath) async {
    final dest = await savedClipPath(reminderId);
    if (sourcePath != dest) {
      await File(sourcePath).copy(dest);
    }
    return dest;
  }

  Future<void> deleteClip(String reminderId) async {
    final f = File(await savedClipPath(reminderId));
    if (await f.exists()) await f.delete();
  }

  /// Publish [path] as a system notification sound keyed by [key] (the
  /// reminder's notification id). Returns a content:// URI, or null if the
  /// platform couldn't register it (caller should fall back to the tone).
  Future<String?> registerSound(String key, String path) async {
    try {
      return await _platform.invokeMethod<String>(
        'registerSound',
        {'key': key, 'path': path},
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> unregisterSound(String key) async {
    try {
      await _platform.invokeMethod('unregisterSound', {'key': key});
    } catch (_) {
      // Nothing registered, or platform unavailable — fine.
    }
  }
}
