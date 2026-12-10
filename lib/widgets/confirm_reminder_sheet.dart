import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/reminder.dart';
import '../services/nlp_parser.dart';
import '../services/reminder_categories.dart';
import 'voice_recorder_field.dart';

class ConfirmedReminderData {
  final String title;
  final DateTime dateTime;
  final int? weekday;
  final bool isAlarm;
  final String? category;
  final int? intervalDays;
  final int? intervalMinutes;
  final int? repeatCount;
  final String? note;
  final DateTime? repeatUntil;
  // Set only when the user picked more than one day for a weekly reminder
  // (e.g. "Weekdays") — the caller creates one reminder per day in it.
  final List<int>? weekdays;

  // Voice clip outcome. [voicePath] is a freshly recorded draft file when
  // [voiceIsNew]; [voiceRemoved] means an existing clip was deleted. All
  // three untouched (null/false) means "leave the reminder's clip as-is".
  String? voicePath;
  bool voiceIsNew;
  bool voiceRemoved;

  ConfirmedReminderData({
    required this.title,
    required this.dateTime,
    this.weekday,
    this.isAlarm = true,
    this.category,
    this.intervalDays,
    this.intervalMinutes,
    this.repeatCount,
    this.note,
    this.repeatUntil,
    this.weekdays,
    this.voicePath,
    this.voiceIsNew = false,
    this.voiceRemoved = false,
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
  int? initialIntervalMinutes,
  int? initialRepeatCount,
  String? initialNote,
  DateTime? initialRepeatUntil,
  String? initialVoicePath,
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
      initialIntervalMinutes: initialIntervalMinutes,
      initialRepeatCount: initialRepeatCount,
      initialNote: initialNote,
      initialRepeatUntil: initialRepeatUntil,
      initialVoicePath: initialVoicePath,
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
  final int? initialIntervalMinutes;
  final int? initialRepeatCount;
  final String? initialNote;
  final DateTime? initialRepeatUntil;
  final String? initialVoicePath;

  const _ConfirmReminderSheet({
    required this.type,
    required this.parsed,
    required this.isEdit,
    required this.initialIsAlarm,
    this.initialCategory,
    this.initialIntervalDays,
    this.initialIntervalMinutes,
    this.initialRepeatCount,
    this.initialNote,
    this.initialRepeatUntil,
    this.initialVoicePath,
  });

  @override
  State<_ConfirmReminderSheet> createState() => _ConfirmReminderSheetState();
}

class _ConfirmReminderSheetState extends State<_ConfirmReminderSheet> {
  late TextEditingController _titleController;
  late TextEditingController _noteController;
  DateTime? _repeatUntil;
  late DateTime _date;
  late TimeOfDay _time;
  late Set<int> _selectedWeekdays;
  late int _dayOfMonth;
  late int _intervalDays;
  late int _intervalMinutes;
  late int _repeatCount;
  late bool _isAlarm;
  String? _category;
  VoiceClipResult _voice = const VoiceClipResult();

  static const _intervalChoices = [2, 3, 4, 5, 7, 10, 14, 21, 30];

  static const _countChoices = [2, 3, 4, 5, 6, 7, 8, 10, 12];

  static String _gapLabel(int m) {
    if (m < 60) return 'Every $m min';
    if (m % 60 == 0) return 'Every ${m ~/ 60} hr${m == 60 ? '' : 's'}';
    return 'Every ${m ~/ 60}h ${m % 60}m';
  }

  Future<void> _pickIntervalGap() async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) =>
          _IntervalGapDialog(initialMinutes: _intervalMinutes),
    );
    if (picked != null) setState(() => _intervalMinutes = picked);
  }

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.parsed.title);
    _noteController = TextEditingController(text: widget.initialNote ?? '');
    _repeatUntil = widget.initialRepeatUntil;
    _date = widget.parsed.dateTime;
    _time = TimeOfDay(
        hour: widget.parsed.dateTime.hour,
        minute: widget.parsed.dateTime.minute);
    _selectedWeekdays = {widget.parsed.weekday ?? DateTime.monday};
    _dayOfMonth = widget.parsed.dateTime.day.clamp(1, 31);
    _intervalDays = widget.initialIntervalDays ?? 2;
    _intervalMinutes = widget.initialIntervalMinutes ?? 60;
    _repeatCount = widget.initialRepeatCount ?? 6;
    _isAlarm = widget.initialIsAlarm;
    _category = widget.initialCategory;
    _voice = VoiceClipResult(path: widget.initialVoicePath);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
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

  Future<void> _pickRepeatUntil() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _repeatUntil ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked != null) setState(() => _repeatUntil = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  void _confirm() {
    final title = _titleController.text.trim().isEmpty
        ? 'Reminder'
        : _titleController.text.trim();
    final note = _noteController.text.trim().isEmpty
        ? null
        : _noteController.text.trim();
    final repeats = widget.type != ReminderType.once &&
        widget.type != ReminderType.birthday;
    final repeatUntil = repeats ? _repeatUntil : null;
    ConfirmedReminderData data;
    if (widget.type == ReminderType.weekly) {
      final days = (_selectedWeekdays.isEmpty
              ? {DateTime.monday}
              : _selectedWeekdays)
          .toList()
        ..sort();
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, 1, _time.hour, _time.minute),
        weekday: days.first,
        weekdays: days.length > 1 ? days : null,
        isAlarm: _isAlarm,
        category: _category,
        note: note,
        repeatUntil: repeatUntil,
      );
    } else if (widget.type == ReminderType.daily) {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, 1, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
        note: note,
        repeatUntil: repeatUntil,
      );
    } else if (widget.type == ReminderType.monthly) {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, _dayOfMonth, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
        note: note,
        repeatUntil: repeatUntil,
      );
    } else if (widget.type == ReminderType.interval) {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(2000, 1, 1, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
        intervalMinutes: _intervalMinutes,
        repeatCount: _repeatCount,
        note: note,
        repeatUntil: repeatUntil,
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
        note: note,
        repeatUntil: repeatUntil,
      );
    } else {
      data = ConfirmedReminderData(
        title: title,
        dateTime: DateTime(
            _date.year, _date.month, _date.day, _time.hour, _time.minute),
        isAlarm: _isAlarm,
        category: _category,
        note: note,
      );
    }
    data
      ..voicePath = _voice.path
      ..voiceIsNew = _voice.isNew
      ..voiceRemoved = _voice.removed;
    Navigator.of(context).pop(data);
  }

  @override
  Widget build(BuildContext context) {
    final isWeekly = widget.type == ReminderType.weekly;
    final isDaily = widget.type == ReminderType.daily;
    final isMonthly = widget.type == ReminderType.monthly;
    final isEveryN = widget.type == ReminderType.everyNDays;
    final isInterval = widget.type == ReminderType.interval;
    final repeats = widget.type != ReminderType.once &&
        widget.type != ReminderType.birthday;
    final kind = isWeekly
        ? 'weekly'
        : isDaily
            ? 'daily'
            : isMonthly
                ? 'monthly'
                : isEveryN
                    ? 'repeating'
                    : isInterval
                        ? 'interval'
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
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 3,
            ),
            const SizedBox(height: 16),
            if (isWeekly) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Repeats on',
                    style: Theme.of(context).textTheme.labelMedium),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (var w = DateTime.monday; w <= DateTime.sunday; w++)
                    FilterChip(
                      label: Text(_weekdayNames[w - 1].substring(0, 3)),
                      selected: _selectedWeekdays.contains(w),
                      onSelected: (sel) => setState(() {
                        if (widget.isEdit) {
                          // Editing always targets a single existing
                          // reminder — keep it a single-day selection.
                          _selectedWeekdays = {w};
                        } else if (sel) {
                          _selectedWeekdays.add(w);
                        } else if (_selectedWeekdays.length > 1) {
                          _selectedWeekdays.remove(w);
                        }
                      }),
                    ),
                ],
              ),
              if (!widget.isEdit) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ActionChip(
                      label: const Text('Every day'),
                      onPressed: () => setState(
                          () => _selectedWeekdays = {1, 2, 3, 4, 5, 6, 7}),
                    ),
                    ActionChip(
                      label: const Text('Weekdays'),
                      onPressed: () =>
                          setState(() => _selectedWeekdays = {1, 2, 3, 4, 5}),
                    ),
                    ActionChip(
                      label: const Text('Weekend'),
                      onPressed: () =>
                          setState(() => _selectedWeekdays = {6, 7}),
                    ),
                  ],
                ),
                if (_selectedWeekdays.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Creates ${_selectedWeekdays.length} separate weekly reminders',
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: Theme.of(context).hintColor),
                    ),
                  ),
              ],
            ] else if (isMonthly)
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
                onChanged: (v) =>
                    setState(() => _dayOfMonth = v ?? _dayOfMonth),
              )
            else if (!isDaily && !isInterval)
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today),
                label: Text(
                  '${isEveryN ? 'Starts ' : ''}'
                  '${_weekdayNames[_date.weekday - 1]}, ${_date.day} ${_monthNames[_date.month - 1]} ${_date.year}',
                ),
              ),
            if (isInterval) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _repeatCount,
                decoration: const InputDecoration(
                  labelText: 'Remind me',
                  border: OutlineInputBorder(),
                ),
                items: _countChoices
                    .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text('$c times a day'),
                        ))
                    .toList(),
                onChanged: (v) =>
                    setState(() => _repeatCount = v ?? _repeatCount),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('One reminder every',
                    style: Theme.of(context).textTheme.labelMedium),
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _pickIntervalGap,
                icon: const Icon(Icons.timelapse_outlined),
                label: Text(_gapLabel(_intervalMinutes)),
              ),
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('First one at the start time below',
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: Theme.of(context).hintColor)),
              ),
            ],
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
              label: Text(
                  '${isInterval ? 'Starts at ' : ''}${_time.format(context)}'),
            ),
            if (repeats) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickRepeatUntil,
                      icon: const Icon(Icons.event_busy_outlined),
                      label: Text(
                        _repeatUntil == null
                            ? 'Repeats forever'
                            : 'Until ${_repeatUntil!.day} '
                                '${_monthNames[_repeatUntil!.month - 1]} '
                                '${_repeatUntil!.year}',
                      ),
                    ),
                  ),
                  if (_repeatUntil != null)
                    IconButton(
                      tooltip: 'Remove end date',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _repeatUntil = null),
                    ),
                ],
              ),
            ],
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
              title: Text(_voice.path != null
                  ? 'Play the voice clip'
                  : 'Ring like an alarm'),
              subtitle: Text(_voice.path != null
                  ? (_isAlarm
                      ? 'Your recording plays on a loop until dismissed'
                      : 'Clip kept, but a normal notification is used instead')
                  : 'Loud, repeats until dismissed, wakes the screen'),
              value: _isAlarm,
              onChanged: (v) => setState(() => _isAlarm = v),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Voice alert (optional)',
                  style: Theme.of(context).textTheme.labelMedium),
            ),
            const SizedBox(height: 8),
            VoiceRecorderField(
              initialClipPath: widget.initialVoicePath,
              onChanged: (r) => setState(() {
                // A brand-new recording turns the clip on by default.
                if (r.path != null && r.isNew) _isAlarm = true;
                _voice = r;
              }),
            ),
            const SizedBox(height: 12),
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

/// A custom hours + minutes gap picker for "interval" reminders — set any
/// value rather than choosing from a preset list. Returns total minutes
/// (minimum 1).
class _IntervalGapDialog extends StatefulWidget {
  final int initialMinutes;
  const _IntervalGapDialog({required this.initialMinutes});

  @override
  State<_IntervalGapDialog> createState() => _IntervalGapDialogState();
}

class _IntervalGapDialogState extends State<_IntervalGapDialog> {
  late final TextEditingController _hours;
  late final TextEditingController _minutes;

  @override
  void initState() {
    super.initState();
    _hours = TextEditingController(text: '${widget.initialMinutes ~/ 60}');
    _minutes = TextEditingController(text: '${widget.initialMinutes % 60}');
  }

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    super.dispose();
  }

  int get _total {
    final h = int.tryParse(_hours.text.trim()) ?? 0;
    final m = int.tryParse(_minutes.text.trim()) ?? 0;
    return (h.clamp(0, 23) * 60 + m.clamp(0, 59)).clamp(1, 24 * 60);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reminder gap'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _hours,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Hours',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _minutes,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Minutes',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _ConfirmReminderSheetState._gapLabel(_total),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _total),
          child: const Text('Set'),
        ),
      ],
    );
  }
}
