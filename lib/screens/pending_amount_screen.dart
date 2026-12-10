import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import '../services/expense_repository.dart';
import '../services/money_format.dart';
import '../services/notification_service.dart';
import '../services/reminder_repository.dart';
import '../widgets/gradient_decor.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _dueLabel(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  final ap = d.hour < 12 ? 'AM' : 'PM';
  return '${d.day} ${_months[d.month - 1]} ${d.year} · $h:$m $ap';
}

/// "Pending amount" tab of Manage Expense: track money someone owes you (or
/// you owe someone) with a due date, backed by a real reminder.
class PendingAmountView extends StatefulWidget {
  const PendingAmountView({super.key});

  @override
  State<PendingAmountView> createState() => _PendingAmountViewState();
}

class _PendingAmountViewState extends State<PendingAmountView> {
  final _repo = ExpenseRepository.instance;
  final _reminders = ReminderRepository.instance;
  final _uuid = const Uuid();

  Reminder? _reminderById(String? id) {
    if (id == null) return null;
    for (final r in _reminders.all) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Create or update the one-time reminder linked to [entry].
  Future<void> _syncReminder(PendingEntry entry) async {
    final title = entry.owedToMe
        ? 'Collect ${formatMoney(entry.amount)} from ${entry.person}'
        : 'Pay ${formatMoney(entry.amount)} to ${entry.person}';

    var reminder = _reminderById(entry.reminderId);
    if (reminder != null) {
      reminder
        ..title = title
        ..rawText = entry.note ?? ''
        ..dateTime = entry.due
        ..active = !entry.settled;
      await _reminders.put(reminder);
      await NotificationService.instance.cancelReminder(reminder);
      if (!entry.settled) {
        await NotificationService.instance.schedule(reminder);
      }
      return;
    }

    reminder = Reminder(
      id: _uuid.v4(),
      title: title,
      rawText: entry.note ?? '',
      dateTime: entry.due,
      type: ReminderType.once,
      notificationId: _reminders.nextNotificationId(),
      isAlarm: false,
      active: !entry.settled,
    );
    await _reminders.put(reminder);
    if (!entry.settled) {
      await NotificationService.instance.schedule(reminder);
    }
    entry.reminderId = reminder.id;
  }

  Future<void> _removeReminder(PendingEntry entry) async {
    final reminder = _reminderById(entry.reminderId);
    if (reminder == null) return;
    await NotificationService.instance.cancelReminder(reminder);
    await _reminders.delete(reminder.id);
  }

  Future<void> _addOrEdit([PendingEntry? existing]) async {
    final result = await showModalBottomSheet<PendingEntry>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _PendingSheet(
        initial: existing,
        newId: _uuid.v4(),
      ),
    );
    if (result == null) return;
    await _syncReminder(result);
    await _repo.upsertPending(result);
  }

