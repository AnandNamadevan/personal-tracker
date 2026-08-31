import 'package:flutter/material.dart';

import '../models/reminder.dart';
import '../services/nlp_parser.dart';

class ConfirmedReminderData {
  final String title;
  final DateTime dateTime;
  final int? weekday;
  final bool isAlarm;

  ConfirmedReminderData({
    required this.title,
    required this.dateTime,
    this.weekday,
    this.isAlarm = true,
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
    ),
  );
}

class _ConfirmReminderSheet extends StatefulWidget {
  final ReminderType type;
  final ParsedReminder parsed;
  final bool isEdit;
  final bool initialIsAlarm;

  const _ConfirmReminderSheet({
    required this.type,
    required this.parsed,
    required this.isEdit,
    required this.initialIsAlarm,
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
  late bool _isAlarm;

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
    _isAlarm = widget.initialIsAlarm;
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
    if (widget.type == ReminderType.weekly) {
      final dt = DateTime(2000, 1, 1, _time.hour, _time.minute);
      Navigator.of(context).pop(
        ConfirmedReminderData(
            title: title, dateTime: dt, weekday: _weekday, isAlarm: _isAlarm),
      );
    } else if (widget.type == ReminderType.daily) {
      final dt = DateTime(2000, 1, 1, _time.hour, _time.minute);
      Navigator.of(context).pop(
        ConfirmedReminderData(title: title, dateTime: dt, isAlarm: _isAlarm),
      );
    } else if (widget.type == ReminderType.monthly) {
      final dt = DateTime(2000, 1, _dayOfMonth, _time.hour, _time.minute);
      Navigator.of(context).pop(
        ConfirmedReminderData(title: title, dateTime: dt, isAlarm: _isAlarm),
      );
    } else {
      final dt = DateTime(
          _date.year, _date.month, _date.day, _time.hour, _time.minute);
      Navigator.of(context).pop(
        ConfirmedReminderData(title: title, dateTime: dt, isAlarm: _isAlarm),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWeekly = widget.type == ReminderType.weekly;
    final isDaily = widget.type == ReminderType.daily;
    final isMonthly = widget.type == ReminderType.monthly;
    final kind = isWeekly
        ? 'weekly'
        : isDaily
            ? 'daily'
            : isMonthly
                ? 'monthly'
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
                '${_weekdayNames[_date.weekday - 1]}, ${_date.day} ${_monthNames[_date.month - 1]} ${_date.year}',
              ),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _pickTime,
            icon: const Icon(Icons.access_time),
            label: Text(_time.format(context)),
          ),
          const SizedBox(height: 12),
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
