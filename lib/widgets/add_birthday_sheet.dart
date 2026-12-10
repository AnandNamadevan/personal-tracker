import 'package:flutter/material.dart';

import 'voice_recorder_field.dart';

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

class BirthdayData {
  final String name;
  final int month;
  final int day;
  final int hour;
  final int minute;
  final bool isAlarm;

  // Voice clip outcome — same contract as ConfirmedReminderData.
  String? voicePath;
  bool voiceIsNew;
  bool voiceRemoved;

  BirthdayData({
    required this.name,
    required this.month,
    required this.day,
    this.hour = 9,
    this.minute = 0,
    this.isAlarm = true,
    this.voicePath,
    this.voiceIsNew = false,
    this.voiceRemoved = false,
  });
}

/// Bottom sheet for adding or editing a birthday: a name, a month/day and a
/// time of day (no natural-language parsing needed here, and no year —
/// reminders repeat every year regardless of birth year). Defaults to 9:00 AM.
Future<BirthdayData?> showAddBirthdaySheet(BuildContext context,
    {BirthdayData? initial, String? initialVoicePath}) {
  return showModalBottomSheet<BirthdayData>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) =>
        _AddBirthdaySheet(initial: initial, initialVoicePath: initialVoicePath),
  );
}

class _AddBirthdaySheet extends StatefulWidget {
  final BirthdayData? initial;
  final String? initialVoicePath;
  const _AddBirthdaySheet({this.initial, this.initialVoicePath});

  @override
  State<_AddBirthdaySheet> createState() => _AddBirthdaySheetState();
}

class _AddBirthdaySheetState extends State<_AddBirthdaySheet> {
  late final TextEditingController _nameController;
  late DateTime _date;
  late TimeOfDay _time;
  late bool _isAlarm;
  VoiceClipResult _voice = const VoiceClipResult();

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _nameController = TextEditingController(text: init?.name ?? '');
    _date =
        init == null ? DateTime.now() : DateTime(2000, init.month, init.day);
    _time = init == null
        ? const TimeOfDay(hour: 9, minute: 0)
        : TimeOfDay(hour: init.hour, minute: init.minute);
    _isAlarm = init?.isAlarm ?? true;
    _voice = VoiceClipResult(path: widget.initialVoicePath);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
      helpText: 'Pick the birthday (year is ignored)',
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  void _confirm() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(
      BirthdayData(
        name: name,
        month: _date.month,
        day: _date.day,
        hour: _time.hour,
        minute: _time.minute,
        isAlarm: _isAlarm,
        voicePath: _voice.path,
        voiceIsNew: _voice.isNew,
        voiceRemoved: _voice.removed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
            Text(widget.initial == null ? 'Add birthday' : 'Edit birthday',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              autofocus: widget.initial == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: "Person's name",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today),
              label: Text('${_date.day} ${_monthNames[_date.month - 1]}'),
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
                if (r.path != null && r.isNew) _isAlarm = true;
                _voice = r;
              }),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _confirm,
              child: Text(
                  widget.initial == null ? 'Save birthday' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
