import 'package:home_widget/home_widget.dart';

import 'motivation_repository.dart';

/// Pushes a quote of the day to the Android home-screen widget. The "days
/// left in year" card itself is computed natively in
/// MotivationWidgetProvider.kt, not here — that way it recalculates
/// correctly on Android's own periodic widget refresh even on a day the app
/// never gets opened, instead of staying stuck at a value baked in by Dart
/// the last time it ran.
class MotivationWidgetService {
  MotivationWidgetService._();

  static const _provider = 'MotivationWidgetProvider';

  static Future<void> refresh() async {
    try {
      final slides = MotivationRepository.instance.slides;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      final String body;
      if (slides.isEmpty) {
        body = 'Add a slide in Motivation to see it here';
      } else {
        final dayOfYear = today.difference(DateTime(now.year, 1, 1)).inDays;
        final slide = slides[dayOfYear % slides.length];
        body = slide.text.trim().isEmpty
            ? 'Open Motivation to view today\'s photo slide'
            : slide.text;
      }

      await HomeWidget.saveWidgetData<String>('motivation_body', body);
      await HomeWidget.updateWidget(name: _provider, androidName: _provider);
    } catch (_) {
      // No widget placed / plugin unavailable — ignore.
    }
  }
}