  Future<void> _toggleSettled(PendingEntry entry) async {
    entry.settled = !entry.settled;
    await _syncReminder(entry);
    await _repo.upsertPending(entry);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(entry.settled ? 'Marked as settled' : 'Reopened'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _toggleSettled(entry),
          ),
        ),
      );
    }
  }

  Future<void> _delete(PendingEntry entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(
            'Removes "${entry.person}" ${formatMoney(entry.amount)} and its reminder.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _removeReminder(entry);
    await _repo.deletePending(entry.id);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _repo.listenable(),
      builder: (context, box, _) {
        final all = _repo.pending;
        final open = all.where((e) => !e.settled).toList();
        final settled = all.where((e) => e.settled).toList();
        final now = DateTime.now();
        final overdue = open.where((e) => e.due.isBefore(now)).toList();
        final upcoming = open.where((e) => !e.due.isBefore(now)).toList();

        return Scaffold(
          floatingActionButton: GradientFab(
            heroTag: 'pending-fab',
            onPressed: () => _addOrEdit(),
            icon: Icons.add,
            label: 'Add',
          ),
          body: Column(
            children: [
              _summary(),
              Expanded(
                child: all.isEmpty
                    ? _empty()
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 96, top: 4),
                        children: [
                          if (overdue.isNotEmpty) ...[
                            _sectionHeader('Overdue', Colors.red),
                            for (final e in overdue) _card(e),
                          ],
                          if (upcoming.isNotEmpty) ...[
                            _sectionHeader('Upcoming', null),
                            for (final e in upcoming) _card(e),
                          ],
                          if (settled.isNotEmpty) ...[
                            _sectionHeader('Settled', null),
                            for (final e in settled) _card(e),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _summary() {
    final toMe = _repo.totalOwedToMe;
    final iOwe = _repo.totalIOwe;
    final net = toMe - iOwe;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: GradientCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              net >= 0 ? 'You are owed overall' : 'You owe overall',
              style: const TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              formatMoney(net.abs()),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _summaryTile(
                      'Owed to you', formatMoney(toMe), Icons.south_west),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _summaryTile(
                      'You owe', formatMoney(iOwe), Icons.north_east),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryTile(String label, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _sectionHeader(String text, Color? color) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
        child: Text(
          text.toUpperCase(),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: color ?? Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
        ),
      );

  Widget _card(PendingEntry e) {
    final scheme = Theme.of(context).colorScheme;
    final incoming = e.owedToMe;
    final color =
        e.settled ? scheme.outline : (incoming ? Colors.green : scheme.error);
    final overdue = !e.settled && e.due.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Card(
        child: InkWell(
          onTap: () => _addOrEdit(e),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: color.withValues(alpha: 0.18),
                  foregroundColor: color,
                  child: Icon(incoming ? Icons.south_west : Icons.north_east,
                      size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.person}  ·  ${formatMoney(e.amount)}',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                              decoration:
                                  e.settled ? TextDecoration.lineThrough : null,
                              color: e.settled
                                  ? Theme.of(context).hintColor
                                  : null,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${incoming ? 'Will pay you' : 'You will pay'} · ${_dueLabel(e.due)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: overdue
                                  ? scheme.error
                                  : Theme.of(context).hintColor,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _toggleSettled(e),
                  child: Text(e.settled ? 'Reopen' : 'Settle'),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_horiz, size: 20),
                  onSelected: (v) {
                    if (v == 'edit') _addOrEdit(e);
                    if (v == 'delete') _delete(e);
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _empty() {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.handshake_outlined,
                  size: 46, color: scheme.primary),
            ),
            const SizedBox(height: 16),
            Text('No pending amounts',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              'Track money someone owes you (or you owe them) with a due '
              'date — you\'ll get a reminder when it\'s due.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _addOrEdit(),
              icon: const Icon(Icons.add),
              label: const Text('Add one'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingSheet extends StatefulWidget {
  final PendingEntry? initial;
  final String newId;
  const _PendingSheet({required this.initial, required this.newId});

  @override
  State<_PendingSheet> createState() => _PendingSheetState();
}

class _PendingSheetState extends State<_PendingSheet> {
  late final TextEditingController _person;
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late bool _owedToMe;
  late DateTime _date;
  late TimeOfDay _time;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _person = TextEditingController(text: i?.person ?? '');
    _amount = TextEditingController(
        text: i == null
            ? ''
            : (i.amount == i.amount.roundToDouble()
                ? i.amount.toInt().toString()
                : i.amount.toString()));
    _note = TextEditingController(text: i?.note ?? '');
    _owedToMe = i?.owedToMe ?? true;
    final due = i?.due ?? DateTime.now().add(const Duration(days: 7));
    _date = DateTime(due.year, due.month, due.day);
    _time = TimeOfDay(hour: due.hour, minute: due.minute);
  }

  @override
  void dispose() {
    _person.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  void _save() {
    final person = _person.text.trim();
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    if (person.isEmpty || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a name and an amount')),
      );
      return;
    }
    final entry = widget.initial ??
        PendingEntry(
          id: widget.newId,
          person: person,
          amount: amount,
          owedToMe: _owedToMe,
          due: DateTime.now(),
        );
    entry
      ..person = person
      ..amount = amount
      ..owedToMe = _owedToMe
      ..due =
          DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute)
      ..note = _note.text.trim().isEmpty ? null : _note.text.trim();
    Navigator.of(context).pop(entry);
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
            Text(widget.initial == null ? 'New pending amount' : 'Edit',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: _person,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Person',
                hintText: 'e.g. Anand',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '₹ ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text("They'll pay me"),
                  selected: _owedToMe,
                  onSelected: (_) => setState(() => _owedToMe = true),
                ),
                ChoiceChip(
                  label: const Text("I'll pay them"),
                  selected: !_owedToMe,
                  onSelected: (_) => setState(() => _owedToMe = false),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today, size: 18),
                    label: Text(
                        '${_date.day} ${_months[_date.month - 1]} ${_date.year}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.access_time, size: 18),
                    label: Text(_time.format(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _save,
              child: Text(widget.initial == null ? 'Save' : 'Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
