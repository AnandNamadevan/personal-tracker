import 'package:flutter/services.dart';

/// Thin bridge over the native "app/files" channel: opens the system document
/// picker (Storage Access Framework) and returns the chosen file's text.
///
/// Used for "Restore from backup" and "Import calendar (.ics)" so the user can
/// pick the file directly instead of copy-pasting its contents. Kept as a
/// hand-written MethodChannel to avoid the file_picker plugin, which doesn't
/// build against this project's SDK/dependency pins.
class FileImportService {
  FileImportService._();
  static final FileImportService instance = FileImportService._();

  static const _channel = MethodChannel('app/files');

  /// Shows the file picker and returns the selected file's contents as text.
  /// Returns null when the user cancels. Throws [PlatformException] if no file
  /// app is available or the file can't be read.
  Future<String?> pickTextFile() {
    return _channel.invokeMethod<String>('pickTextFile');
  }
}
