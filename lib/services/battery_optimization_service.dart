import 'package:flutter/services.dart';

/// Checks and requests exemption from Android's battery optimization, which
/// on aggressive OEM skins (ColorOS, MIUI, etc.) can delay or drop scheduled
/// reminder notifications entirely. No-op (always "exempt") on platforms
/// other than Android.
class BatteryOptimizationService {
  BatteryOptimizationService._();
  static final BatteryOptimizationService instance =
      BatteryOptimizationService._();

  static const _channel = MethodChannel('app/battery');

  Future<bool> isExempt() async {
    try {
      final result =
          await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations');
      return result ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Opens the OS's "allow this app to ignore battery optimizations?" prompt.
  Future<void> requestExemption() async {
    try {
      await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {
      // Not on Android, or the OS refused — nothing more we can do.
    }
  }
}
