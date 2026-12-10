import 'package:flutter/material.dart';

import 'gradient_decor.dart';

/// "N days left in <year>" gradient card — shown on the Motivation screen,
/// and also rendered standalone (via home_widget's renderFlutterWidget) for
/// the Motivation home-screen widget, so both show the exact same design.
class YearCountdownCard extends StatelessWidget {
  const YearCountdownCard({super.key});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yearStart = DateTime(now.year, 1, 1);
    final yearEnd = DateTime(now.year, 12, 31);
    final daysLeft = yearEnd.difference(today).inDays + 1;
    final totalDays = yearEnd.difference(yearStart).inDays + 1;
    final elapsed = today.difference(yearStart).inDays + 1;
    final progress = (elapsed / totalDays).clamp(0.0, 1.0);
    return GradientCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hourglass_bottom, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  daysLeft <= 1
                      ? 'Last day of ${now.year}!'
                      : '$daysLeft days left in ${now.year}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          const Text('Make them count',
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.22),
              valueColor: const AlwaysStoppedAnimation(Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
