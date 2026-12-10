import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'app_theme.dart';
import 'hive_encryption.dart';

/// Small key/value store for app-wide preferences (currently just the
/// light/dark theme choice). Backed by a plain Hive box — no codegen.
class SettingsRepository {
  SettingsRepository._();
  static final SettingsRepository instance = SettingsRepository._();

  // Public so NotificationService's background notification-action isolate
  // can read a setting (e.g. hideLockScreenContent) directly, the same way
  // ReminderRepository.boxName lets it reach the reminders box.
  static const String boxName = 'settings';
  static const _themeModeKey = 'themeMode';
  static const _appThemeKey = 'appTheme';
  static const _customColorKey = 'customThemeColor'; // ARGB int
  static const _appLockKey = 'appLock';
  static const _weeklySummaryKey = 'weeklySummary';
  static const _lastWeeklySummaryKey =
      'lastWeeklySummary'; // epoch ms of week Monday
  static const _pausedKey = 'remindersPaused';
  static const _pausedUntilKey = 'remindersPausedUntil';
  static const _favoritesPrefix = 'favorites_';
  static const _categorySoundPrefix = 'catSound_';
  static const _missedDigestKey = 'missedDigest';
  static const _lastMissedDigestKey = 'lastMissedDigest';
  static const _snooze1Key = 'snoozeMinutes1';
  static const _snooze2Key = 'snoozeMinutes2';
  static const _autoBackupKey = 'autoBackupEnabled';
  static const _lastAutoBackupKey = 'lastAutoBackup';
  static const _hideLockScreenKey = 'hideLockScreenContent';
  static const _onboardingDoneKey = 'onboardingDone';
  static const _clock24Key = 'clock24h'; // null = follow device
  static const _weekStartKey = 'weekStart'; // DateTime.monday..sunday
  static const _textScaleKey = 'textScale';
  static const _currencyKey = 'currencySymbol';
  static const _expenseSummaryKey = 'expenseWeeklySummary';
  static const _lastExpenseSummaryKey = 'lastExpenseSummary';
  static const _hiddenFeaturesKey = 'hiddenFeatures'; // list of disabled keys
  static const _motivationAutoAdvanceKey = 'motivationAutoAdvance';
  static const _startupSectionKey = 'startupSection';

  late Box _box;

  Future<void> init() async {
    _box = await HiveEncryption.openBox(boxName);
    await _migrateBikeFeatureKey();
  }

  /// Bike moved from a Reminders sub-tab ('tab.bike') to its own bottom-nav
  /// section ('sec.bike'). Carry over anyone who'd switched it off before.
  Future<void> _migrateBikeFeatureKey() async {
    final hidden = _hiddenFeatures;
    if (hidden.remove('tab.bike')) {
      hidden.add('sec.bike');
      await _box.put(_hiddenFeaturesKey, hidden.toList());
    }
  }

  ValueListenable<Box> listenable() => _box.listenable();

  // ---- feature switches (the Settings "Control panel") ----

  Set<String> get _hiddenFeatures => Set<String>.from(
      _box.get(_hiddenFeaturesKey, defaultValue: <String>[]) as List);

  /// Whether an optional section / tab is switched on. Everything is on by
  /// default; the user opts things out in Settings → Control panel.
  bool featureEnabled(String key) => !_hiddenFeatures.contains(key);

  Future<void> setFeatureEnabled(String key, bool enabled) async {
    final hidden = _hiddenFeatures;
    if (enabled) {
      hidden.remove(key);
    } else {
      hidden.add(key);
    }
    await _box.put(_hiddenFeaturesKey, hidden.toList());
  }

  /// The bottom-nav section shown when the app opens — a [_NavSection]
  /// featureKey, or '' for Reminders (the default). Falls back to Reminders
  /// if the chosen section has since been switched off in Control panel.
  String get startupSection =>
      _box.get(_startupSectionKey, defaultValue: '') as String;

