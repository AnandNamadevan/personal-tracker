import 'package:flutter/material.dart';

import '../services/app_theme.dart';
import '../services/happy_theme.dart';
import '../services/settings_repository.dart';

/// The current theme's gradient. Central helper so every "grand" surface
/// (app bar, bottom bar, FAB, hero tiles) pulls from one place.
LinearGradient currentAppGradient({
  AlignmentGeometry begin = Alignment.topLeft,
  AlignmentGeometry end = Alignment.bottomRight,
}) {
  final settings = SettingsRepository.instance;
  final theme = settings.appTheme;
  final seed =
      theme == AppTheme.custom ? settings.customThemeColor : theme.seed;
  return appGradient(theme, seed, begin: begin, end: end);
}

/// Whether the "Happy Hub" sticker look is active.
bool get isHappyTheme => SettingsRepository.instance.appTheme == AppTheme.happy;

/// Rebuilds [builder] whenever the theme / custom colour changes. Needed
/// because these widgets are often placed as `const`, or in a subtree (a
/// pushed route, a per-tab view) that doesn't rebuild on its own when a
/// setting changes.
class GradientListener extends StatelessWidget {
  final WidgetBuilder builder;
  const GradientListener({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: SettingsRepository.instance.listenable(),
      builder: (context, _, __) => builder(context),
    );
  }
}

/// Paints the theme gradient behind [child], repainting live when the theme
/// or custom colour changes.
class GradientBox extends StatelessWidget {
  final Widget child;
  final AlignmentGeometry begin;
  final AlignmentGeometry end;

  const GradientBox({
    super.key,
    required this.child,
    this.begin = Alignment.topLeft,
    this.end = Alignment.bottomRight,
  });

  @override
  Widget build(BuildContext context) {
    return GradientListener(
      builder: (context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: currentAppGradient(begin: begin, end: end),
        ),
        child: child,
      ),
    );
  }
}

/// Paints the theme gradient. Drop into an [AppBar]'s `flexibleSpace` — the
/// bar itself stays transparent via the global `AppBarTheme`.
class AppBarGradient extends StatelessWidget {
  const AppBarGradient({super.key});

  @override
  Widget build(BuildContext context) {
    // SizedBox.expand: a bare DecoratedBox with no child collapses to zero
    // size inside an AppBar's flexibleSpace, so the gradient never shows.
    return GradientListener(
      builder: (context) {
        final fill = SizedBox.expand(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: currentAppGradient()),
          ),
        );
        // Happy Hub: a sticker-style header with rounded bottom corners.
        return isHappyTheme
            ? ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(bottom: Radius.circular(26)),
                child: fill,
              )
            : fill;
      },
    );
  }
}

/// A [FloatingActionButton.extended] filled with the theme gradient.
class GradientFab extends StatelessWidget {
  final VoidCallback onPressed;
  final IconData icon;
  final String label;
  final String? heroTag;

  const GradientFab({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    return GradientListener(
      builder: (context) {
        final gradient = currentAppGradient();
        if (isHappyTheme) {
          // Chunky coral button sitting on a solid shadow.
          return DecoratedBox(
            decoration: BoxDecoration(
              color: Happy.coral,
              borderRadius: BorderRadius.circular(21),
              boxShadow: happyDrop(Happy.coralShadow, dy: 6),
            ),
            child: FloatingActionButton.extended(
              heroTag: heroTag,
              onPressed: onPressed,
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              elevation: 0,
              highlightElevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(21)),
              icon: Icon(icon),
              label: Text(label,
                  style: const TextStyle(
                      fontFamily: 'Nunito',
                      fontWeight: FontWeight.w900,
                      fontSize: 16)),
            ),
          );
        }
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: gradient.colors.last.withValues(alpha: 0.45),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: FloatingActionButton.extended(
            heroTag: heroTag,
            onPressed: onPressed,
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            elevation: 0,
            highlightElevation: 0,
            icon: Icon(icon),
            label: Text(label,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        );
      },
    );
  }
}

/// A rounded box painted with the theme gradient — for hero/summary tiles.
class GradientCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  const GradientCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 22,
  });

  @override
  Widget build(BuildContext context) {
    return GradientListener(
      builder: (context) {
        final gradient = currentAppGradient();
        return Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(radius),
            boxShadow: isHappyTheme
                ? happyDrop(Colors.black.withValues(alpha: 0.16), dy: 5)
                : [
                    BoxShadow(
                      color: gradient.colors.last.withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
          ),
          child: child,
        );
      },
    );
  }
}
