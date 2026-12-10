import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// "Happy Hub" look: a candy-coloured sticker book. Sunshine yellow, coral,
/// mint and sky on warm paper (deep indigo at night); Fredoka headings over
/// Nunito body text; chunky buttons that sit on a solid shadow; a dark
/// floating pill for the bottom nav.
class Happy {
  Happy._();

  // Accents (same in light and dark).
  static const sun = Color(0xFFFFD23F);
  static const sunShadow = Color(0xFFD9A400);
  static const coral = Color(0xFFFF5D73);
  static const coralShadow = Color(0xFFC93A4F);
  static const mint = Color(0xFF2EC4A0);
  static const sky = Color(0xFF3FA9F5);
  static const ink = Color(0xFF1F1A3D); // dark text on bright fills

  static bool _dark(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;

  static Color bg(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF15122A) : const Color(0xFFFFF7E6);
  static Color card(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF221E3E) : Colors.white;
  static Color text(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFF6F3FF) : ink;
  static Color muted(Brightness b) =>
      b == Brightness.dark ? const Color(0xFFABA5CB) : const Color(0xFF6B6585);
  static Color line(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF38325E) : const Color(0xFFF1E6CF);
  static Color soft(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF2D2852) : const Color(0xFFFFF0CC);
  static Color cardShadow(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF0B0918) : const Color(0xFFF0DFBF);
  static Color navBg(Brightness b) =>
      b == Brightness.dark ? const Color(0xFF2E2858) : ink;

  static Color navBgOf(BuildContext c) =>
      navBg(_dark(c) ? Brightness.dark : Brightness.light);
}

/// The "sticker" solid shadow under chunky buttons, tiles and the FAB.
List<BoxShadow> happyDrop(Color color, {double dy = 4}) =>
    [BoxShadow(color: color, offset: Offset(0, dy), blurRadius: 0)];

ThemeData buildHappyTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = Happy.bg(b),
      card = Happy.card(b),
      text = Happy.text(b),
      muted = Happy.muted(b),
      line = Happy.line(b),
      soft = Happy.soft(b);
  // Coral carries text-on-paper accents (links, switches, rings) since
  // yellow text on cream isn't readable; yellow fills buttons and selections.
  final primary = dark ? const Color(0xFFFF7A8C) : const Color(0xFFE8455D);