  Future<void> setStartupSection(String featureKey) =>
      _box.put(_startupSectionKey, featureKey);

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

  /// The selected colour theme (accent palette + optional playful emoji).
  AppTheme get appTheme => AppTheme.fromName(_box.get(_appThemeKey) as String?);

  Future<void> setAppTheme(AppTheme theme) =>
      _box.put(_appThemeKey, theme.name);

  /// The user-picked seed colour used when [appTheme] is [AppTheme.custom].
  Color get customThemeColor {
    final v = _box.get(_customColorKey) as int?;
    return v == null ? const Color(0xFF6750A4) : Color(v);
  }

  /// Store [color] and switch the app onto the custom theme.
  Future<void> setCustomThemeColor(Color color) async {
    await _box.put(_customColorKey, color.toARGB32());
    await _box.put(_appThemeKey, AppTheme.custom.name);
  }

  /// Require device biometric / PIN unlock when the app opens or resumes.
  bool get appLockEnabled => _box.get(_appLockKey, defaultValue: false) as bool;

  Future<void> setAppLockEnabled(bool value) => _box.put(_appLockKey, value);

  /// Show a computed "logged N/7 days" tracker summary once a week.
  bool get weeklySummaryEnabled =>
      _box.get(_weeklySummaryKey, defaultValue: false) as bool;

  Future<void> setWeeklySummaryEnabled(bool value) =>
      _box.put(_weeklySummaryKey, value);

