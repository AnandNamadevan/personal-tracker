import 'package:flutter/material.dart';

/// A user-selectable colour theme. [playful] themes turn up the colour
/// saturation and sprinkle emoji into screen titles and list headers.
enum AppTheme {
  teal('Classic', '🌊', Color(0xFF008080), false),
  playful('Playful', '🎉', Color(0xFFFF2D95), true),
  sunset('Sunset', '🌅', Color(0xFFFF6B35), false),
  grape('Grape', '🍇', Color(0xFF7C4DFF), false),
  forest('Forest', '🌿', Color(0xFF2E9E5B), false),
  ocean('Ocean', '🐬', Color(0xFF1E88E5), false),
  bubblegum('Bubblegum', '🍬', Color(0xFFEC4899), true),
  midnight('Midnight', '🌙', Color(0xFF5C6BC0), false),
  // Candy-coloured sticker look (see services/happy_theme.dart).
  happy('Happy Hub', '🌞', Color(0xFFFFD23F), true),
  // The seed here is only a fallback; the real colour is the user's choice
  // in SettingsRepository.customThemeColor.
  custom('Custom', '🎨', Color(0xFF6750A4), false);

  const AppTheme(this.label, this.emoji, this.seed, this.isPlayful);

  final String label;
  final String emoji;
  final Color seed;
  final bool isPlayful;

  static AppTheme fromName(String? name) => AppTheme.values.firstWhere(
        (t) => t.name == name,
        orElse: () => AppTheme.teal,
      );
}

/// Deep → mid → bright colour stops for the bold "grand" gradient used on
/// app bars, the bottom bar, the FAB, section-header accents and hero tiles.
/// [custom] themes derive their stops from the user's chosen colour.
List<Color> appGradientColors(AppTheme theme, Color seed) {
  switch (theme) {
    case AppTheme.teal:
      return const [Color(0xFF0D5C55), Color(0xFF0E9C8E), Color(0xFF37D1A6)];
    case AppTheme.playful:
      return const [Color(0xFFF4247C), Color(0xFFFF5CA8), Color(0xFFFF9E53)];
    case AppTheme.sunset:
      return const [Color(0xFFE63A1E), Color(0xFFFF6B35), Color(0xFFFFB25E)];
    case AppTheme.grape:
      return const [Color(0xFF4C1D95), Color(0xFF7C3AED), Color(0xFFB07CFF)];
    case AppTheme.forest:
      return const [Color(0xFF12572B), Color(0xFF1E9E52), Color(0xFF60D080)];
    case AppTheme.ocean:
      return const [Color(0xFF14367C), Color(0xFF1E7FE0), Color(0xFF57C6F5)];
    case AppTheme.bubblegum:
      return const [Color(0xFFC81E76), Color(0xFFF25FA6), Color(0xFFC98BF0)];
    case AppTheme.midnight:
      return const [Color(0xFF1B2440), Color(0xFF3B3F9E), Color(0xFF6C74F0)];
    case AppTheme.happy:
      return const [Color(0xFFE8455D), Color(0xFFFF5D73), Color(0xFFFF8A3D)];
    case AppTheme.custom:
      final hsl = HSLColor.fromColor(seed);
      return [
        hsl
            .withLightness((hsl.lightness - 0.22).clamp(0.12, 0.45))
            .withSaturation((hsl.saturation + 0.05).clamp(0.0, 1.0))
            .toColor(),
        seed,
        hsl
            .withLightness((hsl.lightness + 0.16).clamp(0.55, 0.82))
            .withSaturation((hsl.saturation + 0.08).clamp(0.0, 1.0))
            .toColor(),
      ];
  }
}

/// The theme gradient as a ready-to-use [LinearGradient].
LinearGradient appGradient(
  AppTheme theme,
  Color seed, {
  AlignmentGeometry begin = Alignment.topLeft,
  AlignmentGeometry end = Alignment.bottomRight,
}) =>
    LinearGradient(
      begin: begin,
      end: end,
      colors: appGradientColors(theme, seed),
    );

/// Emoji shown before a reminder-list section header on a playful theme.
const Map<String, String> kPlayfulHeaderEmoji = {
  'Overdue': '🔥',
  'Today': '☀️',
  'Tomorrow': '🌤️',
  'This week': '📆',
  'Later': '🗓️',
};
