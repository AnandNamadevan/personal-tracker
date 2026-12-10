/// A section or tab the user can switch on/off in Settings → Control panel.
/// Everything is on by default; hiding is stored in [SettingsRepository] as a
/// list of disabled keys.
class AppFeature {
  final String key;
  final String label;
  final String description;
  const AppFeature(this.key, this.label, this.description);
}

/// Bottom-nav sections that can be hidden. Reminders is always shown.
const List<AppFeature> kSectionFeatures = [
  AppFeature('sec.tracker', 'Activity Tracker',
      'Daily habit / number tracker with Week, Month and Year views'),
  AppFeature('sec.birthdays', 'Birthdays', 'Yearly birthday reminders'),
  AppFeature('sec.expense', 'Manage Expense',
      'Weekly spending table, budget, insights and pending amounts'),
  AppFeature('sec.earning', 'Manage Earning',
      'Weekly earning table with Week, Month and Year views'),
  AppFeature('sec.wellbeing', '10·10·10',
      'Ten desires, ten gratitudes, ten things you love to do'),
  AppFeature(
      'sec.bike', 'Bike', 'Motorbike maintenance & document tracker'),
  AppFeature('sec.motivation', 'Motivation',
      'A swipeable deck of your own uplifting lines, plus a countdown to year end'),
];

/// Reminder sub-tabs that can be hidden. Agenda and One-time always stay.
const List<AppFeature> kReminderTabFeatures = [
  AppFeature('tab.weekly', 'Weekly', 'Reminders that repeat every week'),
  AppFeature('tab.daily', 'Daily', 'Reminders that repeat every day'),
  AppFeature('tab.monthly', 'Monthly', 'Reminders on a day of the month'),
  AppFeature('tab.repeating', 'Repeating', '“Every N days” reminders'),
  AppFeature('tab.interval', 'Interval', 'Several times a day at a set gap'),
  AppFeature('tab.note', 'Note', 'Plain notes that never alert you'),
  AppFeature('tab.yoga', 'Yoga',
      'Interval bell that rings every few seconds while you hold poses'),
];
