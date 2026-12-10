import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Stores a recorded voice clip per (column, day) cell of a Voice-type
/// tracker column — on-device only, same as every other recording in the
/// app. Each clip gets a fresh unique filename; the cell's stored "value" is
/// simply that file's path, so renaming the column or moving the cell
/// doesn't require touching the file at all.
class ActivityVoiceService {
  ActivityVoiceService._();
  static final ActivityVoiceService instance = ActivityVoiceService._();

  Future<Directory> _clipDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/activity_voice');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _freshClipFile() async {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return File('${(await _clipDir()).path}/cell_$stamp.m4a');
  }

  /// Copies a freshly recorded draft clip (from VoiceRecordingService) into
  /// this cell's permanent storage and returns that stable path.
  Future<String> adopt(String sourcePath) async {
    final dest = await _freshClipFile();
    await File(sourcePath).copy(dest.path);
    return dest.path;
  }

  /// Writes a decoded clip (e.g. from a restored backup) straight to a fresh
  /// stable path and returns it.
  Future<String> saveBytes(List<int> bytes) async {
    final dest = await _freshClipFile();
    await dest.writeAsBytes(bytes);
    return dest.path;
  }

  Future<void> deleteClip(String path) async {
    if (path.isEmpty) return;
    final f = File(path);
    if (await f.exists()) await f.delete();
  }
}
