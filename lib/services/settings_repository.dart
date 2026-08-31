import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Small key/value store for app-wide preferences (currently just the
/// light/dark theme choice). Backed by a plain Hive box — no codegen.
class SettingsRepository {
  SettingsRepository._();
  static final SettingsRepository instance = SettingsRepository._();

  static const _boxName = 'settings';
  static const _themeModeKey = 'themeMode';
  static const _appLockKey = 'appLock';

  late Box _box;

  Future<void> init() async {
    _box = await Hive.openBox(_boxName);
  }

  ValueListenable<Box> listenable() => _box.listenable();

  ThemeMode get themeMode {
    switch (_box.get(_themeModeKey) as String?) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _box.put(_themeModeKey, mode.name);

  /// Require device biometric / PIN unlock when the app opens or resumes.
  bool get appLockEnabled => _box.get(_appLockKey, defaultValue: false) as bool;

  Future<void> setAppLockEnabled(bool value) =>
      _box.put(_appLockKey, value);

  // ---- backup / restore ----

  Map<String, dynamic> exportRaw() {
    final out = <String, dynamic>{};
    for (final key in _box.keys) {
      out[key.toString()] = _box.get(key);
    }
    return out;
  }

  Future<void> importRaw(Map<String, dynamic> data) async {
    await _box.clear();
    for (final entry in data.entries) {
      await _box.put(entry.key, entry.value);
    }
  }
}