  DateTime? get lastWeeklySummary {
    final ms = _box.get(_lastWeeklySummaryKey) as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setLastWeeklySummary(DateTime weekMonday) =>
      _box.put(_lastWeeklySummaryKey, weekMonday.millisecondsSinceEpoch);

  /// When on, every reminder notification is suppressed without touching
  /// each reminder's own active flag — a temporary "do not disturb" for the
  /// whole app (e.g. a holiday), rather than turning reminders off one by one.
  bool get remindersPaused => _box.get(_pausedKey, defaultValue: false) as bool;

  Future<void> setRemindersPaused(bool value) async {
    await _box.put(_pausedKey, value);
    if (!value) await _box.delete(_pausedUntilKey);
  }

  /// Optional date the pause should automatically lift on next app open.
  DateTime? get pausedUntil {
    final ms = _box.get(_pausedUntilKey) as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setPausedUntil(DateTime? date) => date == null
      ? _box.delete(_pausedUntilKey)
      : _box.put(_pausedUntilKey, date.millisecondsSinceEpoch);

  /// Saved quick-add phrases per reminder type (e.g. "every monday 7am gym"),
  /// shown as extra chips above the compose bar alongside the built-in
  /// examples.
  List<String> favoritePhrases(String typeName) => List<String>.from(
      _box.get('$_favoritesPrefix$typeName', defaultValue: <String>[]));

  Future<void> addFavoritePhrase(String typeName, String phrase) async {
    final trimmed = phrase.trim();
    if (trimmed.isEmpty) return;
    final current = favoritePhrases(typeName);
    if (current.contains(trimmed)) return;
    await _box.put('$_favoritesPrefix$typeName', [...current, trimmed]);
  }

  Future<void> removeFavoritePhrase(String typeName, String phrase) async {
    final current = favoritePhrases(typeName)..remove(phrase);
    await _box.put('$_favoritesPrefix$typeName', current);
  }

  /// Sound choice for a category's notifications: 'default' (the app's usual
  /// alarm/notification split), or 'alarm' / 'ringtone' / 'notification' to
  /// force that system sound regardless of the reminder's alarm toggle.
  String categorySound(String category) =>
      _box.get('$_categorySoundPrefix$category', defaultValue: 'default')
          as String;

  Future<void> setCategorySound(String category, String soundKey) =>
      _box.put('$_categorySoundPrefix$category', soundKey);

  /// Show a "you missed N reminders" notification once a day when active
  /// one-time reminders are overdue.
  bool get missedDigestEnabled =>
      _box.get(_missedDigestKey, defaultValue: true) as bool;

  Future<void> setMissedDigestEnabled(bool value) =>
      _box.put(_missedDigestKey, value);

  DateTime? get lastMissedDigest {
    final ms = _box.get(_lastMissedDigestKey) as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setLastMissedDigest(DateTime day) =>
      _box.put(_lastMissedDigestKey, day.millisecondsSinceEpoch);

  /// The two "Snooze" durations offered on reminder notifications.
  int get snoozeMinutes1 => _box.get(_snooze1Key, defaultValue: 10) as int;
  int get snoozeMinutes2 => _box.get(_snooze2Key, defaultValue: 60) as int;

  Future<void> setSnoozeMinutes1(int minutes) => _box.put(_snooze1Key, minutes);
  Future<void> setSnoozeMinutes2(int minutes) => _box.put(_snooze2Key, minutes);

  /// Silently write a local backup file on app open (in addition to, not
  /// instead of, a manual export) so a mistake never wipes the only copy.
  bool get autoBackupEnabled =>
      _box.get(_autoBackupKey, defaultValue: true) as bool;

  Future<void> setAutoBackupEnabled(bool value) =>
      _box.put(_autoBackupKey, value);

  DateTime? get lastAutoBackup {
    final ms = _box.get(_lastAutoBackupKey) as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setLastAutoBackup(DateTime when) =>
      _box.put(_lastAutoBackupKey, when.millisecondsSinceEpoch);

  /// Redact notification content on a locked screen (shows a generic
  /// placeholder instead of the reminder's title/note).
  bool get hideLockScreenContent =>
      _box.get(_hideLockScreenKey, defaultValue: false) as bool;

  Future<void> setHideLockScreenContent(bool value) =>
      _box.put(_hideLockScreenKey, value);

  /// Whether the Motivation slider auto-advances every few seconds.
  bool get motivationAutoAdvance =>
      _box.get(_motivationAutoAdvanceKey, defaultValue: true) as bool;

  Future<void> setMotivationAutoAdvance(bool value) =>
      _box.put(_motivationAutoAdvanceKey, value);

  // ---- Yoga interval bell (Reminders → Yoga tab) ----

  int get yogaIntervalSec => _box.get('yogaIntervalSec', defaultValue: 15) as int;
  Future<void> setYogaIntervalSec(int v) => _box.put('yogaIntervalSec', v);

  /// Number of bells before the session ends; 0 = keep going until stopped.
  int get yogaRounds => _box.get('yogaRounds', defaultValue: 0) as int;
  Future<void> setYogaRounds(int v) => _box.put('yogaRounds', v);

  /// "Get ready" lead-in before the first interval starts.
  int get yogaReadySec => _box.get('yogaReadySec', defaultValue: 5) as int;
  Future<void> setYogaReadySec(int v) => _box.put('yogaReadySec', v);

  String get yogaSound =>
      _box.get('yogaSound', defaultValue: 'message') as String;
  Future<void> setYogaSound(String v) => _box.put('yogaSound', v);

  /// Phone sound for the pose-done bell when [yogaSound] is 'custom'.
  String? get yogaSoundUri => _box.get('yogaSoundUri') as String?;
  String? get yogaSoundTitle => _box.get('yogaSoundTitle') as String?;
  Future<void> setYogaSoundCustom(String uri, String title) async {
    await _box.put('yogaSoundUri', uri);
    await _box.put('yogaSoundTitle', title);
  }

  /// Sound that says "start the next pose" (end of get-ready / rest).
  String get yogaNextSound =>
      _box.get('yogaNextSound', defaultValue: 'chime') as String;
  Future<void> setYogaNextSound(String v) => _box.put('yogaNextSound', v);

  String? get yogaNextUri => _box.get('yogaNextUri') as String?;
  String? get yogaNextTitle => _box.get('yogaNextTitle') as String?;
  Future<void> setYogaNextCustom(String uri, String title) async {
    await _box.put('yogaNextUri', uri);
    await _box.put('yogaNextTitle', title);
  }

  /// Break between poses to change position; 0 = bells back to back.
  int get yogaRestSec => _box.get('yogaRestSec', defaultValue: 10) as int;
  Future<void> setYogaRestSec(int v) => _box.put('yogaRestSec', v);

  /// 3-2-1 ticks before each pose starts.
  bool get yogaTicks => _box.get('yogaTicks', defaultValue: true) as bool;
  Future<void> setYogaTicks(bool v) => _box.put('yogaTicks', v);

  bool get yogaVibrate => _box.get('yogaVibrate', defaultValue: true) as bool;
  Future<void> setYogaVibrate(bool v) => _box.put('yogaVibrate', v);

  bool get yogaKeepScreenOn =>
      _box.get('yogaKeepScreenOn', defaultValue: true) as bool;
  Future<void> setYogaKeepScreenOn(bool v) => _box.put('yogaKeepScreenOn', v);

  /// Finished sessions, newest first: {at: epochMs, ms: activeMs, rounds,
  /// intervalSec}. Capped at 60 entries.
  List<Map> get yogaSessions => List<Map>.from(
      _box.get('yogaSessions', defaultValue: const <Map>[]) as List);

  Future<void> setYogaSessions(List<Map> sessions) =>
      _box.put('yogaSessions', sessions);

  Future<void> addYogaSession(
      {required int activeMs,
      required int rounds,
      required int intervalSec,
      int restSec = 0}) {
    final list = yogaSessions
      ..insert(0, {
        'at': DateTime.now().millisecondsSinceEpoch,
        'ms': activeMs,
        'rounds': rounds,
        'intervalSec': intervalSec,
        'restSec': restSec,
      });
    return _box.put('yogaSessions', list.take(60).toList());
  }

  /// Whether the first-run intro has been shown.
  bool get onboardingDone =>
      _box.get(_onboardingDoneKey, defaultValue: false) as bool;

  Future<void> setOnboardingDone(bool value) =>
      _box.put(_onboardingDoneKey, value);

  /// Force a 12h / 24h clock, or null to follow the device setting.
  bool? get clock24h => _box.get(_clock24Key) as bool?;

  Future<void> setClock24h(bool? value) =>
      value == null ? _box.delete(_clock24Key) : _box.put(_clock24Key, value);

  /// First day of the week for the tracker & summaries
  /// (DateTime.monday..DateTime.sunday). Defaults to Monday.
  int get weekStart =>
      (_box.get(_weekStartKey, defaultValue: DateTime.monday) as int)
          .clamp(DateTime.monday, DateTime.sunday);

  Future<void> setWeekStart(int weekday) => _box.put(_weekStartKey, weekday);

  /// UI text scale multiplier (1.0 = system default).
  double get textScale =>
      (_box.get(_textScaleKey, defaultValue: 1.0) as num).toDouble();

  Future<void> setTextScale(double value) => _box.put(_textScaleKey, value);

  /// Currency symbol shown in the Manage Expense tab. Defaults to the rupee.
  String get currencySymbol =>
      _box.get(_currencyKey, defaultValue: '₹') as String;

  Future<void> setCurrencySymbol(String symbol) =>
      _box.put(_currencyKey, symbol.trim().isEmpty ? '₹' : symbol.trim());

  /// A weekly "you spent X last week" notification for Manage Expense.
  bool get expenseWeeklySummary =>
      _box.get(_expenseSummaryKey, defaultValue: false) as bool;

  Future<void> setExpenseWeeklySummary(bool value) =>
      _box.put(_expenseSummaryKey, value);

  DateTime? get lastExpenseSummary {
    final ms = _box.get(_lastExpenseSummaryKey) as int?;
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> setLastExpenseSummary(DateTime weekStart) =>
      _box.put(_lastExpenseSummaryKey, weekStart.millisecondsSinceEpoch);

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
