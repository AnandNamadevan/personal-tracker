import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Stores a copy of a picked photo per motivation slide, on-device only —
/// mirrors how VoiceRecordingService keeps a stable per-reminder clip.
class MotivationImageService {
  MotivationImageService._();
  static final MotivationImageService instance = MotivationImageService._();

  Future<Directory> _imageDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/motivation_images');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Stable path for a slide's image (may not exist yet).
  Future<String> savedImagePath(String slideId) async =>
      '${(await _imageDir()).path}/$slideId.jpg';

  /// Copies [sourcePath] (from the image picker) into this slide's stable
  /// location, replacing any previous image, and returns that path.
  Future<String> adopt(String slideId, String sourcePath) async {
    final dest = await savedImagePath(slideId);
    if (sourcePath != dest) {
      await File(sourcePath).copy(dest);
    }
    return dest;
  }

  Future<void> deleteImage(String slideId) async {
    final f = File(await savedImagePath(slideId));
    if (await f.exists()) await f.delete();
  }
}