  final scheme = ColorScheme(
    brightness: b,
    primary: primary,
    onPrimary: Colors.white,
    primaryContainer: Happy.sun,
    onPrimaryContainer: Happy.ink,
    secondary: Happy.mint,
    onSecondary: Happy.ink,
    secondaryContainer: soft,
    onSecondaryContainer: text,
    tertiary: Happy.sky,
    onTertiary: Colors.white,
    tertiaryContainer: dark ? const Color(0xFF1E3A5C) : const Color(0xFFD8EEFF),
    onTertiaryContainer: text,
    error: dark ? const Color(0xFFFF8A9A) : const Color(0xFFD6334B),
    onError: Colors.white,
    errorContainer: dark ? const Color(0xFF5C1F2B) : const Color(0xFFFFDCE1),
    onErrorContainer: text,
    surface: card,
    onSurface: text,
    onSurfaceVariant: muted,
    surfaceContainerLowest: dark ? const Color(0xFF1B1735) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF221E3E) : const Color(0xFFFFFBF2),
    surfaceContainer: dark ? const Color(0xFF27224A) : const Color(0xFFFFF5E0),
    surfaceContainerHigh: soft,
    surfaceContainerHighest: dark ? const Color(0xFF332D5C) : const Color(0xFFFBE8C2),
    outline: dark ? const Color(0xFF5A5390) : const Color(0xFFD9C9A6),
    outlineVariant: line,
    shadow: Colors.black,
    scrim: const Color(0x80141028),
    inverseSurface: Happy.navBg(b),
    onInverseSurface: Colors.white,
    inversePrimary: Happy.sun,
    surfaceTint: Colors.transparent,
  );

  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'Nunito',
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
  );
  TextStyle? fred(TextStyle? s, [FontWeight w = FontWeight.w600]) =>
      s?.copyWith(fontFamily: 'Fredoka', fontWeight: w, height: 1.15);
  final t = base.textTheme;
  final textTheme = t
      .copyWith(
        displayLarge: fred(t.displayLarge),
        displayMedium: fred(t.displayMedium),
        displaySmall: fred(t.displaySmall),
        headlineLarge: fred(t.headlineLarge),
        headlineMedium: fred(t.headlineMedium),
        headlineSmall: fred(t.headlineSmall),
        titleLarge: fred(t.titleLarge),
        titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w800),
        bodySmall: t.bodySmall?.copyWith(fontWeight: FontWeight.w600),
      )
      .apply(bodyColor: text, displayColor: text);

  // Chunky "press me" button: fill + solid shadow that flattens on press.
  ButtonStyle chunky(Color fill, Color shadow, Color fg) => ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? muted : fg),
        overlayColor: WidgetStatePropertyAll(fg.withValues(alpha: 0.08)),
        elevation: const WidgetStatePropertyAll(0),
        minimumSize: const WidgetStatePropertyAll(Size(64, 46)),
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 10)),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        textStyle: const WidgetStatePropertyAll(TextStyle(
            fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 15)),
        backgroundBuilder: (context, states, child) {
          final off = states.contains(WidgetState.disabled);
          final down = states.contains(WidgetState.pressed);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            transform: Matrix4.translationValues(0, down ? 3 : 0, 0),
            decoration: BoxDecoration(
              color: off ? soft : fill,
              borderRadius: BorderRadius.circular(16),
              boxShadow: off ? null : happyDrop(shadow, dy: down ? 1 : 4),
            ),
            child: child,
          );
        },
      );

  final radius16 = BorderRadius.circular(16);
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: line, width: 2),
  );

  return base.copyWith(
    textTheme: textTheme,
    cardTheme: CardThemeData(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: line, width: 1.5),
      ),
      margin: EdgeInsets.zero,
    ),
    // App bars sit on the coral gradient (see gradient_decor.dart), white
    // text on top, with the bottom corners rounded like a sticker header.
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      backgroundColor: Colors.transparent,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: TextStyle(
        fontFamily: 'Fredoka',
        color: Colors.white,
        fontSize: 25,
        fontWeight: FontWeight.w600,
      ),
      iconTheme: IconThemeData(color: Colors.white),
      actionsIconTheme: IconThemeData(color: Colors.white),
    ),
    // Dark floating pill (painted in HomeScreen); yellow marks the current tab.
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      indicatorColor: Happy.sun,
      indicatorShape: RoundedRectangleBorder(borderRadius: radius16),
      elevation: 0,
      height: 64,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'Nunito',
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: s.contains(WidgetState.selected)
              ? Happy.sun
              : const Color(0xFFD4CEF2),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 22,
          color: s.contains(WidgetState.selected)
              ? Happy.ink
              : const Color(0xFFD4CEF2),
        ),
      ),
    ),
    // Sub-tabs: a yellow pill behind the selected one, like a segmented control.
    tabBarTheme: TabBarThemeData(
      labelColor: Happy.ink,
      unselectedLabelColor: Colors.white,
      indicator: const _PillIndicator(Happy.sun),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      splashBorderRadius: BorderRadius.circular(14),
      overlayColor: WidgetStateProperty.all(Colors.white24),
      labelStyle: const TextStyle(
          fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 14),
      unselectedLabelStyle: const TextStyle(
          fontFamily: 'Nunito', fontWeight: FontWeight.w800, fontSize: 14),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: card,
      selectedColor: Happy.sun,
      disabledColor: soft,
      showCheckmark: false,
      labelStyle: TextStyle(
          fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: text),
      secondaryLabelStyle: const TextStyle(
          fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: Happy.ink),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      shape: StadiumBorder(side: BorderSide(color: line, width: 2)),
      side: BorderSide(color: line, width: 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
        style: chunky(Happy.sun, Happy.sunShadow, Happy.ink)),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: chunky(Happy.coral, Happy.coralShadow, Colors.white)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: text,
        backgroundColor: card,
        minimumSize: const Size(64, 46),
        side: BorderSide(color: line, width: 2),
        shape: RoundedRectangleBorder(borderRadius: radius16),
        textStyle: const TextStyle(
            fontFamily: 'Nunito', fontWeight: FontWeight.w900, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle:
            const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w900),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Happy.coral,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(21)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Colors.white : muted),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Happy.mint : soft),
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Happy.mint : line),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Happy.mint : null),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: primary,
      linearTrackColor: soft,
      circularTrackColor: soft,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Happy.navBg(b),
      contentTextStyle: const TextStyle(
          fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: Colors.white),
      actionTextColor: Happy.sun,
      shape: RoundedRectangleBorder(borderRadius: radius16),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: line,
      dragHandleSize: const Size(48, 5),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: TextStyle(
          fontFamily: 'Fredoka',
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: text),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: card,
      labelStyle: TextStyle(color: muted, fontWeight: FontWeight.w700),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
          borderSide: const BorderSide(color: Happy.sun, width: 2)),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      iconColor: muted,
      titleTextStyle: TextStyle(
          fontFamily: 'Nunito',
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: text),
    ),
    dividerTheme: DividerThemeData(color: line, thickness: 1.5),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: radius16, side: BorderSide(color: line, width: 1.5)),
    ),
  );
}

/// Tab indicator: a rounded pill inset a little inside the tab.
class _PillIndicator extends Decoration {
  final Color color;
  const _PillIndicator(this.color);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _PillPainter(color);
}

class _PillPainter extends BoxPainter {
  final Color color;
  _PillPainter(this.color);

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration cfg) {
    final size = cfg.size;
    if (size == null) return;
    final r = (offset & size).deflate(5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(14)),
      Paint()..color = color,
    );
  }
}
