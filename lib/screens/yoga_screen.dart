import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../services/settings_repository.dart';
import '../services/yoga_timer_service.dart';
import '../widgets/gradient_decor.dart';

const List<int> _intervalPresets = [10, 15, 20, 30, 40, 45, 60, 90, 120];
const List<int> _restPresets = [0, 5, 10, 15, 20, 30, 45, 60];
const List<int> _readyPresets = [0, 3, 5, 10];

String _fmtInterval(int sec) {
  if (sec < 60) return '${sec}s';
  if (sec % 60 == 0) return '${sec ~/ 60} min';
  return '${sec ~/ 60}m ${sec % 60}s';
}

String _fmtClock(int ms) {
  final s = (ms / 1000).floor().clamp(0, 1 << 31);
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
  final ss = sec.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// Reminders → Yoga. A pose timer: hold each pose for a set time (15s, 40s,
/// 1 min… or any custom value), hear the bell, get a short rest to move into
/// the next pose, then a "begin" chime — repeated until you stop or the
/// chosen number of poses is done. The timing runs in a native foreground
/// service, so it keeps going with the screen locked.
class YogaView extends StatefulWidget {
  const YogaView({super.key});

  @override
  State<YogaView> createState() => _YogaViewState();
}

class _YogaViewState extends State<YogaView>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        AutomaticKeepAliveClientMixin {
  final _svc = YogaTimerService.instance;
  final _settings = SettingsRepository.instance;

  YogaTimerState _state = const YogaTimerState();
  final Stopwatch _sinceFetch = Stopwatch();
  Timer? _poll;
  late final Ticker _ticker;

  /// Shown after a session ends, until dismissed or a new one starts.
  ({int ms, int rounds})? _lastSummary;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker((_) {
      if (mounted) setState(() {});
    });
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      await _refreshInner();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refreshInner() async {
    final st = await _svc.state();
    if (!mounted) return;
    _sinceFetch
      ..reset()
      ..start();

    if (st.finished) {
      // Session ended (pose count reached, or stopped after ≥1 pose) —
      // log it once, then clear the flag natively.
      final ms = math.max(0, st.elapsedMs);
      _lastSummary = (ms: ms, rounds: st.roundsDone);
      await _settings.addYogaSession(
        activeMs: ms,
        rounds: st.roundsDone,
        intervalSec: st.holdMs ~/ 1000,
        restSec: st.restMs ~/ 1000,
      );
      await _svc.clearFinished();
    }
    if (!st.running) await _svc.keepScreenOn(false);

    setState(() => _state = st);
    _syncLoops();
  }

  void _syncLoops() {
    final active = _state.running;
    if (active && _poll == null) {
      _poll = Timer.periodic(
          const Duration(milliseconds: 400), (_) => _refresh());
    } else if (!active) {
      _poll?.cancel();
      _poll = null;
    }
    final animate = active && !_state.paused;
    if (animate && !_ticker.isActive) _ticker.start();
    if (!animate && _ticker.isActive) _ticker.stop();
  }

  bool get _live => _state.running && !_state.paused;

  /// Native values, advanced locally between polls for a smooth display.
  int get _liveRemaining => _live
      ? math.max(0, _state.phaseRemainingMs - _sinceFetch.elapsedMilliseconds)
      : _state.phaseRemainingMs;

  int get _liveElapsed {
    if (!_live || _state.phase == YogaPhase.ready) return _state.elapsedMs;
    return _state.elapsedMs + _sinceFetch.elapsedMilliseconds;
  }

  // ---- actions ----

  Future<void> _start() async {
    setState(() => _lastSummary = null);
    await _svc.start(
      hold: Duration(seconds: _settings.yogaIntervalSec),
      rest: Duration(seconds: _settings.yogaRestSec),
      totalRounds: _settings.yogaRounds,
      getReady: Duration(seconds: _settings.yogaReadySec),
      sound: _settings.yogaSound,
      soundUri: _settings.yogaSoundUri,
      nextSound: _settings.yogaNextSound,
      nextUri: _settings.yogaNextUri,
      vibrate: _settings.yogaVibrate,
      ticks: _settings.yogaTicks,
    );
    if (_settings.yogaKeepScreenOn) await _svc.keepScreenOn(true);
    await _refresh();
  }

  Future<void> _togglePause() async {
    _state.paused ? await _svc.resume() : await _svc.pause();
    await _refresh();
  }

  Future<void> _stop() async {
    await _svc.stop();
    await _svc.keepScreenOn(false);
    await _refresh();
  }

  Future<void> _skip() async {
    await _svc.skip();
    await _refresh();
  }

  Future<void> _extend() async {
    await _svc.extend(const Duration(seconds: 10));
    await _refresh();
  }

  /// Minutes/seconds picker; returns seconds, or null if cancelled / too short.
  Future<int?> _pickDuration(String title, int currentSec,
      {int minSec = 3}) async {
    var picked = Duration(seconds: currentSec);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: Theme.of(ctx).textTheme.titleMedium),
              SizedBox(
                height: 200,
                child: CupertinoTimerPicker(
                  mode: CupertinoTimerPickerMode.ms,
                  initialTimerDuration: picked,
                  onTimerDurationChanged: (d) => picked = d,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Set'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return null;
    final secs = picked.inSeconds;
    if (secs < minSec) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pick at least $minSec seconds')),
        );
      }
      return null;
    }
    return secs;
  }

  Future<void> _pickCustomInterval() async {
    final secs =
        await _pickDuration('Hold each pose for…', _settings.yogaIntervalSec);
    if (secs == null) return;
    await _settings.setYogaIntervalSec(secs);
    setState(() {});
  }

  Future<void> _pickCustomRest() async {
    final secs = await _pickDuration(
        'Rest between poses…', math.max(1, _settings.yogaRestSec),
        minSec: 1);
    if (secs == null) return;
    await _settings.setYogaRestSec(secs);
    setState(() {});
  }

  // ---- UI ----

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _state.running ? _runningView(context) : _setupView(context);
  }

  Widget _ring({
    required double progress,
    required String big,
    required String small,
    String? top,
    Color? color,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return SizedBox(
      width: 250,
      height: 250,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              strokeWidth: 14,
              strokeCap: StrokeCap.round,
              color: c,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (top != null)
                  Text(top,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: c,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2)),
                Text(big,
                    style: const TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()])),
                Text(small,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _poseLabel(YogaTimerState st) {
    final n = st.totalRounds > 0
        ? math.min(st.currentPose, st.totalRounds)
        : st.currentPose;
    return st.totalRounds > 0 ? 'Pose $n of ${st.totalRounds}' : 'Pose $n';
  }

  Widget _runningView(BuildContext context) {
    final st = _state;
    final scheme = Theme.of(context).colorScheme;
    final remaining = _liveRemaining;
    final length = math.max(1, st.phaseLengthMs);
    final done = st.totalRounds > 0 && st.roundsDone >= st.totalRounds;

    final (String top, String small, Color color) = switch (st.phase) {
      _ when done => ('WELL DONE', 'session complete', Colors.green),
      YogaPhase.ready => ('GET READY', 'Next: ${_poseLabel(st)}', scheme.tertiary),
      YogaPhase.rest => (
          'REST · CHANGE POSE',
          'Next: ${_poseLabel(st)}',
          Colors.teal
        ),
      YogaPhase.hold => ('HOLD', _poseLabel(st), scheme.primary),
    };
    // Hold fills up as the pose goes on; ready / rest drain down to "go".
    final elapsedInPhase = (length - remaining) / length;
    final progress =
        st.phase == YogaPhase.hold ? elapsedInPhase : 1 - elapsedInPhase;
    final betweenPoses = st.phase != YogaPhase.hold && !done;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 32),
      children: [
        Center(
          child: _ring(
            progress: done ? 1 : progress,
            top: st.paused ? 'PAUSED' : top,
            big: done ? '✓' : '${(remaining / 1000).ceil()}',
            small: small,
            color: color,
          ),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _stat(context, '${st.roundsDone}', 'poses done'),
            const SizedBox(width: 28),
            _stat(context, _fmtClock(_liveElapsed), 'total time'),
          ],
        ),
        if (st.totalRounds > 0) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: (st.roundsDone / st.totalRounds).clamp(0.0, 1.0),
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
        ],
        if (betweenPoses) ...[
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _extend,
                  icon: const Icon(Icons.more_time),
                  label: const Text('+10s'),
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _skip,
                  icon: const Icon(Icons.skip_next_rounded),
                  label: const Text('Start now'),
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _stop,
                icon: const Icon(Icons.stop_rounded),
                label: const Text('Stop'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: done ? null : _togglePause,
                icon: Icon(st.paused
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded),
                label: Text(st.paused ? 'Resume' : 'Pause'),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Bell = pose done. Chime = start the next pose. '
          'Keeps working with the screen locked; you can control it from the '
          'notification too.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, String value, String label) => Column(
        children: [
          Text(value,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      );

  Widget _section(BuildContext context, String title, Widget child,
          {Widget? trailing, String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                if (trailing != null) trailing,
              ],
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(hint,
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );

  Widget _setupView(BuildContext context) {
    final s = _settings;
    final hold = s.yogaIntervalSec;
    final rest = s.yogaRestSec;
    final rounds = s.yogaRounds;
    final isCustomHold = !_intervalPresets.contains(hold);
    final isCustomRest = !_restPresets.contains(rest);
    final sessionSec = rounds * hold + math.max(0, rounds - 1) * rest;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: [
        if (_lastSummary != null) _summaryCard(context, _lastSummary!),
        Center(
          child: _ring(
            progress: 1,
            top: 'HOLD',
            big: hold < 60 ? '$hold' : _fmtClock(hold * 1000),
            small: rest == 0
                ? (hold < 60 ? 'seconds per pose' : 'per pose')
                : '+ ${_fmtInterval(rest)} rest to change pose',
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 56,
          child: GradientFab(
            heroTag: 'yoga-start',
            onPressed: _start,
            icon: Icons.self_improvement,
            label: 'Start yoga',
          ),
        ),
        _section(
          context,
          'Hold each pose for',
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _intervalPresets)
                ChoiceChip(
                  label: Text(_fmtInterval(p)),
                  selected: hold == p,
                  onSelected: (_) async {
                    await s.setYogaIntervalSec(p);
                    setState(() {});
                  },
                ),
              ChoiceChip(
                avatar: const Icon(Icons.tune, size: 18),
                label: Text(isCustomHold ? _fmtInterval(hold) : 'Custom'),
                selected: isCustomHold,
                onSelected: (_) => _pickCustomInterval(),
              ),
            ],
          ),
          hint: 'The bell rings when this time is up.',
        ),
        _section(
          context,
          'Rest between poses',
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _restPresets)
                ChoiceChip(
                  label: Text(p == 0 ? 'Off' : _fmtInterval(p)),
                  selected: rest == p,
                  onSelected: (_) async {
                    await s.setYogaRestSec(p);
                    setState(() {});
                  },
                ),
              ChoiceChip(
                avatar: const Icon(Icons.tune, size: 18),
                label: Text(isCustomRest ? _fmtInterval(rest) : 'Custom'),
                selected: isCustomRest,
                onSelected: (_) => _pickCustomRest(),
              ),
            ],
          ),
          hint: 'Time to come out of the pose and get into the next one. '
              'A chime tells you when to begin.',
        ),
        _section(
          context,
          'How many poses',
          Row(
            children: [
              IconButton.filledTonal(
                onPressed: rounds == 0
                    ? null
                    : () async {
                        await s.setYogaRounds(math.max(0, rounds - 1));
                        setState(() {});
                      },
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(rounds == 0 ? 'Until I stop' : '$rounds poses',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      rounds == 0
                          ? 'keeps going, tap Stop when done'
                          : 'session ≈ ${_fmtClock(sessionSec * 1000)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: () async {
                  await s.setYogaRounds(rounds + 1);
                  setState(() {});
                },
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          trailing: rounds == 0
              ? null
              : TextButton(
                  onPressed: () async {
                    await s.setYogaRounds(0);
                    setState(() {});
                  },
                  child: const Text('No limit'),
                ),
        ),
        _soundSection(
          context,
          title: 'Bell sound · pose done',
          hint: 'Rings when the hold time is up — come out of the pose.',
          which: 'bell',
        ),
        _soundSection(
          context,
          title: 'Next pose sound · rest over',
          hint: 'Plays when get-ready or rest ends — start the next pose.',
          which: 'next',
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Uses media volume, so it plays even when the phone is on silent.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        _section(
          context,
          'Get ready before the first pose',
          Wrap(
            spacing: 8,
            children: [
              for (final r in _readyPresets)
                ChoiceChip(
                  label: Text(r == 0 ? 'Off' : '${r}s'),
                  selected: s.yogaReadySec == r,
                  onSelected: (_) async {
                    await s.setYogaReadySec(r);
                    setState(() {});
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('3-2-1 countdown before each pose'),
          subtitle: const Text('Soft ticks at the end of get-ready and rest'),
          value: s.yogaTicks,
          onChanged: (v) async {
            await s.setYogaTicks(v);
            setState(() {});
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Vibrate'),
          subtitle: const Text('Buzz at each bell and chime'),
          value: s.yogaVibrate,
          onChanged: (v) async {
            await s.setYogaVibrate(v);
            setState(() {});
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Keep screen on'),
          subtitle: const Text('So you can glance at the countdown'),
          value: s.yogaKeepScreenOn,
          onChanged: (v) async {
            await s.setYogaKeepScreenOn(v);
            setState(() {});
          },
        ),
        _historySection(context),
      ],
    );
  }

  /// Sound chooser for the pose-done bell ([which] = 'bell') or the
  /// next-pose chime ('next'): built-in sounds plus any phone sound.
  Widget _soundSection(BuildContext context,
      {required String title, required String hint, required String which}) {
    final s = _settings;
    final isBell = which == 'bell';
    final key = isBell ? s.yogaSound : s.yogaNextSound;
    final uri = isBell ? s.yogaSoundUri : s.yogaNextUri;
    final customTitle = isBell ? s.yogaSoundTitle : s.yogaNextTitle;

    Future<void> select(String k) async {
      isBell ? await s.setYogaSound(k) : await s.setYogaNextSound(k);
      setState(() {});
      _svc.preview(k,
          uri: isBell ? s.yogaSoundUri : s.yogaNextUri, which: which);
    }

    Future<void> pickPhoneSound() async {
      final picked = await _svc.pickSound(
        title: isBell ? 'Bell sound (pose done)' : 'Next pose sound',
        current: uri,
      );
      if (picked == null) return;
      isBell
          ? await s.setYogaSoundCustom(picked.uri, picked.title)
          : await s.setYogaNextCustom(picked.uri, picked.title);
      await select('custom');
    }

    return _section(
      context,
      title,
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final e in kYogaSounds.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: key == e.key,
              onSelected: (_) => select(e.key),
            ),
          ChoiceChip(
            avatar: const Icon(Icons.library_music_outlined, size: 18),
            label: Text(key == 'custom' && customTitle != null
                ? customTitle
                : 'Phone sounds…'),
            selected: key == 'custom',
            onSelected: (_) => pickPhoneSound(),
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Play sound',
        icon: const Icon(Icons.volume_up_outlined),
        onPressed: () => _svc.preview(key, uri: uri, which: which),
      ),
      hint: hint,
    );
  }

  Widget _summaryCard(BuildContext context, ({int ms, int rounds}) sum) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GradientCard(
        child: Row(
          children: [
            const Text('🧘', style: TextStyle(fontSize: 34)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Session complete',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800)),
                  Text(
                      '${sum.rounds} poses · ${_fmtClock(sum.ms)}',
                      style: const TextStyle(color: Colors.white)),
                ],
              ),
            ),
            IconButton(
              color: Colors.white,
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _lastSummary = null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _historySection(BuildContext context) {
    final sessions = _settings.yogaSessions;
    if (sessions.isEmpty) return const SizedBox.shrink();
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    final week = sessions.where((m) =>
        DateTime.fromMillisecondsSinceEpoch(m['at'] as int).isAfter(weekAgo));
    final weekMs = week.fold<int>(0, (a, m) => a + (m['ms'] as int));

    return _section(
      context,
      'Recent sessions',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              'Last 7 days: ${week.length} sessions · ${_fmtClock(weekMs)} total',
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 4),
          for (final m in sessions.take(5))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.self_improvement),
              title: Text(
                  '${m['rounds']} poses × ${_fmtInterval(m['intervalSec'] as int)}'
                  '${((m['restSec'] as int?) ?? 0) > 0 ? ' + ${_fmtInterval(m['restSec'] as int)} rest' : ''}'
                  ' · ${_fmtClock(m['ms'] as int)}'),
              subtitle: Text(_when(
                  DateTime.fromMillisecondsSinceEpoch(m['at'] as int))),
              trailing: IconButton(
                tooltip: 'Delete session',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteSession(m),
              ),
            ),
        ],
      ),
      trailing: TextButton(
        onPressed: _clearAllSessions,
        child: const Text('Clear all'),
      ),
    );
  }

  Future<void> _deleteSession(Map session) async {
    final before = _settings.yogaSessions;
    await _settings.setYogaSessions(
        before.where((m) => m['at'] != session['at']).toList());
    if (!mounted) return;
    setState(() {});
    _undoSnack('Session deleted', before);
  }

  Future<void> _clearAllSessions() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all sessions?'),
        content: const Text('This removes your whole yoga session history.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Clear')),
        ],
      ),
    );
    if (ok != true) return;
    final before = _settings.yogaSessions;
    await _settings.setYogaSessions(const []);
    if (!mounted) return;
    setState(() {});
    _undoSnack('History cleared', before);
  }

  void _undoSnack(String text, List<Map> restore) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await _settings.setYogaSessions(restore);
            if (mounted) setState(() {});
          },
        ),
      ));
  }

  String _when(DateTime d) {
    final now = DateTime.now();
    final t =
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return 'Today, $t';
    }
    final y = now.subtract(const Duration(days: 1));
    if (d.year == y.year && d.month == y.month && d.day == y.day) {
      return 'Yesterday, $t';
    }
    return '${d.day}/${d.month}/${d.year}, $t';
  }
}
