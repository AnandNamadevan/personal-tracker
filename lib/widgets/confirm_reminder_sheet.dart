import 'package:flutter/material.dart';

import '../models/reminder.dart';
import '../services/nlp_parser.dart';
import '../services/reminder_categories.dart';

class ConfirmedReminderData {
  final String title;
  final DateTime dateTime;
  final int? weekday;
  final bool isAlarm;
  final String? category;
  final int? intervalDays;

  ConfirmedReminderData({
    required this.title,
    required this.dateTime,
    this.weekday,
    this.isAlarm = true,
    this.category,
    this.intervalDays,
  });
}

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
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Bottom sheet that shows what was understood from the typed text and lets
/// the user fix the title/date/time/weekday before it is actually saved.
/// Also reused for editing an existing reminder ([isEdit] / [initialIsAlarm]).
Future<ConfirmedReminderData?> showConfirmReminderSheet({
  required BuildContext context,
  required ReminderType type,
  required ParsedReminder parsed,
  bool isEdit = false,
  bool initialIsAlarm = true,
  String? initialCategory,
  int? initialIntervalDays,
}) {
  return showModalBottomSheet<ConfirmedReminderData>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _ConfirmReminderSheet(
      type: type,
      parsed: parsed,
      isEdit: isEdit,
      initialIsAlarm: initialIsAlarm,
      initialCategory: initialCategory,
      initialIntervalDays: initialIntervalDays,
    ),
  );
}

class _ConfirmReminderSheet extends StatefulWidget {
  final ReminderType type;
  final ParsedReminder parsed;
  final bool isEdit;
  final bool initialIsAlarm;
  final String? initialCategory;
  final int? initialIntervalDays;

  const _ConfirmReminderSheet({
    required this.type,
    required this.parsed,
    required this.isEdit,
    required this.initialIsAlarm,
    this.initialCategory,
    this.initialIntervalDays,
  });

  @override
  State<_ConfirmReminderSheet> createState() => _ConfirmReminderSheetState();
}

class _ConfirmReminderSheetState extends State<_ConfirmReminderSheet> {
  late TextEditingController _titleController;
  late DateTime _date;
  late TimeOfDay _time;
  late int _weekday;
  late int _dayOfMonth;
  late int _intervalDays;
  late bool _isAlarm;
  String? _category;

  static const _intervalChoices = [2, 3, 4, 5, 7, 10, 14, 21, 30];

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.parsed.title);
    _date = widget.parsed.dateTime;
    _time = TimeOfDay(
        hour: widget.parsed.dateTime.hour,
        minute: widget.parsed.dateTime.minute);
    _weekday = widget.parsed.weekday ?? DateTime.monday;
    _dayOfMonth = widget.parsed.dateTime.day.clamp(1, 31);
    _intervalDays = widget.initialIntervalDays ?? 2;
    _isAlarm = widget.initialIsAlarm;
    _category = widget.initialCategory;
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  void _confirm() {
    final title =
        _titleController.text.trim().isEmpty ? 'Reminder' : _titleController.text.trim();
    ConfirmedReminderData data;
    if (widget.type == ReminderType.weekly) {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, 1, _time.hour, _time.minute),
        weekday: _weekday,
        isAlarm: _isAlarm,
        category: _category,
      );
    } else if (widget.type == ReminderType.daily) {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, 1, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
      );
    } else if (widget.type == ReminderType.monthly) {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, _dayOfMonth, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
      );
    } else if (widget.type == ReminderType.everyNDays) {
      // Anchor on the picked start date at the picked time; if that's already
      // past, roll forward by whole intervals so the first fire is in future.
      var dt = DateTime(
          _date.year, _date.month, _date.day, _time.hour, _time.minute);
      final now = DateTime.now();
      while (dt.isBefore(now)) {
        dt = dt.add(Duration(days: _intervalDays));
      }
      data = ConfirmedReminderData(
        title: title,
        dateTime: dt,
        isAlarm: _isAlarm,
        category: _category,
        intervalDays: _intervalDays,
      );
    } else {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(
            _date.year, _date.month, _date.day, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
      );
    }
    Navigator.of(context).pop(data);
  }

  @override
  Widget build(BuildContext context) {
    final isWeekly = widget.type == ReminderType.weekly;
    final isDaily = widget.type == ReminderType.daily;
    final isMonthly = widget.type == ReminderType.monthly;
    final isEveryN = widget.type == ReminderType.everyNDays;
    final kind = isWeekly
        ? 'weekly'
        : isDaily
            ? 'daily'
            : isMonthly
                ? 'monthly'
                : isEveryN
                    ? 'repeating'
                    : 'one-time';
    return SingleChildScrollView(
      child: Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 4,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.isEdit ? 'Edit $kind reminder' : 'Confirm $kind reminder',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Reminder text',
              border: OutlineInputBorder(),
            ),
            textCapitalization: TextCapitalization.sentences,
          ),
          const SizedBox(height: 16),
          if (isWeekly)
            DropdownButtonFormField<int>(
              initialValue: _weekday,
              decoration: const InputDecoration(
                labelText: 'Repeats every',
                border: OutlineInputBorder(),
              ),
              items: List.generate(7, (i) => i + 1)
                  .map((w) => DropdownMenuItem(
                        value: w,
                        child: Text(_weekdayNames[w - 1]),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _weekday = v ?? _weekday),
            )
          else if (isMonthly)
            DropdownButtonFormField<int>(
              initialValue: _dayOfMonth,
              decoration: const InputDecoration(
                labelText: 'Repeats on day',
                helperText: 'Months without this day fire on their last day',
                border: OutlineInputBorder(),
              ),
              items: List.generate(31, (i) => i + 1)
                  .map((d) => DropdownMenuItem(
                        value: d,
                        child: Text('Day $d of the month'),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _dayOfMonth = v ?? _dayOfMonth),
            )
          else if (!isDaily)
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today),
              label: Text(
                '${isEveryN ? 'Starts ' : ''}'
                '${_weekdayNames[_date.weekday - 1]}, ${_date.day} ${_monthNames[_date.month - 1]} ${_date.year}',
              ),
            ),
          if (isEveryN) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _intervalDays,
              decoration: const InputDecoration(
                labelText: 'Repeats every',
                helperText: 'Re-scheduled each time you open the app',
                border: OutlineInputBorder(),
              ),
              items: _intervalChoices
                  .map((d) => DropdownMenuItem(
                        value: d,
                        child: Text(d == 7
                            ? 'Every week'
                            : d == 14
                                ? 'Every 2 weeks'
                                : d == 21
                                    ? 'Every 3 weeks'
                                    : d == 30
                                        ? 'Every 30 days'
                                        : 'Every $d days'),
                      ))
                  .toList(),
              onChanged: (v) =>
                  setState(() => _intervalDays = v ?? _intervalDays),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickTime,
            icon: const Icon(Icons.access_time),
            label: Text(_time.format(context)),
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: Text('Category (optional)',
                style: Theme.of(context).textTheme.labelMedium),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in kReminderCategories)
                ChoiceChip(
                  label: Text(c),
                  selected: _category == c,
                  onSelected: (sel) =>
                      setState(() => _category = sel ? c : null),
                ),
            ],
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ring like an alarm'),
            subtitle: const Text(
                'Loud, repeats until dismissed, wakes the screen'),
            value: _isAlarm,
            onChanged: (v) => setState(() => _isAlarm = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _confirm,
            child: Text(widget.isEdit ? 'Save changes' : 'Save reminder'),
          ),
        ],
      ),
      ),
    );
  }
}
