import 'package:flutter/services.dart';

/// Bridges the native ACTION_SEND handler in MainActivity: returns any text
/// that was shared into the app since the last call, then clears it.
class SharedTextService {
  SharedTextService._();

  static const _channel = MethodChannel('app/share');

  static Future<String?> consume() async {
    try {
      final text = await _channel.invokeMethod<String>('getSharedText');
      final trimmed = text?.trim();
      return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    } catch (_) {
      return null; // channel not wired (e.g. iOS) — no-op
    }
  }
}
