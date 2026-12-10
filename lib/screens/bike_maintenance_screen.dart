import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../services/bike_maintenance_service.dart';
import '../services/bike_repository.dart';
import '../services/money_format.dart';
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
  'Dec'
];

String _dmy(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

String _km(num v) {
  final n = v.round().abs();
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '$b km';
}

final _digits = FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'));

Color _healthColor(BikeHealth h, ColorScheme s) => switch (h) {
      BikeHealth.overdue => s.error,
      BikeHealth.soon => const Color(0xFFE08600),
      BikeHealth.ok => s.onSurfaceVariant,
    };

/// "Bike" tab of Reminders — a maintenance book for one motorbike: odometer,
/// due services (km + time), document expiry, and a service history. Due dates
/// are estimated from how much you ride and backed by real reminders.
class BikeMaintenanceView extends StatefulWidget {
  const BikeMaintenanceView({super.key});

  @override
  State<BikeMaintenanceView> createState() => _BikeMaintenanceViewState();
}

class _BikeMaintenanceViewState extends State<BikeMaintenanceView> {
  final _repo = BikeRepository.instance;
  final _uuid = const Uuid();

  Future<void> _refreshReminders() =>
      BikeMaintenanceService.instance.refreshAll();

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  // ---- profile / odometer ----

  Future<void> _createBike() async {
    final p = await _profileSheet();
    if (p != null) {
      await _repo.saveProfile(p);
      await _refreshReminders();
    }
  }

  Future<void> _editProfile() async {
    final p = await _profileSheet(existing: _repo.profile);
    if (p != null) {
      await _repo.saveProfile(p);
      await _refreshReminders();
    }
  }

  Future<BikeProfile?> _profileSheet({BikeProfile? existing}) {
    final name = TextEditingController(text: existing?.name ?? '');
    final model = TextEditingController(text: existing?.model ?? '');
    final reg = TextEditingController(text: existing?.regNumber ?? '');
    final odo = TextEditingController(
        text: existing == null ? '' : existing.odometer.round().toString());
    // The odometer this "Add" field builds on top of — fixed at whatever
    // was in Current odometer when the sheet opened, so retyping a longer
    // "Add" value (6, then 65) recomputes from the same base instead of
    // compounding onto its own last live update.
    final baseOdo = double.tryParse(odo.text) ?? existing?.odometer ?? 0;
    final addKm = TextEditingController();
    addKm.addListener(() {
      final add = double.tryParse(addKm.text.trim());
      odo.text =
          (add == null ? baseOdo : baseOdo + add).round().toString();
    });

    return showModalBottomSheet<BikeProfile>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        // Scrollable so the keyboard covering a chunk of the sheet (there
        // are six fields plus the Save button now) can't push content below
        // the visible area, same fix as the Wellbeing empty-state overflow.
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(existing == null ? 'Add your bike' : 'Edit bike',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'e.g. My Splendor',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: model,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                  labelText: 'Model (optional)',
                  hintText: 'Hero Splendor Plus',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reg,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                  labelText: 'Registration no. (optional)',
                  hintText: 'TN 01 AB 1234',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: odo,
              keyboardType: TextInputType.number,
              inputFormatters: [_digits],
              decoration: const InputDecoration(
                  labelText: 'Current odometer',
                  suffixText: 'km',
                  border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: addKm,
              keyboardType: TextInputType.number,
              inputFormatters: [_digits],
              decoration: const InputDecoration(
                labelText: 'Add (optional)',
                hintText: 'km ridden since last update',
                prefixIcon: Icon(Icons.add),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () {
                if (name.text.trim().isEmpty) return;
                final km =
                    double.tryParse(odo.text.trim()) ?? existing?.odometer ?? 0;
                final p = existing ??
                    BikeProfile(
                        name: '', odometer: 0, odometerAt: DateTime.now());
                p
                  ..name = name.text.trim()
                  ..model = model.text.trim().isEmpty ? null : model.text.trim()
                  ..regNumber =
                      reg.text.trim().isEmpty ? null : reg.text.trim();
                if (km != p.odometer) {
                  p
                    ..odometer = km
                    ..odometerAt = DateTime.now();
                }
                Navigator.pop(context, p);
              },
              child: Text(existing == null ? 'Save bike' : 'Save'),
            ),
          ],
          ),
        ),
      ),
    );
  }

  Future<void> _updateOdometer() async {
    final p = _repo.profile;
    if (p == null) return;
    final controller = TextEditingController();
    final km = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update odometer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Last: ${_km(p.odometer)} on ${_dmy(p.odometerAt)}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [_digits],
              decoration: const InputDecoration(
                  suffixText: 'km', border: OutlineInputBorder()),
              onSubmitted: (v) =>
                  Navigator.pop(context, double.tryParse(v.trim())),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, double.tryParse(controller.text.trim())),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (km == null) return;
    await _repo.updateOdometer(km);
    await _refreshReminders();
    _snack('Odometer updated · riding ~${_repo.kmPerDay.round()} km/day');
  }

  Future<void> _editKmPerDay() async {
    final p = _repo.profile;
    if (p == null) return;
    final controller = TextEditingController(
        text: p.avgKmPerDayOverride?.round().toString() ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Daily riding'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Used to estimate when km-based services fall due. Leave blank '
              'to let the app work it out from your odometer updates.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [_digits],
              decoration: const InputDecoration(
                  suffixText: 'km / day', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, null),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Save')),
        ],
      ),
    );
    if (result == null) return;
    p.avgKmPerDayOverride = result.isEmpty ? null : double.tryParse(result);
    await _repo.saveProfile(p);
    await _refreshReminders();
  }

  // ---- items ----

  Future<void> _addItem() async {
    // Only names still visible in the Maintenance list block a preset — a
    // name you'd previously "stopped tracking" (hidden, not deleted) must
    // stay pickable, or it's a dead end with no way back to it.
    final existingNames =
        _repo.items.where((i) => i.enabled).map((i) => i.name).toSet();
    final preset = await showModalBottomSheet<MaintenancePreset>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.9,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text('Add maintenance item',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text('Tap a common one, or make your own.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            for (final p in kMaintenancePresets)
              ListTile(
                enabled: !existingNames.contains(p.name),
                leading: Text(p.emoji, style: const TextStyle(fontSize: 22)),
                title: Text(p.name),
                subtitle: Text([
                  if (p.km != null) 'every ${_km(p.km!)}',
                  if (p.days != null) 'every ${p.days} days',
                ].join(' · ')),
                onTap: () => Navigator.pop(context, p),
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Custom item'),
              onTap: () => Navigator.pop(
                  context, const MaintenancePreset('', '🔧', null, null)),
            ),
          ],
        ),
      ),
    );
    if (preset == null) return;
    if (!mounted) return;
    // Drop any stopped-tracking item with this exact name rather than
    // leaving a second, invisible record with the same name behind.
    for (final old in _repo.items
        .where((i) => !i.enabled && i.name == preset.name)
        .toList()) {
      await _repo.deleteItem(old.id);
    }
    final item = MaintenanceItem(
      id: _uuid.v4(),
      name: preset.name,
      emoji: preset.emoji,
      intervalKm: preset.km,
      intervalDays: preset.days,
      lastDoneKm: _repo.profile?.odometer,
      lastDoneAt: DateTime.now(),
    );
    await _editItem(item, isNew: true);
  }

  Future<void> _editItem(MaintenanceItem item, {bool isNew = false}) async {
    final name = TextEditingController(text: item.name);
    final emoji = TextEditingController(text: item.emoji);
    final km = TextEditingController(text: item.intervalKm?.toString() ?? '');
    final days =
        TextEditingController(text: item.intervalDays?.toString() ?? '');
    final lastKm =
        TextEditingController(text: item.lastDoneKm?.round().toString() ?? '');
    var lastAt = item.lastDoneAt ?? DateTime.now();
    var mode = item.reminderMode;
    DateTime? remindDate = item.reminderDate;
    var lead =
        const [0, 1, 3, 7, 14].contains(item.leadDays) ? item.leadDays : 0;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isNew ? 'New maintenance item' : 'Edit item',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: TextField(
                      controller: emoji,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                          labelText: 'Icon', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: name,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                          labelText: 'Name', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: km,
                      keyboardType: TextInputType.number,
                      inputFormatters: [_digits],
                      decoration: const InputDecoration(
                          labelText: 'Every',
                          suffixText: 'km',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: days,
                      keyboardType: TextInputType.number,
                      inputFormatters: [_digits],
                      decoration: const InputDecoration(
                          labelText: 'or every',
                          suffixText: 'days',
                          border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: lastKm,
                      keyboardType: TextInputType.number,
                      inputFormatters: [_digits],
                      decoration: const InputDecoration(
                          labelText: 'Last done at',
                          suffixText: 'km',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: lastAt,
                          firstDate: DateTime(2015),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) setSheet(() => lastAt = picked);
                      },
                      child: Text('Last: ${_dmy(lastAt)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Reminder',
                    style: Theme.of(context).textTheme.labelLarge),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Estimate it'),
                    selected: mode == MaintenanceReminderMode.auto,
                    onSelected: (_) =>
                        setSheet(() => mode = MaintenanceReminderMode.auto),
                  ),
                  ChoiceChip(
                    label: const Text('On a date'),
                    selected: mode == MaintenanceReminderMode.onDate,
                    onSelected: (_) => setSheet(() {
                      mode = MaintenanceReminderMode.onDate;
                      remindDate ??=
                          DateTime.now().add(const Duration(days: 30));
                    }),
                  ),
                  ChoiceChip(
                    label: const Text('Off'),
                    selected: mode == MaintenanceReminderMode.off,
                    onSelected: (_) =>
                        setSheet(() => mode = MaintenanceReminderMode.off),
                  ),
                ],
              ),
              if (mode == MaintenanceReminderMode.auto)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'The app picks the date from the interval above and how '
                    'much you ride.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ),
              if (mode == MaintenanceReminderMode.onDate) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: remindDate ??
                          DateTime.now().add(const Duration(days: 30)),
                      firstDate: DateTime.now(),
                      lastDate:
                          DateTime.now().add(const Duration(days: 365 * 5)),
                    );
                    if (picked != null) setSheet(() => remindDate = picked);
                  },
                  icon: const Icon(Icons.event),
                  label: Text(remindDate == null
                      ? 'Pick a date'
                      : 'Remind on ${_dmy(remindDate!)}'),
                ),
              ],
              if (mode != MaintenanceReminderMode.off) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: lead,
                  isDense: true,
                  decoration: const InputDecoration(
                      labelText: 'Notify me', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('On the day')),
                    DropdownMenuItem(value: 1, child: Text('1 day before')),
                    DropdownMenuItem(value: 3, child: Text('3 days before')),
                    DropdownMenuItem(value: 7, child: Text('1 week before')),
                    DropdownMenuItem(value: 14, child: Text('2 weeks before')),
                  ],
                  onChanged: (v) => setSheet(() => lead = v ?? 0),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  if (!isNew)
                    TextButton.icon(
                      onPressed: () async {
                        await _repo.deleteItem(item.id);
                        await BikeMaintenanceService.instance
                            .dropReminder(item.reminderId);
                        if (context.mounted) Navigator.pop(context, false);
                      },
                      style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      label: const Text('Delete'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (saved != true) {
      if (saved == false) await _refreshReminders();
      return;
    }
    item
      ..name = name.text.trim().isEmpty ? 'Service' : name.text.trim()
      ..emoji = emoji.text.trim().isEmpty ? '🔧' : emoji.text.trim()
      ..intervalKm = int.tryParse(km.text.trim())
      ..intervalDays = int.tryParse(days.text.trim())
      ..lastDoneKm = double.tryParse(lastKm.text.trim())
      ..lastDoneAt = lastAt
      ..reminderMode = mode
      ..reminderDate =
          mode == MaintenanceReminderMode.onDate ? remindDate : null
      ..leadDays = lead;
    await _repo.upsertItem(item);
    await _refreshReminders();
  }

  /// Quick "remind me on <date>" from the tile — sets the item to a fixed date
  /// without opening the full editor.
  Future<void> _remindOnDate(MaintenanceItem item) async {
    final picked = await showDatePicker(
      context: context,
      initialDate:
          item.reminderDate ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked == null) return;
    item
      ..reminderMode = MaintenanceReminderMode.onDate
      ..reminderDate = picked;
    await _repo.upsertItem(item);
    await _refreshReminders();
    _snack('Reminder set for ${_dmy(picked)}');
  }

  Future<void> _markDone(MaintenanceItem item) async {
    await _repo.markItemDone(item.id);
    await _repo.logService(ServiceLogEntry(
      id: _uuid.v4(),
      date: DateTime.now(),
      odometer: _repo.profile?.odometer ?? 0,
      items: [item.name],
    ));
    await _refreshReminders();
    _snack('${item.name} marked done');
  }

  // ---- documents ----

  Future<void> _editDocument([BikeDocument? existing]) async {
    var type = existing?.type ?? kDocumentTypes.first;
    var expiry =
        existing?.expiry ?? DateTime.now().add(const Duration(days: 365));
    final notes = TextEditingController(text: existing?.notes ?? '');
    var lead = const [7, 14, 30, 45].contains(existing?.leadDays ?? 14)
        ? (existing?.leadDays ?? 14)
        : 14;

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(existing == null ? 'Add document' : 'Edit document',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(
                    labelText: 'Type', border: OutlineInputBorder()),
                items: [
                  for (final t in kDocumentTypes)
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setSheet(() => type = v ?? type),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: expiry,
                    firstDate: DateTime(2015),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setSheet(() => expiry = picked);
                },
                icon: const Icon(Icons.event),
                label: Text('Expires: ${_dmy(expiry)}'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: lead,
                isDense: true,
                decoration: const InputDecoration(
                    labelText: 'First reminder',
                    helperText: 'A second reminder always fires on expiry day',
                    border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 7, child: Text('1 week before')),
                  DropdownMenuItem(value: 14, child: Text('2 weeks before')),
                  DropdownMenuItem(value: 30, child: Text('1 month before')),
                  DropdownMenuItem(value: 45, child: Text('45 days before')),
                ],
                onChanged: (v) => setSheet(() => lead = v ?? 14),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                decoration: const InputDecoration(
                    labelText: 'Note (optional)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  if (existing != null)
                    TextButton.icon(
                      onPressed: () async {
                        await _repo.deleteDocument(existing.id);
                        await BikeMaintenanceService.instance
                            .dropReminder(existing.reminderId);
                        await BikeMaintenanceService.instance
                            .dropReminder(existing.reminderId2);
                        if (context.mounted) Navigator.pop(context, false);
                      },
                      style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      label: const Text('Delete'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (result != true) {
      if (result == false) await _refreshReminders();
      return;
    }
    final doc =
        existing ?? BikeDocument(id: _uuid.v4(), type: type, expiry: expiry);
    doc
      ..type = type
      ..expiry = expiry
      ..leadDays = lead
      ..notes = notes.text.trim().isEmpty ? null : notes.text.trim();
    await _repo.upsertDocument(doc);
    await _refreshReminders();
  }

  // ---- service log ----

  Future<void> _logService() async {
    final p = _repo.profile;
    if (p == null) return;
    final odo = TextEditingController(text: p.odometer.round().toString());
    final cost = TextEditingController();
    final garage = TextEditingController();
    final notes = TextEditingController();
    var date = DateTime.now();
    final chosen = <String>{};

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Log a service',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: odo,
                        keyboardType: TextInputType.number,
                        inputFormatters: [_digits],
                        decoration: const InputDecoration(
                            labelText: 'Odometer',
                            suffixText: 'km',
                            border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: date,
                            firstDate: DateTime(2015),
                            lastDate: DateTime.now(),
                          );
                          if (d != null) setSheet(() => date = d);
                        },
                        child: Text(_dmy(date)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('What was done',
                      style: Theme.of(context).textTheme.labelLarge),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final item in _repo.items)
                      FilterChip(
                        label: Text('${item.emoji} ${item.name}'),
                        selected: chosen.contains(item.name),
                        onSelected: (s) => setSheet(() => s
                            ? chosen.add(item.name)
                            : chosen.remove(item.name)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cost,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_digits],
                  decoration: const InputDecoration(
                      labelText: 'Cost (optional)',
                      prefixText: '₹ ',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: garage,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      labelText: 'Garage (optional)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notes,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.check),
                  label: const Text('Save to history'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (ok != true) return;
    await _repo.logService(ServiceLogEntry(
      id: _uuid.v4(),
      date: date,
      odometer: double.tryParse(odo.text.trim()) ?? p.odometer,
      items: chosen.toList(),
      cost: double.tryParse(cost.text.trim()),
      garage: garage.text.trim().isEmpty ? null : garage.text.trim(),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
    ));
    await _refreshReminders();
    _snack('Service logged');
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _repo.listenable(),
      builder: (context, box, _) {
        if (!_repo.hasBike) return _setup();
        return Scaffold(
          floatingActionButton: GradientFab(
            heroTag: 'bike-fab',
            onPressed: _logService,
            icon: Icons.build,
            label: 'Log service',
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
            children: [
              _header(),
              const SizedBox(height: 16),
              _sectionTitle('Maintenance', onAdd: _addItem),
              const SizedBox(height: 4),
              ..._maintenanceList(),
              const SizedBox(height: 20),
              _sectionTitle('Documents', onAdd: () => _editDocument()),
              const SizedBox(height: 4),
              ..._documentsList(),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const BikeHistoryScreen())),
                icon: const Icon(Icons.history),
                label: Text('Service history (${_repo.log.length})'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _setup() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🏍️', style: TextStyle(fontSize: 56)),
            const SizedBox(height: 12),
            Text('Track your bike',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'A service book for your motorbike — engine oil, chain, brakes, '
              'insurance and PUC. It watches your odometer and how much you '
              'ride, then reminds you before things fall due.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _createBike,
              icon: const Icon(Icons.add),
              label: const Text('Add your bike'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final p = _repo.profile!;
    return GradientCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w900)),
                    if (p.model != null || p.regNumber != null)
                      Text(
                        [p.model, p.regNumber]
                            .where((e) => e != null)
                            .join('  ·  '),
                        style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _editProfile,
                icon: const Icon(Icons.edit_outlined,
                    color: Colors.white, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(_km(p.odometer),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900)),
          Text('updated ${_dmy(p.odometerAt)}',
              style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: _updateOdometer,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.18),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.speed, size: 18),
                label: const Text('Update reading'),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: _editKmPerDay,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                icon: const Icon(Icons.two_wheeler, size: 18),
                label: Text('~${_repo.kmPerDay.round()} km/day'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, {required VoidCallback onAdd}) {
    return Row(
      children: [
        Expanded(
          child: Text(text.toUpperCase(),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: Theme.of(context).colorScheme.primary)),
        ),
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add'),
        ),
      ],
    );
  }

  List<Widget> _maintenanceList() {
    final items = _repo.itemsByUrgency;
    if (items.isEmpty) {
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text('Nothing tracked yet',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text('Add engine oil, chain, brakes… tap Add above.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).hintColor)),
              ],
            ),
          ),
        ),
      ];
    }
    return [for (final item in items) _itemTile(item)];
  }

  Widget _reminderLine(MaintenanceItem item) {
    final hint = Theme.of(context).hintColor;
    final lead = item.leadDays == 0
        ? ''
        : ' · ${item.leadDays == 14 ? '2 weeks' : item.leadDays == 7 ? '1 week' : '${item.leadDays} day${item.leadDays == 1 ? '' : 's'}'} before';
    final (icon, text) = switch (item.reminderMode) {
      MaintenanceReminderMode.off => (
          Icons.notifications_off_outlined,
          'Reminder off'
        ),
      MaintenanceReminderMode.onDate => (
          Icons.event_outlined,
          item.reminderDate == null
              ? 'Pick a reminder date'
              : 'Remind ${_dmy(item.reminderDate!)}$lead'
        ),
      MaintenanceReminderMode.auto => item.leadDays == 0
          ? (Icons.notifications_none, '')
          : (
              Icons.notifications_none,
              'Notify${lead.replaceFirst(' · ', ' ')}'
            ),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 12, color: hint),
          const SizedBox(width: 4),
          Flexible(
            child: Text(text,
                style: TextStyle(fontSize: 11, color: hint),
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Widget _itemTile(MaintenanceItem item) {
    final scheme = Theme.of(context).colorScheme;
    final s = _repo.statusOf(item);
    final c = _healthColor(s.health, scheme);

    String line;
    if (s.dueDate == null) {
      line = 'Set when it was last done';
    } else if (s.health == BikeHealth.overdue) {
      final bits = <String>[];
      if (s.kmRemaining != null && s.kmRemaining! <= 0) {
        bits.add('${_km(-s.kmRemaining!)} over');
      }
      if (s.daysRemaining != null && s.daysRemaining! < 0) {
        bits.add('${-s.daysRemaining!} days late');
      }
      line = 'Overdue${bits.isEmpty ? '' : ' — ${bits.join(', ')}'}';
    } else {
      final bits = <String>[];
      if (s.kmRemaining != null) bits.add('in ${_km(s.kmRemaining!)}');
      if (s.daysRemaining != null) bits.add('~${s.daysRemaining} days');
      line = bits.join('  ·  ');
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        onTap: () => _editItem(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Text(item.emoji, style: const TextStyle(fontSize: 18)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name,
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (s.health != BikeHealth.ok)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                                s.health == BikeHealth.overdue
                                    ? Icons.error_outline
                                    : Icons.schedule,
                                size: 13,
                                color: c),
                          ),
                        Flexible(
                          child: Text(line,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: c,
                                  fontWeight: s.health == BikeHealth.ok
                                      ? FontWeight.w500
                                      : FontWeight.w700)),
                        ),
                      ],
                    ),
                    _reminderLine(item),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => _markDone(item),
                child: const Text('Done'),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, size: 18),
                onSelected: (v) async {
                  if (v == 'edit') _editItem(item);
                  if (v == 'date') _remindOnDate(item);
                  if (v == 'auto') {
                    item
                      ..reminderMode = MaintenanceReminderMode.auto
                      ..reminderDate = null;
                    await _repo.upsertItem(item);
                    await _refreshReminders();
                  }
                  if (v == 'mute') {
                    item.reminderMode = MaintenanceReminderMode.off;
                    await _repo.upsertItem(item);
                    await _refreshReminders();
                  }
                  if (v == 'off') {
                    item.enabled = false;
                    await _repo.upsertItem(item);
                    await _refreshReminders();
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  const PopupMenuItem(
                      value: 'date', child: Text('Remind on a date…')),
                  if (item.reminderMode != MaintenanceReminderMode.auto)
                    const PopupMenuItem(
                        value: 'auto', child: Text('Use estimate')),
                  if (item.reminderMode != MaintenanceReminderMode.off)
                    const PopupMenuItem(
                        value: 'mute', child: Text('Turn reminder off')),
                  const PopupMenuItem(
                      value: 'off', child: Text('Stop tracking')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _documentsList() {
    final docs = _repo.documents;
    if (docs.isEmpty) {
      return [
        Card(
          child: ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('No documents'),
            subtitle: const Text('Add insurance, PUC, RC, road tax…'),
            onTap: () => _editDocument(),
          ),
        ),
      ];
    }
    final now = DateTime.now();
    return [
      for (final doc in docs)
        Builder(builder: (context) {
          final scheme = Theme.of(context).colorScheme;
          final days = doc.expiry.difference(now).inDays;
          final expired = doc.expiry.isBefore(now);
          final c = expired
              ? scheme.error
              : days <= 20
                  ? const Color(0xFFE08600)
                  : scheme.onSurfaceVariant;
          return Card(
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: Icon(Icons.shield_outlined, color: c),
              title: Text(doc.type),
              subtitle: Text(
                expired
                    ? 'Expired ${-days} days ago · ${_dmy(doc.expiry)}'
                    : 'Expires ${_dmy(doc.expiry)} · in $days days',
                style: TextStyle(
                    color: c,
                    fontWeight: expired || days <= 20
                        ? FontWeight.w700
                        : FontWeight.w400),
              ),
              onTap: () => _editDocument(doc),
            ),
          );
        }),
    ];
  }
}

/// Full chronological service history for the bike, with a running total.
class BikeHistoryScreen extends StatelessWidget {
  const BikeHistoryScreen({super.key});

  Future<void> _editEntry(
      BuildContext context, BikeRepository repo, ServiceLogEntry entry) async {
    final odo = TextEditingController(text: entry.odometer.round().toString());
    final cost = TextEditingController(text: entry.cost?.round().toString() ?? '');
    final garage = TextEditingController(text: entry.garage ?? '');
    final notes = TextEditingController(text: entry.notes ?? '');
    var date = entry.date;
    final chosen = entry.items.toSet();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Edit service',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: odo,
                        keyboardType: TextInputType.number,
                        inputFormatters: [_digits],
                        decoration: const InputDecoration(
                            labelText: 'Odometer',
                            suffixText: 'km',
                            border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: date,
                            firstDate: DateTime(2015),
                            lastDate: DateTime.now(),
                          );
                          if (d != null) setSheet(() => date = d);
                        },
                        child: Text(_dmy(date)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('What was done',
                      style: Theme.of(context).textTheme.labelLarge),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final item in repo.items)
                      FilterChip(
                        label: Text('${item.emoji} ${item.name}'),
                        selected: chosen.contains(item.name),
                        onSelected: (s) => setSheet(() => s
                            ? chosen.add(item.name)
                            : chosen.remove(item.name)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: cost,
                  keyboardType: TextInputType.number,
                  inputFormatters: [_digits],
                  decoration: const InputDecoration(
                      labelText: 'Cost (optional)',
                      prefixText: '₹ ',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: garage,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      labelText: 'Garage (optional)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notes,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      border: OutlineInputBorder()),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.check),
                  label: const Text('Save changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (ok != true) return;
    await repo.updateLogEntry(ServiceLogEntry(
      id: entry.id,
      date: date,
      odometer: double.tryParse(odo.text.trim()) ?? entry.odometer,
      items: chosen.toList(),
      cost: double.tryParse(cost.text.trim()),
      garage: garage.text.trim().isEmpty ? null : garage.text.trim(),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final repo = BikeRepository.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Service history'),
        flexibleSpace: const AppBarGradient(),
      ),
      body: ValueListenableBuilder(
        valueListenable: repo.listenable(),
        builder: (context, box, _) {
          final log = repo.log;
          if (log.isEmpty) {
            return Center(
              child: Text('No services logged yet',
                  style: TextStyle(color: Theme.of(context).hintColor)),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
            children: [
              if (repo.totalSpent > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Total spent: ${formatMoney(repo.totalSpent)}',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              for (final e in log)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_dmy(e.date)}  ·  ${_km(e.odometer)}',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                            if (e.cost != null)
                              Text(formatMoney(e.cost!),
                                  style:
                                      Theme.of(context).textTheme.titleSmall),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _editEntry(context, repo, e),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () => repo.deleteLogEntry(e.id),
                            ),
                          ],
                        ),
                        if (e.items.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(e.items.join(', '),
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),
                        if (e.garage != null)
                          Text(e.garage!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                      color: Theme.of(context).hintColor)),
                        if (e.notes != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(e.notes!,
                                style: Theme.of(context).textTheme.bodySmall),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
