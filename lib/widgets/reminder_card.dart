import 'package:flutter/material.dart';

import '../models/reminder.dart';
import '../services/reminder_categories.dart';
import '../services/settings_repository.dart';

const List<String> _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const List<String> _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String _ordinal(int n) {
  if (n >= 11 && n <= 13) return '${n}th';
  switch (n % 10) {
    case 1:
      return '${n}st';
    case 2:
      return '${n}nd';
    case 3:
      return '${n}rd';
    default:
      return '${n}th';
  }
}

String formatTimeOfDay(DateTime dt, {bool use24h = false}) {
  final minute = dt.minute.toString().padLeft(2, '0');
  if (use24h) return '${dt.hour.toString().padLeft(2, '0')}:$minute';
  final time = TimeOfDay.fromDateTime(dt);
  final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
  final period = time.period == DayPeriod.am ? 'AM' : 'PM';
  return '$hour:$minute $period';
}

class ReminderCard extends StatelessWidget {
  final Reminder reminder;
  final ValueChanged<bool> onActiveChanged;
  final VoidCallback onDelete;
  final VoidCallback? onEdit;
  final VoidCallback? onReschedule;
  final VoidCallback? onDuplicate;
  final VoidCallback? onPauseUntil;
  final VoidCallback? onResumeNow;
  final VoidCallback? onSkipNext;
  final VoidCallback? onPostpone;

  const ReminderCard({
    super.key,
    required this.reminder,
    required this.onActiveChanged,
    required this.onDelete,
    this.onEdit,
    this.onReschedule,
    this.onDuplicate,
    this.onPauseUntil,
    this.onResumeNow,
    this.onSkipNext,
    this.onPostpone,
  });

