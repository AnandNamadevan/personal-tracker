import 'package:flutter/services.dart';

/// Reads which long-press launcher-icon shortcut (if any) the app was
/// opened from — "add_reminder" or "open_tracker" — via the same native
/// channel used for shared-text ("app/share"). No-op on platforms other
/// than Android.
class AppShortcutService {
  AppShortcutService._();

  static const _channel = MethodChannel('app/share');

  /// Consumes and returns the pending shortcut action, if any. Calling this
  /// clears it on the native side, same as [SharedTextService.consume].
  static Future<String?> consume() async {
    try {
      return await _channel.invokeMethod<String>('getPendingAction');
    } catch (_) {
      return null;
    }
  }
}
