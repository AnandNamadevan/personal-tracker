import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'models/reminder.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/splash_screen.dart';
import 'services/activity_repository.dart';
import 'services/app_theme.dart';
import 'services/happy_theme.dart';
import 'services/bike_repository.dart';
import 'services/earning_repository.dart';
import 'services/expense_repository.dart';
import 'services/motivation_repository.dart';
import 'services/notes_repository.dart';
import 'services/notification_service.dart';
import 'services/reminder_repository.dart';
import 'services/settings_repository.dart';
import 'services/wellbeing_repository.dart';
import 'widgets/lock_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Hive.initFlutter();
  Hive.registerAdapter(ReminderAdapter());
  await ReminderRepository.instance.init();
  await ActivityRepository.instance.init();
  await ExpenseRepository.instance.init();
  await EarningRepository.instance.init();
  await WellbeingRepository.instance.init();
  await NotesRepository.instance.init();
  await BikeRepository.instance.init();
  await MotivationRepository.instance.init();
  await SettingsRepository.instance.init();

  await NotificationService.instance.init();

  // Existing users (upgrading) already have data — don't show them the intro.
  final settings = SettingsRepository.instance;
  if (!settings.onboardingDone && ReminderRepository.instance.all.isNotEmpty) {
    await settings.setOnboardingDone(true);
  }

  runApp(const ReminderApp());
}

class ReminderApp extends StatelessWidget {
  const ReminderApp({super.key});

  ThemeData _theme(Brightness brightness, AppTheme appTheme, Color seed) {
    if (appTheme == AppTheme.happy) return buildHappyTheme(brightness);
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: appTheme.isPlayful
          ? DynamicSchemeVariant.vibrant
          : DynamicSchemeVariant.tonalSpot,
    );
    final radius = appTheme.isPlayful ? 22.0 : 16.0;
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      cardTheme: CardThemeData(
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        color: scheme.surfaceContainerLow,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
        margin: EdgeInsets.zero,
      ),
      // App bars, the bottom bar and the FAB are painted with the theme
      // gradient (see widgets/gradient_decor.dart); the widgets themselves
      // stay transparent and let that gradient show through, so everything
      // here is tuned for white-on-gradient content.
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 23,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
        iconTheme: IconThemeData(color: Colors.white),
        actionsIconTheme: IconThemeData(color: Colors.white),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: Colors.white.withValues(alpha: 0.28),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        // Small enough that "Reminders" (the longest label) still fits on
        // one line even with 7 destinations on a narrow phone — at the old
        // 12sp/w800 it wrapped to "Reminder" / "s".
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            letterSpacing: -0.2,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : Colors.white.withValues(alpha: 0.75),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : Colors.white.withValues(alpha: 0.75),
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white.withValues(alpha: 0.72),
        indicatorColor: Colors.white,
        dividerColor: Colors.transparent,
        overlayColor: WidgetStateProperty.all(Colors.white24),
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
      chipTheme: ChipThemeData(
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: SettingsRepository.instance.listenable(),
      builder: (context, _, __) {
        final settings = SettingsRepository.instance;
        final appTheme = settings.appTheme;
        final seed = appTheme == AppTheme.custom
            ? settings.customThemeColor
            : appTheme.seed;
        return MaterialApp(
          title: 'Personal Tracker',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light, appTheme, seed),
          darkTheme: _theme(Brightness.dark, appTheme, seed),
          themeMode: settings.themeMode,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear(
                  (settings.textScale * mq.textScaler.scale(1)).clamp(0.8, 2.0),
                ),
                alwaysUse24HourFormat:
                    settings.clock24h ?? mq.alwaysUse24HourFormat,
              ),
              child: child!,
            );
          },
          // Not const: this subtree must rebuild when a setting (e.g. the
          // playful theme's emoji titles, the custom colour) changes. BootGate
          // wraps — not replaces — the real screen, so those rebuilds keep
          // reaching it after the branded splash fades.
          home: BootGate(
            child: settings.onboardingDone
                // ignore: prefer_const_constructors
                ? LockGate(child: HomeScreen())
                : const OnboardingScreen(),
          ),
        );
      },
    );
  }
}