  String _scheduleLine(bool use24h) {
    final timeStr = formatTimeOfDay(reminder.dateTime, use24h: use24h);
    final base = switch (reminder.type) {
      ReminderType.weekly =>
        'Every ${_weekdayNames[(reminder.weekday ?? 1) - 1]} · $timeStr',
      ReminderType.daily => 'Every day · $timeStr',
      ReminderType.birthday =>
        '${reminder.dateTime.day} ${_monthNames[reminder.dateTime.month - 1]} · $timeStr',
      ReminderType.monthly =>
        'Monthly on the ${_ordinal(reminder.dateTime.day)} · $timeStr',
      ReminderType.everyNDays => 'Every ${switch (reminder.intervalDays ?? 1) {
          7 => 'week',
          14 => '2 weeks',
          final n => '$n days',
        }} · $timeStr',
      ReminderType.interval =>
        '${reminder.repeatCount ?? 1}×/day · every ${switch (reminder.intervalMinutes ?? 60) {
          final g when g < 60 => '$g min',
          60 => 'hour',
          final g when g % 60 == 0 => '${g ~/ 60} hrs',
          final g => '${g ~/ 60}h ${g % 60}m',
        }} from $timeStr',
      ReminderType.once =>
        '${reminder.dateTime.day} ${_monthNames[reminder.dateTime.month - 1]} ${reminder.dateTime.year} · $timeStr',
    };
    final until = reminder.repeatUntil;
    if (until == null) return base;
    return '$base · until ${until.day} ${_monthNames[until.month - 1]} ${until.year}';
  }

  /// A short "when next" hint shown as a chip, e.g. "in 3h", "Tomorrow",
  /// "Overdue", "Paused". Null when it adds nothing (inactive reminders).
  String? _relativeHint() {
    if (!reminder.active) return null;
    final now = DateTime.now();
    if (reminder.isPaused(now)) return 'Paused';
    final next = reminder.nextOccurrence(now);
    if (next == null) return 'Overdue';
    final diff = next.difference(now);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return 'in ${diff.inMinutes}m';
    if (diff.inHours < 24 && next.day == now.day) return 'in ${diff.inHours}h';
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    if (next.year == tomorrow.year &&
        next.month == tomorrow.month &&
        next.day == tomorrow.day) {
      return 'Tomorrow';
    }
    if (diff.inDays < 7) return 'in ${diff.inDays}d';
    if (diff.inDays < 365) return 'in ${(diff.inDays / 7).round()}w';
    return 'in ${(diff.inDays / 365).round()}y';
  }

  IconData _iconFor(ReminderType type) {
    switch (type) {
      case ReminderType.once:
        return Icons.event_outlined;
      case ReminderType.weekly:
        return Icons.repeat;
      case ReminderType.daily:
        return Icons.today_outlined;
      case ReminderType.monthly:
        return Icons.calendar_month_outlined;
      case ReminderType.everyNDays:
        return Icons.autorenew;
      case ReminderType.interval:
        return Icons.local_drink_outlined;
      case ReminderType.birthday:
        return Icons.cake_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = _relativeHint();
    final overdue = hint == 'Overdue';
    final paused = hint == 'Paused';
    final dim = !reminder.active;
    final catColor = reminder.category == null
        ? null
        : categoryColor(reminder.category, scheme);
    final accent = catColor ?? reminderTypeColor(reminder.type);
    final use24h = SettingsRepository.instance.clock24h ??
        MediaQuery.of(context).alwaysUse24HourFormat;
    final schedule = _scheduleLine(use24h);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Dismissible(
        key: ValueKey(reminder.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
        ),
        onDismissed: (_) => onDelete(),
        child: Card(
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: dim ? scheme.outlineVariant : accent,
                  width: 4,
                ),
              ),
            ),
            child: InkWell(
              onTap: onEdit,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: overdue
                          ? scheme.errorContainer
                          : accent.withValues(alpha: 0.20),
                      foregroundColor:
                          overdue ? scheme.onErrorContainer : accent,
                      child: Icon(_iconFor(reminder.type), size: 20),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            reminder.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  decoration:
                                      dim ? TextDecoration.lineThrough : null,
                                  color:
                                      dim ? Theme.of(context).hintColor : null,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              if (catColor != null) ...[
                                Container(
                                  width: 8,
                                  height: 8,
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    color: catColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                              Flexible(
                                child: Text(
                                  catColor != null
                                      ? '${reminder.category} · $schedule'
                                      : schedule,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                          color: Theme.of(context).hintColor),
                                ),
                              ),
                              if (reminder.note != null &&
                                  reminder.note!.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.notes,
                                    size: 14,
                                    color: Theme.of(context).hintColor),
                              ],
                              if (reminder.voicePath != null) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  reminder.isAlarm
                                      ? Icons.mic
                                      : Icons.mic_off_outlined,
                                  size: 14,
                                  color: Theme.of(context).hintColor,
                                ),
                              ],
                              if (hint != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: overdue
                                        ? scheme.errorContainer
                                        : paused
                                            ? scheme.tertiaryContainer
                                            : scheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    hint,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: overdue
                                              ? scheme.onErrorContainer
                                              : paused
                                                  ? scheme.onTertiaryContainer
                                                  : scheme.onPrimaryContainer,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          label: reminder.active
                              ? 'Turn off "${reminder.title}"'
                              : 'Turn on "${reminder.title}"',
                          child: Switch(
                            value: reminder.active,
                            onChanged: onActiveChanged,
                          ),
                        ),
                        SizedBox(
                          height: 28,
                          child: PopupMenuButton<String>(
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.more_horiz, size: 20),
                            tooltip: 'More',
                            onSelected: (v) {
                              if (v == 'edit') onEdit?.call();
                              if (v == 'reschedule') onReschedule?.call();
                              if (v == 'duplicate') onDuplicate?.call();
                              if (v == 'postpone') onPostpone?.call();
                              if (v == 'skip') onSkipNext?.call();
                              if (v == 'pause') onPauseUntil?.call();
                              if (v == 'resume') onResumeNow?.call();
                              if (v == 'delete') onDelete();
                            },
                            itemBuilder: (context) => [
                              if (onEdit != null)
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.edit_outlined),
                                    title: Text('Edit'),
                                  ),
                                ),
                              if (onReschedule != null)
                                const PopupMenuItem(
                                  value: 'reschedule',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.schedule_outlined),
                                    title: Text('Reschedule…'),
                                  ),
                                ),
                              if (onPostpone != null)
                                const PopupMenuItem(
                                  value: 'postpone',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.update_outlined),
                                    title: Text('Postpone 1 day'),
                                  ),
                                ),
                              if (onSkipNext != null)
                                const PopupMenuItem(
                                  value: 'skip',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.skip_next_outlined),
                                    title: Text('Skip next'),
                                  ),
                                ),
                              if (onResumeNow != null)
                                const PopupMenuItem(
                                  value: 'resume',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.play_circle_outline),
                                    title: Text('Resume now'),
                                  ),
                                )
                              else if (onPauseUntil != null)
                                const PopupMenuItem(
                                  value: 'pause',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.pause_circle_outlined),
                                    title: Text('Pause until…'),
                                  ),
                                ),
                              if (onDuplicate != null)
                                const PopupMenuItem(
                                  value: 'duplicate',
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(Icons.copy_outlined),
                                    title: Text('Duplicate'),
                                  ),
                                ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.delete_outline),
                                  title: Text('Delete'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
