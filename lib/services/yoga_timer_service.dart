import 'package:flutter/services.dart';

/// Which part of a yoga cycle the timer is in.
enum YogaPhase { ready, hold, rest }

/// Snapshot of the native yoga interval bell (YogaTimerService.kt).
class YogaTimerState {
  final bool running;
  final bool paused;
  final bool finished;
  final YogaPhase phase;
  final int phaseRemainingMs;
  final int phaseLengthMs;
  final int holdMs;
  final int restMs;
  final int totalRounds; // 0 = no limit
  final int roundsDone;

  /// Session time since the first pose began (pauses excluded).
  final int elapsedMs;

  const YogaTimerState({
    this.running = false,
    this.paused = false,
    this.finished = false,
    this.phase = YogaPhase.ready,
    this.phaseRemainingMs = 0,
    this.phaseLengthMs = 0,
    this.holdMs = 15000,
    this.restMs = 0,
    this.totalRounds = 0,
    this.roundsDone = 0,
    this.elapsedMs = 0,
  });

  /// The pose being held now, or coming up next during ready / rest.
  int get currentPose => roundsDone + 1;

  factory YogaTimerState.fromMap(Map<dynamic, dynamic> m) {
    int i(String k, [int d = 0]) => (m[k] as num?)?.toInt() ?? d;
    return YogaTimerState(
      running: m['running'] as bool? ?? false,
      paused: m['paused'] as bool? ?? false,
      finished: m['finished'] as bool? ?? false,
      phase: switch (m['phase']) {
        'hold' => YogaPhase.hold,
        'rest' => YogaPhase.rest,
        _ => YogaPhase.ready,
      },
      phaseRemainingMs: i('phaseRemainingMs'),
      phaseLengthMs: i('phaseLengthMs'),
      holdMs: i('holdMs', 15000),
      restMs: i('restMs'),
      totalRounds: i('totalRounds'),
      roundsDone: i('roundsDone'),
      elapsedMs: i('elapsedMs'),
    );
  }
}

/// Built-in sounds offered in the Yoga tab. Keys match YogaTimerService.kt;
/// 'custom' (a phone sound chosen in the system picker) is handled apart.
const Map<String, String> kYogaSounds = {
  'message': 'Message tone',
  'chime': 'Chime',
  'beep': 'Beep',
  'double': 'Double beep',
  'voice': 'Voice guide',
};

/// A phone sound picked in Android's sound picker.
typedef PickedSound = ({String uri, String title});

/// Thin wrapper over the "app/yoga" platform channel. The timer itself runs
/// in an Android foreground service so it keeps ringing with the screen off.
class YogaTimerService {
  YogaTimerService._();
  static final YogaTimerService instance = YogaTimerService._();

  static const _channel = MethodChannel('app/yoga');

  Future<void> start({
    required Duration hold,
    Duration rest = Duration.zero,
    int totalRounds = 0,
    Duration getReady = Duration.zero,
    String sound = 'message',
    String? soundUri,
    String nextSound = 'chime',
    String? nextUri,
    bool vibrate = true,
    bool ticks = true,
  }) =>
      _call('start', {
        'holdMs': hold.inMilliseconds,
        'restMs': rest.inMilliseconds,
        'totalRounds': totalRounds,
        'readyMs': getReady.inMilliseconds,
        'sound': sound,
        'soundUri': soundUri,
        'nextSound': nextSound,
        'nextUri': nextUri,
        'vibrate': vibrate,
        'ticks': ticks,
      });

  Future<void> pause() => _call('pause');
  Future<void> resume() => _call('resume');
  Future<void> stop() => _call('stop');

  /// Ends the current get-ready / rest and starts the next pose now.
  Future<void> skip() => _call('skip');

  /// Adds time to the current get-ready / rest.
  Future<void> extend(Duration d) => _call('extend', {'ms': d.inMilliseconds});

  /// Plays a sound once. [which] is 'bell' (pose done) or 'next' (begin).
  Future<void> preview(String sound, {String? uri, String which = 'bell'}) =>
      _call('preview', {'sound': sound, 'uri': uri, 'which': which});

  /// Opens Android's notification-sound picker. Null if cancelled.
  Future<PickedSound?> pickSound({String? title, String? current}) async {
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'pickSound', {'title': title, 'uri': current});
      if (m == null) return null;
      return (uri: m['uri'] as String, title: m['title'] as String);
    } catch (_) {
      return null;
    }
  }
  Future<void> clearFinished() => _call('clearFinished');
  Future<void> keepScreenOn(bool on) => _call('keepScreenOn', {'on': on});

  Future<YogaTimerState> state() async {
    try {
      final m = await _channel.invokeMethod<Map<dynamic, dynamic>>('state');
      return m == null ? const YogaTimerState() : YogaTimerState.fromMap(m);
    } catch (_) {
      return const YogaTimerState();
    }
  }

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod(method, args);
    } catch (_) {
      // Not on Android — the Yoga tab simply does nothing.
    }
  }
}
