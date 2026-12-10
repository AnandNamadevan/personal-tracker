import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import '../services/notification_service.dart';
import '../services/reminder_repository.dart';
import '../services/settings_repository.dart';

/// Shown once, on first launch. A few colourful cards that explain the app,
/// with an option to drop in example reminders so the first screen isn't
/// empty.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;
  bool _addExamples = true;
  bool _busy = false;

  static const _pages = <_OnboardPage>[
    _OnboardPage(
      emoji: '💬',
      accent: Color(0xFF4C8DFF),
      confetti: ['⏰', '📅', '✨', '📝'],
      title: 'Reminders in plain English',
      body: 'Type "tomorrow 4pm call bank" or "every monday 9am gym" — the app '
          'works out the time and the repeat for you.',
    ),
    _OnboardPage(
      emoji: '🔥',
      accent: Color(0xFF3FBF6F),
      confetti: ['✅', '📊', '⭐', '💪'],
      title: 'Build streaks in the Tracker',
      body: 'A simple weekly grid for habits — a Yes/No tick, a number, a '
          'time, or a short note. Streaks and charts live in Insights.',
    ),
    _OnboardPage(
      emoji: '🎙️',
      accent: Color(0xFFFF5C93),
      confetti: ['🗣️', '🔊', '💤', '🎵'],
      title: 'Your voice, your alarm',
      body: 'Record a short clip for any reminder and it plays on a loop when '
          'the reminder fires, instead of a ringtone.',
    ),
    _OnboardPage(
      emoji: '🔒',
      accent: Color(0xFF9B6BFF),
      confetti: ['🛡️', '📵', '🙈', '💚'],
      title: 'It all stays on your phone',
      body: 'No account, no ads, no cloud. The app has no internet permission '
          'at all — your reminders never leave the device.',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool seed}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (seed && _addExamples) await _seedExamples();
    } catch (_) {
      // Seeding is best-effort — still finish onboarding.
    }
    // MaterialApp rebuilds from the settings listenable and swaps in the app.
    await SettingsRepository.instance.setOnboardingDone(true);
  }

  Future<void> _seedExamples() async {
    const uuid = Uuid();
    final repo = ReminderRepository.instance;
    final now = DateTime.now();
    final examples = <Reminder>[
      Reminder(
        id: uuid.v4(),
        title: 'Drink a glass of water 💧',
        rawText: 'drink water 9am',
        dateTime: DateTime(2000, 1, 1, 9, 0),
        type: ReminderType.daily,
        notificationId: repo.nextNotificationId(),
        isAlarm: false,
        category: 'Health',
      ),
      Reminder(
        id: uuid.v4(),
        title: 'Weekly review 🗓️',
        rawText: 'every friday 5pm weekly review',
        dateTime: DateTime(2000, 1, 1, 17, 0),
        type: ReminderType.weekly,
        weekday: DateTime.friday,
        notificationId: repo.nextNotificationId(),
        isAlarm: false,
        category: 'Work',
      ),
      Reminder(
        id: uuid.v4(),
        title: 'Try Personal Tracker 👋',
        rawText: 'welcome reminder',
        dateTime: now.add(const Duration(minutes: 10)),
        type: ReminderType.once,
        notificationId: repo.nextNotificationId(),
        isAlarm: false,
      ),
    ];
    for (final r in examples) {
      await repo.put(r);
      try {
        await NotificationService.instance.schedule(r);
      } catch (_) {
        // Permission not granted yet — the reminder still saves and arms later.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final page = _pages[_page];
    final last = _page == _pages.length - 1;

    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              page.accent.withValues(alpha: 0.16),
              scheme.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _busy ? null : () => _finish(seed: false),
                  child: const Text('Skip'),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (context, i) => _Page(page: _pages[i]),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? page.accent : scheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              if (last)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _addExamples,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _addExamples = v ?? true),
                    title: const Text('Add a few example reminders'),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: page.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _busy
                        ? null
                        : () {
                            if (last) {
                              _finish(seed: true);
                            } else {
                              _controller.nextPage(
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeOut,
                              );
                            }
                          },
                    child: Text(
                      last ? "Let's go 🎉" : 'Next',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Page extends StatelessWidget {
  final _OnboardPage page;
  const _Page({required this.page});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Animated hero: a soft "sticker" blob with the emoji, plus a few
          // smaller emoji scattered around it.
          TweenAnimationBuilder<double>(
            key: ValueKey(page.emoji),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 550),
            curve: Curves.elasticOut,
            builder: (context, t, child) => Transform.scale(
              scale: 0.6 + 0.4 * t.clamp(0.0, 1.0),
              child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
            ),
            child: SizedBox(
              width: 220,
              height: 200,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (var i = 0; i < page.confetti.length; i++)
                    _confettiAt(i, page.confetti.length),
                  Container(
                    width: 148,
                    height: 148,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          page.accent.withValues(alpha: 0.35),
                          page.accent.withValues(alpha: 0.12),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: page.accent.withValues(alpha: 0.30),
                          blurRadius: 28,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child:
                        Text(page.emoji, style: const TextStyle(fontSize: 72)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 40),
          Text(
            page.title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 14),
          Text(
            page.body,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(color: scheme.onSurfaceVariant, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _confettiAt(int index, int total) {
    // Spread the little emoji around a ring behind the main blob.
    final angle = (index / total) * 2 * math.pi + math.pi / 5;
    final radius = index.isEven ? 96.0 : 84.0;
    return Transform.translate(
      offset: Offset(radius * math.cos(angle), radius * math.sin(angle)),
      child: Opacity(
        opacity: 0.9,
        child: Text(page.confetti[index],
            style: TextStyle(fontSize: index.isEven ? 26 : 20)),
      ),
    );
  }
}

class _OnboardPage {
  final String emoji;
  final Color accent;
  final List<String> confetti;
  final String title;
  final String body;
  const _OnboardPage({
    required this.emoji,
    required this.accent,
    required this.confetti,
    required this.title,
    required this.body,
  });
}
