import 'package:flutter/material.dart';

import 'activity_repository.dart';

/// A ready-made set of tracker columns the user can add in one tap.
class TrackerTemplate {
  final String name;
  final IconData icon;
  final List<TemplateColumn> columns;
  const TrackerTemplate(this.name, this.icon, this.columns);

  Future<void> applyTo(ActivityRepository repo) async {
    for (final c in columns) {
      await repo.addColumn(c.name, type: c.type);
    }
  }
}

class TemplateColumn {
  final String name;
  final ActivityColumnType type;
  const TemplateColumn(this.name, [this.type = ActivityColumnType.text]);
}

const kTrackerTemplates = <TrackerTemplate>[
  TrackerTemplate('Fitness', Icons.fitness_center, [
    TemplateColumn('Worked out?', ActivityColumnType.yesNo),
    TemplateColumn('Steps'),
    TemplateColumn('Weight'),
    TemplateColumn('Sleep (hrs)'),
  ]),
  TrackerTemplate('Study', Icons.menu_book_outlined, [
    TemplateColumn('Studied?', ActivityColumnType.yesNo),
    TemplateColumn('Hours'),
    TemplateColumn('Topic'),
  ]),
  TrackerTemplate('Mood', Icons.sentiment_satisfied_outlined, [
    TemplateColumn('Mood (1-5)'),
    TemplateColumn('Slept well?', ActivityColumnType.yesNo),
    TemplateColumn('Grateful for'),
  ]),
  TrackerTemplate('Health', Icons.favorite_border, [
    TemplateColumn('Meds taken?', ActivityColumnType.yesNo),
    TemplateColumn('Water (glasses)'),
    TemplateColumn('Symptoms'),
  ]),
];
