import 'package:flutter/material.dart';

import '../models/reminder.dart';
import '../services/reminder_categories.dart';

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

String formatTimeOfDay(DateTime dt) {
  final time = TimeOfDay.fromDateTime(dt);
  final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
  final minute = time.minute.toString().padLeft(2, '0');
  final period = time.period == DayPeriod.am ? 'AM' : 'PM';
  return '$hour:$minute $period';
}

class ReminderCard extends StatelessWidget {
  final Reminder reminder;
  final ValueChanged<bool> onActiveChanged;
  final VoidCallback onDelete;
  final VoidCallback? onEdit;
  final VoidCallback? onReschedule;

  const ReminderCard({
    super.key,
    required this.reminder,
    required this.onActiveChanged,
    required this.onDelete,
    this.onEdit,
    this.onReschedule,
  });

  String get _schedule {
    final timeStr = formatTimeOfDay(reminder.dateTime);
    switch (reminder.type) {
      case ReminderType.weekly:
        final day = _weekdayNames[(reminder.weekday ?? 1) - 1];
        return 'Every $day · $timeStr';
      case ReminderType.daily:
        return 'Every day · $timeStr';
      case ReminderType.birthday:
        final d = reminder.dateTime;
        return '${d.day} ${_monthNames[d.month - 1]} · $timeStr';
      case ReminderType.monthly:
        return 'Monthly on the ${_ordinal(reminder.dateTime.day)} · $timeStr';
      case ReminderType.everyNDays:
        final n = reminder.intervalDays ?? 1;
        final every = n == 7
            ? 'week'
            : n == 14
                ? '2 weeks'
                : '$n days';
        return 'Every $every · $timeStr';
      case ReminderType.once:
        final d = reminder.dateTime;
        return '${d.day} ${_monthNames[d.month - 1]} ${d.year} · $timeStr';
    }
  }

  /// A short "when next" hint shown as a chip, e.g. "in 3h", "Tomorrow",
  /// "Overdue". Null when it adds nothing (inactive reminders).
  String? _relativeHint() {
    if (!reminder.active) return null;
    final now = DateTime.now();
    final next = _nextOccurrence(now);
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

  DateTime? _nextOccurrence(DateTime now) {
    final h = reminder.dateTime.hour, m = reminder.dateTime.minute;
    switch (reminder.type) {
      case ReminderType.once:
        return reminder.dateTime.isAfter(now) ? reminder.dateTime : null;
      case ReminderType.everyNDays:
        var d = reminder.dateTime;
        final step = Duration(days: reminder.intervalDays ?? 1);
        while (!d.isAfter(now)) {
          d = d.add(step);
        }
        return d;
      case ReminderType.daily:
        var d = DateTime(now.year, now.month, now.day, h, m);
        if (!d.isAfter(now)) d = d.add(const Duration(days: 1));
        return d;
      case ReminderType.weekly:
        var d = DateTime(now.year, now.month, now.day, h, m);
        while (d.weekday != (reminder.weekday ?? 1) || !d.isAfter(now)) {
          d = d.add(const Duration(days: 1));
        }
        return d;
      case ReminderType.birthday:
        final bd = reminder.dateTime;
        var d = DateTime(now.year, bd.month, bd.day, h, m);
        if (!d.isAfter(now)) d = DateTime(now.year + 1, bd.month, bd.day, h, m);
        return d;
      case ReminderType.monthly:
        final targetDay = reminder.dateTime.day;
        int clamp(int year, int month) {
          final last = DateTime(year, month + 1, 0).day;
          return targetDay > last ? last : targetDay;
        }

        var d = DateTime(now.year, now.month, clamp(now.year, now.month), h, m);
        if (!d.isAfter(now)) {
          final nm = now.month == 12 ? 1 : now.month + 1;
          final ny = now.month == 12 ? now.year + 1 : now.year;
          d = DateTime(ny, nm, clamp(ny, nm), h, m);
        }
        return d;
    }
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
      case ReminderType.birthday:
        return Icons.cake_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = _relativeHint();
    final overdue = hint == 'Overdue';
    final dim = !reminder.active;
    final catColor = reminder.category == null
        ? null
        : categoryColor(reminder.category, scheme);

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
          child: InkWell(
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: overdue
                        ? scheme.errorContainer
                        : catColor != null
                            ? catColor.withValues(alpha: 0.22)
                            : scheme.secondaryContainer,
                    foregroundColor: overdue
                        ? scheme.onErrorContainer
                        : catColor != null
                            ? Color.alphaBlend(
                                catColor.withValues(alpha: 0.9),
                                scheme.onSurface)
                            : scheme.onSecondaryContainer,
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
                                decoration: dim
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: dim ? Theme.of(context).hintColor : null,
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
                                    ? '${reminder.category} · $_schedule'
                                    : _schedule,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: Theme.of(context).hintColor),
                              ),
                            ),
                            if (hint != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: overdue
                                      ? scheme.errorContainer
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
                      Switch(
                        value: reminder.active,
                        onChanged: onActiveChanged,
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
    );
  }
}
