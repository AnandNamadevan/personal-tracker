import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/activity_csv_export.dart';
import '../services/activity_csv_import.dart';
import '../services/activity_repository.dart';
import '../services/activity_voice_service.dart';
import '../services/settings_repository.dart';
import '../services/tracker_templates.dart';
import '../services/voice_input_service.dart';
import '../widgets/voice_recorder_field.dart';

const List<String> _weekdayShortNames = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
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

/// One view onto the activity tracker for [period]. Weekly is the only
/// editable one — day-level entries and the weekly "skill learned" note are
/// typed in here. Monthly and yearly are read-only rollups computed from
/// that same day-level data (monthly = every day of the current month;
/// yearly = every month of the current year, each cell joining that
/// month's non-empty daily values).
class ActivityView extends StatefulWidget {
  final ActivityPeriod period;

  const ActivityView({super.key, required this.period});

  @override
  State<ActivityView> createState() => _ActivityViewState();
}

class _ActivityViewState extends State<ActivityView> {
  final _repo = ActivityRepository.instance;

  bool get _editable => widget.period == ActivityPeriod.weekly;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _weekStart {
    final ws = SettingsRepository.instance.weekStart;
    return _today.subtract(Duration(days: (_today.weekday - ws) % 7));
  }

  DateTime get _rangeStart {
    switch (widget.period) {
      case ActivityPeriod.weekly:
        return _weekStart;
      case ActivityPeriod.monthly:
        return DateTime(_today.year, _today.month, 1);
      case ActivityPeriod.yearly:
        return DateTime(_today.year, 1, 1);
    }
  }

  DateTime get _rangeEnd {
    switch (widget.period) {
      case ActivityPeriod.weekly:
        return _weekStart.add(const Duration(days: 6));
      case ActivityPeriod.monthly:
        return DateTime(_today.year, _today.month + 1, 0);
      case ActivityPeriod.yearly:
        return DateTime(_today.year, 12, 31);
    }
  }

  String get _periodRangeLabel {
    switch (widget.period) {
      case ActivityPeriod.weekly:
        final first = _rangeStart, last = _rangeEnd;
        return '${_weekdayShortNames[first.weekday - 1]} ${first.day}/${first.month} – '
            '${_weekdayShortNames[last.weekday - 1]} ${last.day}/${last.month}';
      case ActivityPeriod.monthly:
        return '${_monthNames[_today.month - 1]} ${_today.year}';
      case ActivityPeriod.yearly:
        return '${_today.year}';
    }
  }

  List<DateTime> get _rowDates {
    switch (widget.period) {
      case ActivityPeriod.weekly:
        return List.generate(7, (i) => _weekStart.add(Duration(days: i)));
      case ActivityPeriod.monthly:
        final daysInMonth = _rangeEnd.day;
        return List.generate(
            daysInMonth, (i) => DateTime(_today.year, _today.month, i + 1));
      case ActivityPeriod.yearly:
        return List.generate(12, (i) => DateTime(_today.year, i + 1, 1));
    }
  }

  List<String> get _rowLabels {
    switch (widget.period) {
      case ActivityPeriod.weekly:
        return _rowDates
            .map((d) =>
                '${_weekdayShortNames[d.weekday - 1]} ${d.day}/${d.month}')
            .toList();
      case ActivityPeriod.monthly:
        return _rowDates
            .map((d) => '${_weekdayShortNames[d.weekday - 1]} ${d.day}')
            .toList();
      case ActivityPeriod.yearly:
        return _rowDates.map((d) => _monthNames[d.month - 1]).toList();
    }
  }

  /// A cell's value for CSV export — for a Voice column the stored "value"
  /// is an on-device file path, which must never leak into an exported
  /// file (the on-screen table needs that real path for playback, so this
  /// is only used for [_exportRowValues], never [_rowValues]).
  String _exportValue(DateTime date, String column) {
    final raw = _repo.getValue(date, column);
    if (raw.isEmpty) return '';
    if (_repo.columnType(column) == ActivityColumnType.voice) {
      return 'Voice clip';
    }
    return raw;
  }

  /// Row -> column -> value, straight from storage — for a Voice column
  /// that's a file path, which [_ActivityTable] needs intact to play the
  /// clip back; it never renders the path itself as text.
  List<Map<String, String>> _rowValues(List<String> columns) {
    switch (widget.period) {
      case ActivityPeriod.weekly:
      case ActivityPeriod.monthly:
        return _rowDates
            .map((d) => {
                  for (final c in columns) c: _repo.getValue(d, c),
                })
            .toList();
      case ActivityPeriod.yearly:
        return _rowDates.map((monthStart) {
          final daysInMonth =
              DateTime(monthStart.year, monthStart.month + 1, 0).day;
          return {
            for (final c in columns)
              c: List.generate(
                  daysInMonth,
                  (i) => _repo.getValue(
                      DateTime(monthStart.year, monthStart.month, i + 1),
                      c)).where((v) => v.isNotEmpty).join('; '),
          };
        }).toList();
    }
  }

  /// Same shape as [_rowValues], but every cell goes through [_exportValue]
  /// first — this is the one CSV export must use, for every period
  /// (including yearly, which [_rowValues] only computes for this — the
  /// on-screen yearly view is [_yearlyBreakdown], a separate codepath).
  List<Map<String, String>> _exportRowValues(List<String> columns) {
    switch (widget.period) {
      case ActivityPeriod.weekly:
      case ActivityPeriod.monthly:
        return _rowDates
            .map((d) => {
                  for (final c in columns) c: _exportValue(d, c),
                })
            .toList();
      case ActivityPeriod.yearly:
        return _rowDates.map((monthStart) {
          final daysInMonth =
              DateTime(monthStart.year, monthStart.month + 1, 0).day;
          return {
            for (final c in columns)
              c: List.generate(
                  daysInMonth,
                  (i) => _exportValue(
                      DateTime(monthStart.year, monthStart.month, i + 1),
                      c)).where((v) => v.isNotEmpty).join('; '),
          };
        }).toList();
    }
  }

  /// For the yearly view: one entry per month of the current year, each
  /// carrying that month's day-by-day rows (same shape the Month Log shows),
  /// so the accordion can render the full daily table when a month is expanded.
  List<_MonthBreakdown> _yearlyBreakdown(List<String> columns) {
    final year = _today.year;
    return List.generate(12, (m) {
      final daysInMonth = DateTime(year, m + 2, 0).day;
      final dates =
          List.generate(daysInMonth, (i) => DateTime(year, m + 1, i + 1));
      return _MonthBreakdown(
        monthName: _monthNames[m],
        rowDates: dates,
        rowLabels: dates
            .map((d) => '${_weekdayShortNames[d.weekday - 1]} ${d.day}')
            .toList(),
        values: dates
            .map((d) => {for (final c in columns) c: _repo.getValue(d, c)})
            .toList(),
      );
    });
  }

  Future<void> _addColumn() async {
    final controller = TextEditingController();
    final result = await showDialog<_NewColumnData>(
      context: context,
      builder: (context) => _AddColumnDialog(controller: controller),
    );
    if (result != null && result.name.trim().isNotEmpty) {
      await _repo.addColumn(result.name.trim(), type: result.type);
    }
  }

  Future<void> _applyTemplate(TrackerTemplate template) async {
    final added =
        template.columns.where((c) => !_repo.columns.contains(c.name)).length;
    await template.applyTo(_repo);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added $added column(s) from ${template.name}')),
      );
    }
  }

  /// Opens the vertical "Reorder columns" list (Week is the only editable
  /// view — Month/Year are read-only rollups of this same data). Moving a
  /// column here moves its whole day-by-day line with it, since every row
  /// renders by iterating this same ordered list.
  Future<void> _openReorderSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // A drag-to-dismiss sheet competes with (and, right at the top of the
      // list, always wins against) the reorder list's own drag — the sheet
      // would close instead of picking up the item. Close it by tapping
      // outside or the system back button instead.
      enableDrag: false,
      builder: (context) => _ReorderColumnsSheet(repo: _repo),
    );
  }

  Future<void> _removeColumn(String column) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove column?'),
        content: Text('This removes "$column" and all its saved values.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _repo.removeColumn(column);
    }
  }

  Future<void> _renameColumn(String column) async {
    final controller = TextEditingController(text: column);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename column'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'e.g. Morning food'),
          onSubmitted: (_) => Navigator.pop(context, controller.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty && name.trim() != column) {
      await _repo.renameColumn(column, name.trim());
    }
  }

  /// Tapping a column header (Week only) opens this — matches how the
  /// Manage Expense Week table offers Rename/Remove on its category headers.
  Future<void> _columnMenu(String column) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text('Rename "$column"'),
              onTap: () => Navigator.pop(context, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text('Remove "$column"'),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'rename') await _renameColumn(column);
    if (choice == 'remove') await _removeColumn(column);
  }

  Future<void> _onCellTap(DateTime date, String column) async {
    if (_repo.columnType(column) == ActivityColumnType.yesNo) {
      // Cycle: (empty) -> Yes -> No -> (empty) -> ...
      final current = _repo.getValue(date, column);
      final next = switch (current) {
        '' => 'Yes',
        'Yes' => 'No',
        _ => '',
      };
      await _repo.setValue(date, column, next);
      return;
    }
    if (_repo.columnType(column) == ActivityColumnType.time) {
      final current = _parseTime(_repo.getValue(date, column));
      if (!mounted) return;
      final picked = await showTimePicker(
        context: context,
        initialTime: current ?? TimeOfDay.now(),
      );
      if (picked != null) {
        await _repo.setValue(date, column, _formatTime(picked));
      }
      return;
    }
    if (_repo.columnType(column) == ActivityColumnType.hour) {
      final current = _parseHours(_repo.getValue(date, column));
      if (!mounted) return;
      final picked = await showDialog<double>(
        context: context,
        builder: (context) => _HourMinutePickerDialog(
          title: column,
          initialHours: current?.$1 ?? 0,
          initialMinutes: current?.$2 ?? 0,
        ),
      );
      if (picked != null) {
        await _repo.setValue(date, column, _formatHours(picked));
      }
      return;
    }
    if (_repo.columnType(column) == ActivityColumnType.voice) {
      final currentPath = _repo.getValue(date, column);
      final result = await showDialog<VoiceClipResult>(
        context: context,
        builder: (context) => _VoiceCellDialog(
          title: column,
          initialClipPath: currentPath.isEmpty ? null : currentPath,
        ),
      );
      if (result == null) return; // cancelled — clip untouched
      if (result.removed) {
        await ActivityVoiceService.instance.deleteClip(currentPath);
        await _repo.setValue(date, column, '');
      } else if (result.isNew && result.path != null) {
        final stablePath =
            await ActivityVoiceService.instance.adopt(result.path!);
        if (currentPath.isNotEmpty) {
          await ActivityVoiceService.instance.deleteClip(currentPath);
        }
        await _repo.setValue(date, column, stablePath);
      }
      // Otherwise the existing clip was left untouched — nothing to save.
      return;
    }
    final controller =
        TextEditingController(text: _repo.getValue(date, column));
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(column),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'e.g. Idli or 80%'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (value != null) {
      await _repo.setValue(date, column, value.trim());
    }
  }

  /// Month/Year are read-only, so a Voice cell there has no edit dialog to
  /// fall back on for playback — this is the only way to hear a clip
  /// recorded back in Week once you're looking at the rollup views.
  Future<void> _playVoiceCell(String column, String clipPath) {
    if (clipPath.isEmpty) return Future.value();
    return showDialog<void>(
      context: context,
      builder: (context) =>
          _VoicePlaybackDialog(title: column, clipPath: clipPath),
    );
  }

  /// Fixed-format (locale-independent) "8:30 AM" so a stored value can be
  /// parsed back into a TimeOfDay when the cell is reopened.
  String _formatTime(TimeOfDay t) {
    final hour = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    final minute = t.minute.toString().padLeft(2, '0');
    final period = t.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }

  static final RegExp _timeRegex =
      RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$', caseSensitive: false);

  TimeOfDay? _parseTime(String value) {
    final m = _timeRegex.firstMatch(value.trim());
    if (m == null) return null;
    var hour = int.parse(m.group(1)!) % 12;
    if (m.group(3)!.toUpperCase() == 'PM') hour += 12;
    return TimeOfDay(hour: hour, minute: int.parse(m.group(2)!));
  }

  /// Stored as a plain decimal ("7.5") so the existing numeric stats/goal
  /// logic (which just does double.tryParse) keeps working unmodified.
  String _formatHours(double hours) {
    final rounded = (hours * 100).round() / 100;
    return rounded == rounded.roundToDouble()
        ? rounded.toInt().toString()
        : rounded.toString();
  }

  /// (hours, minutes) for pre-filling the picker when a cell is reopened.
  (int, int)? _parseHours(String value) {
    final n = double.tryParse(value.trim());
    if (n == null) return null;
    final totalMinutes = (n * 60).round();
    return (totalMinutes ~/ 60, totalMinutes % 60);
  }

  List<MapEntry<String, String>> _noteEntriesForExport() {
    if (widget.period == ActivityPeriod.weekly) {
      final note = _repo.getWeekNote(_weekStart);
      return note.isEmpty ? [] : [MapEntry(_periodRangeLabel, note)];
    }
    final notes = _repo.weekNotesBetween(_rangeStart, _rangeEnd);
    return notes.entries
        .map((e) => MapEntry(_weekLabel(e.key), e.value))
        .toList();
  }

  String _weekLabel(DateTime weekStart) {
    final end = weekStart.add(const Duration(days: 6));
    return '${weekStart.day}/${weekStart.month} – ${end.day}/${end.month}';
  }

  Future<void> _download() async {
    final columns = _repo.columns;
    final notes = _noteEntriesForExport();
    if (columns.isEmpty && notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Add a column or a note before downloading.')),
      );
      return;
    }
    await ActivityCsvExport.share(
      period: widget.period,
      rangeStart: _rangeStart,
      rangeEnd: _rangeEnd,
      columns: columns,
      rowLabels: _rowLabels,
      rowValues: _exportRowValues(columns),
      notes: notes,
    );
  }

  Future<void> _importCsv() async {
    final controller = TextEditingController();
    final csv = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import CSV'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
                'Paste CSV with a "Date" column (e.g. 2026-01-31) followed '
                'by one column per tracker column. Unknown columns are '
                'created automatically.'),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) controller.text = data!.text!;
              },
              icon: const Icon(Icons.content_paste),
              label: const Text('Paste from clipboard'),
            ),
            TextField(
              controller: controller,
              maxLines: 6,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              decoration: const InputDecoration(
                hintText: 'Date,Woke up early?,Morning food %\n'
                    '2026-01-31,Yes,80',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Import')),
        ],
      ),
    );
    if (csv == null || csv.trim().isEmpty) return;

    try {
      final result = await ActivityCsvImport.importCsv(csv, _repo);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Imported ${result.rows} day(s)'
              '${result.columnsCreated > 0 ? ', added ${result.columnsCreated} column(s)' : ''}.'),
        ),
      );
    } on CsvImportException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _repo.listenable(),
      builder: (context, box, _) {
        final columns = _repo.columns;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _periodRangeLabel,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.download_outlined),
                    tooltip: 'Download as CSV',
                    onPressed: _download,
                  ),
                  if (_editable)
                    IconButton(
                      icon: const Icon(Icons.upload_outlined),
                      tooltip: 'Import CSV',
                      onPressed: _importCsv,
                    ),
                  if (_editable && columns.length > 1)
                    IconButton(
                      icon: const Icon(Icons.swap_horiz),
                      tooltip: 'Reorder columns',
                      onPressed: _openReorderSheet,
                    ),
                  if (_editable)
                    IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: 'Add column',
                      onPressed: _addColumn,
                    ),
                ],
              ),
            ),
            if (!_editable)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Read-only — enter data in Week Log; it rolls up here automatically.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).hintColor),
                  ),
                ),
              ),
            Expanded(
              child: columns.isEmpty
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          children: [
                            Text(
                              _editable
                                  ? 'No columns yet.\nTap + above to add one, '
                                      'or start from a template:'
                                  : 'No columns yet.\nAdd one from Week Log first.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                      color: Theme.of(context).hintColor),
                            ),
                            if (_editable) ...[
                              const SizedBox(height: 20),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                alignment: WrapAlignment.center,
                                children: [
                                  for (final t in kTrackerTemplates)
                                    ActionChip(
                                      avatar: Icon(t.icon, size: 18),
                                      label: Text(t.name),
                                      onPressed: () => _applyTemplate(t),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : widget.period == ActivityPeriod.yearly
                      ? _YearlyAccordion(
                          months: _yearlyBreakdown(columns),
                          columns: columns,
                          onPlayVoiceCell: _playVoiceCell,
                        )
                      : _ActivityTable(
                          rowDates: _rowDates,
                          rowLabels: _rowLabels,
                          columns: columns,
                          editable: _editable,
                          values: _rowValues(columns),
                          onEditCell: _editable ? _onCellTap : null,
                          onColumnMenu: _editable ? _columnMenu : null,
                          onPlayVoiceCell: _playVoiceCell,
                        ),
            ),
            if (!_editable)
              _ReadOnlyNotesRow(entries: _noteEntriesForExport()),
          ],
        );
      },
    );
  }
}

class _ReadOnlyNotesRow extends StatelessWidget {
  final List<MapEntry<String, String>> entries;

  const _ReadOnlyNotesRow({required this.entries});

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.school_outlined, size: 20),
                const SizedBox(width: 10),
                Text('Skills learned',
                    style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
            const SizedBox(height: 6),
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.only(left: 30, top: 2),
                child: Text('${entry.key}: ${entry.value}'),
              ),
          ],
        ),
      ),
    );
  }
}

/// One month of the current year, with that month's day-by-day rows.
class _MonthBreakdown {
  final String monthName;
  final List<DateTime> rowDates;
  final List<String> rowLabels;
  final List<Map<String, String>> values;

  _MonthBreakdown({
    required this.monthName,
    required this.rowDates,
    required this.rowLabels,
    required this.values,
  });

  /// Days in this month that have at least one non-empty column value.
  int get daysWithData =>
      values.where((row) => row.values.any((v) => v.isNotEmpty)).length;
}

/// Yearly view rendered as a month-by-month accordion. Each month is a
/// collapsible tile; expanding it shows that month's full daily table —
/// the same read-only day-by-day layout as the Month Log. The current
/// month starts expanded.
class _YearlyAccordion extends StatelessWidget {
  final List<_MonthBreakdown> months;
  final List<String> columns;
  final Future<void> Function(String column, String clipPath) onPlayVoiceCell;

  const _YearlyAccordion({
    required this.months,
    required this.columns,
    required this.onPlayVoiceCell,
  });

  /// Height for a month's table: tall enough to fit every day without
  /// scrolling when the month is short, capped once it's long enough that
  /// the pinned header + internal scroll is the better fit.
  static const double _maxMonthTableHeight = 360;

  double _monthTableHeight(int dayCount) {
    final natural =
        (dayCount + 1) * _ActivityTable._rowHeight; // +1 for the header row
    return natural < _maxMonthTableHeight ? natural : _maxMonthTableHeight;
  }

  @override
  Widget build(BuildContext context) {
    final currentMonthIndex = DateTime.now().month - 1;
    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      itemCount: months.length,
      itemBuilder: (context, i) {
        final month = months[i];
        final days = month.daysWithData;
        final summary = days == 0
            ? 'No entries'
            : '$days ${days == 1 ? 'day' : 'days'} with entries';
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: i == currentMonthIndex,
            title: Text(
              month.monthName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              summary,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).hintColor,
                  ),
            ),
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            children: [
              // Bounded so the table scrolls internally (rather than the
              // header getting pushed off along with the rows) once a
              // month has more days than fit on screen at once.
              SizedBox(
                height: _monthTableHeight(month.rowDates.length),
                child: _ActivityTable(
                  rowDates: month.rowDates,
                  rowLabels: month.rowLabels,
                  columns: columns,
                  editable: false,
                  values: month.values,
                  onEditCell: null,
                  onColumnMenu: null,
                  onPlayVoiceCell: onPlayVoiceCell,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ActivityTable extends StatefulWidget {
  final List<DateTime> rowDates;
  final List<String> rowLabels;
  final List<String> columns;
  final bool editable;
  final List<Map<String, String>> values;
  final void Function(DateTime date, String column)? onEditCell;
  final void Function(String column)? onColumnMenu;

  /// Plays back a Voice column's clip — the only interaction a read-only
  /// (Month/Year) cell offers, since there's no edit dialog to fall back on
  /// there.
  final Future<void> Function(String column, String clipPath)?
      onPlayVoiceCell;

  static const double _dateColWidth = 92;
  static const double _dataColWidth = 132;
  static const double _rowHeight = 48;

  const _ActivityTable({
    required this.rowDates,
    required this.rowLabels,
    required this.columns,
    required this.editable,
    required this.values,
    required this.onEditCell,
    required this.onColumnMenu,
    this.onPlayVoiceCell,
  });

  @override
  State<_ActivityTable> createState() => _ActivityTableState();
}

class _ActivityTableState extends State<_ActivityTable> {
  // The header row and the body rows are two separate horizontal scroll
  // views (the header has to sit outside the body's vertical scroll to stay
  // pinned), so a single shared ScrollController isn't enough to keep them
  // aligned — a user drag on one never moves the other's ScrollPosition on
  // its own. These listeners mirror each one's offset onto the other.
  final _headerHController = ScrollController();
  final _bodyHController = ScrollController();
  bool _syncingH = false;

  @override
  void initState() {
    super.initState();
    _headerHController.addListener(
        () => _syncHorizontal(_headerHController, _bodyHController));
    _bodyHController.addListener(
        () => _syncHorizontal(_bodyHController, _headerHController));
  }

  void _syncHorizontal(ScrollController from, ScrollController to) {
    if (_syncingH || !to.hasClients) return;
    final offset = from.offset
        .clamp(to.position.minScrollExtent, to.position.maxScrollExtent);
    if (offset == to.offset) return;
    _syncingH = true;
    to.jumpTo(offset);
    _syncingH = false;
  }

  @override
  void dispose() {
    _headerHController.dispose();
    _bodyHController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dividerColor = Theme.of(context).dividerColor;

    // The header row stays outside the vertical scroll area below, so it
    // stays pinned at the top while the rows scroll underneath it.
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: _ActivityTable._dateColWidth,
          height: _ActivityTable._rowHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: dividerColor)),
          ),
          child: const Text('Row',
              style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: _headerHController,
            child: Row(
              children: [
                for (var i = 0; i < widget.columns.length; i++)
                  _headerCell(context, dividerColor, widget.columns[i], i),
              ],
            ),
          ),
        ),
      ],
    );

    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _ActivityTable._dateColWidth,
          child: Column(
            children: [
              for (final label in widget.rowLabels)
                Container(
                  height: _ActivityTable._rowHeight,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                          color: dividerColor.withValues(alpha: 0.3)),
                    ),
                  ),
                  child: Text(label, overflow: TextOverflow.ellipsis),
                ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: _bodyHController,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < widget.rowDates.length; i++)
                  Row(
                    children: [
                      for (final column in widget.columns)
                        _cell(context, dividerColor, i, column),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: body,
          ),
        ),
      ],
    );
  }

  /// One column header. Tapping it (Week only) opens Rename/Remove — the
  /// same "tap the header" pattern as Manage Expense's Week table. Reordering
  /// isn't done by dragging it in place — that always loses the gesture race
  /// to the row's own horizontal scroll — it's done from the separate
  /// "Reorder columns" sheet instead (see [_ReorderColumnsSheet]), which is a
  /// plain vertical list with nothing else competing for the same swipe.
  Widget _headerCell(
      BuildContext context, Color dividerColor, String column, int index) {
    return Tooltip(
      message: column,
      child: InkWell(
        onTap: (widget.editable && widget.onColumnMenu != null)
            ? () => widget.onColumnMenu!(column)
            : null,
        child: Container(
          width: _ActivityTable._dataColWidth,
          height: _ActivityTable._rowHeight,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: dividerColor)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  column,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
              if (widget.editable && widget.onColumnMenu != null)
                const Padding(
                  padding: EdgeInsets.only(left: 2),
                  child: Icon(Icons.more_vert, size: 14),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(
      BuildContext context, Color dividerColor, int rowIndex, String column) {
    final text = widget.values[rowIndex][column] ?? '';
    final columnType = ActivityRepository.instance.columnType(column);
    final isYesNo = columnType == ActivityColumnType.yesNo;
    Color? textColor;
    if (isYesNo) {
      if (text == 'Yes') textColor = Colors.green;
      if (text == 'No') textColor = Colors.red;
    }
    final isVoice = columnType == ActivityColumnType.voice;
    // For a Voice column the stored "value" is a file path, not something
    // to ever show as text — just whether a clip exists.
    final hasClip = isVoice && text.isNotEmpty;
    final displayText = text.isNotEmpty && columnType == ActivityColumnType.hour
        ? '$text h'
        : text;
    final content = Tooltip(
      // Long-press (touch) or hover (desktop/web) reveals the full value —
      // the main fix for a truncated cell like "rice kolluparupu …" that
      // otherwise has no way to be read in full, especially read-only in
      // Month/Year where there's no tap-to-edit to fall back on.
      message: isVoice
          ? (hasClip ? 'Voice clip recorded' : 'No recording')
          : (displayText.isEmpty ? '—' : displayText),
      child: Container(
        width: _ActivityTable._dataColWidth,
        height: _ActivityTable._rowHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: dividerColor.withValues(alpha: 0.3)),
          ),
        ),
        child: isVoice
            // Every cell in a Voice column shows the mic, recorded or not,
            // so it's obvious at a glance that tapping it means speaking
            // rather than typing. The path itself is never shown as text.
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    hasClip ? Icons.mic : Icons.mic_none,
                    size: 16,
                    color: hasClip
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).hintColor,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    hasClip ? 'Recorded' : '—',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              )
            : Text(
                displayText.isEmpty ? '—' : displayText,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: textColor != null
                    ? TextStyle(color: textColor, fontWeight: FontWeight.w600)
                    : null,
              ),
      ),
    );
    if (widget.editable && widget.onEditCell != null) {
      return InkWell(
        onTap: () => widget.onEditCell!(widget.rowDates[rowIndex], column),
        child: content,
      );
    }
    // Read-only (Month/Year): the one thing still worth tapping is a
    // recorded Voice cell, to hear it — everything else here is look-only.
    if (isVoice && hasClip && widget.onPlayVoiceCell != null) {
      return InkWell(
        onTap: () => widget.onPlayVoiceCell!(column, text),
        child: content,
      );
    }
    return content;
  }
}

/// A plain vertical drag-to-reorder list for the Week table's columns —
/// deliberately its own list rather than a drag-in-place header, since a
/// vertical reorder here has nothing else fighting it for the same swipe
/// (unlike dragging a header sideways inside a row that also scrolls
/// sideways, where the scroll reliably wins the gesture).
class _ReorderColumnsSheet extends StatelessWidget {
  final ActivityRepository repo;

  const _ReorderColumnsSheet({required this.repo});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: ValueListenableBuilder(
        valueListenable: repo.listenable(),
        builder: (context, box, _) {
          final columns = repo.columns;
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reorder columns',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        'Drag a column by its handle to change the order it '
                        'appears in.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Theme.of(context).hintColor),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: columns.length,
                    itemBuilder: (context, i) => ListTile(
                      key: ValueKey(columns[i]),
                      title: Text(columns[i]),
                      trailing: ReorderableDragStartListener(
                        index: i,
                        child: Icon(Icons.drag_handle,
                            color: Theme.of(context).hintColor),
                      ),
                    ),
                    // ignore: deprecated_member_use
                    onReorder: (oldIndex, newIndex) {
                      if (newIndex > oldIndex) newIndex -= 1;
                      repo.reorderColumns(oldIndex, newIndex);
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A day's cell for a [ActivityColumnType.voice] column — records an actual
/// voice clip for that row (played back later, not transcribed), reusing
/// the same record/preview/re-record/delete control reminders use for their
/// voice alert clips.
class _VoiceCellDialog extends StatefulWidget {
  final String title;
  final String? initialClipPath;

  const _VoiceCellDialog({required this.title, required this.initialClipPath});

  @override
  State<_VoiceCellDialog> createState() => _VoiceCellDialogState();
}

class _VoiceCellDialogState extends State<_VoiceCellDialog> {
  VoiceClipResult? _result;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: VoiceRecorderField(
        initialClipPath: widget.initialClipPath,
        onChanged: (r) => _result = r,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _result),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Playback-only — used for a Voice cell in the read-only Month/Year views,
/// where there's no record/edit dialog to offer a "Play" button from.
/// Starts playing as soon as it opens.
class _VoicePlaybackDialog extends StatefulWidget {
  final String title;
  final String clipPath;

  const _VoicePlaybackDialog(
      {required this.title, required this.clipPath});

  @override
  State<_VoicePlaybackDialog> createState() => _VoicePlaybackDialogState();
}

class _VoicePlaybackDialogState extends State<_VoicePlaybackDialog> {
  final _player = AudioPlayer();
  bool _playing = false;
  bool _missing = false;
  StreamSubscription<void>? _done;

  @override
  void initState() {
    super.initState();
    _done = _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
    _play();
  }

  @override
  void dispose() {
    _done?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    if (!File(widget.clipPath).existsSync()) {
      setState(() => _missing = true);
      return;
    }
    await _player.play(DeviceFileSource(widget.clipPath));
    if (mounted) setState(() => _playing = true);
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.stop();
      if (mounted) setState(() => _playing = false);
    } else {
      await _play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: _missing
          ? Text(
              "This clip couldn't be found on the device.",
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton.filledTonal(
                  iconSize: 32,
                  onPressed: _toggle,
                  icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
                ),
                const SizedBox(width: 16),
                const Expanded(child: Text('Recorded voice clip')),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _NewColumnData {
  final String name;
  final ActivityColumnType type;

  _NewColumnData(this.name, this.type);
}

class _AddColumnDialog extends StatefulWidget {
  final TextEditingController controller;

  const _AddColumnDialog({required this.controller});

  @override
  State<_AddColumnDialog> createState() => _AddColumnDialogState();
}

class _AddColumnDialogState extends State<_AddColumnDialog> {
  ActivityColumnType _type = ActivityColumnType.text;
  final _voice = VoiceInputService.instance;
  bool _listening = false;

  @override
  void dispose() {
    if (_listening) _voice.cancel();
    super.dispose();
  }

  Future<void> _toggleVoice() async {
    if (_listening) {
      await _voice.stop();
      return;
    }
    setState(() {
      _listening = true;
      widget.controller.clear();
    });
    final result = await _voice.listenOnce(
      onPartial: (text) {
        if (mounted) widget.controller.text = text;
      },
    );
    if (!mounted) return;
    setState(() => _listening = false);
    if (result.isSuccess && result.text != null) {
      widget.controller.text = result.text!;
    } else if (result.failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(switch (result.failure!) {
          VoiceListenFailure.unavailable =>
            'No microphone / speech recognizer available.',
          VoiceListenFailure.onDeviceUnsupported =>
            "On-device voice typing isn't set up — turn it on in "
                'Settings → System → Languages → On-device recognition.',
          VoiceListenFailure.noSpeech => "Didn't catch that — try again.",
          VoiceListenFailure.error => 'Voice input hit an error.',
        }),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Add column'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: widget.controller,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: _listening
                  ? 'Listening…'
                  : switch (_type) {
                      ActivityColumnType.yesNo =>
                        'e.g. Have you woken up today?',
                      ActivityColumnType.time =>
                        'e.g. What time did you wake up?',
                      ActivityColumnType.hour =>
                        'e.g. How many hours did you sleep?',
                      ActivityColumnType.voice =>
                        'e.g. Morning food (spoken each day)',
                      ActivityColumnType.text => 'e.g. Morning food %',
                    },
              suffixIcon: IconButton(
                tooltip: _listening ? 'Stop' : 'Speak the column name',
                onPressed: _toggleVoice,
                icon: Icon(
                  _listening ? Icons.mic : Icons.mic_none,
                  color: _listening ? scheme.primary : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in const {
                ActivityColumnType.text: ('Text', Icons.short_text),
                ActivityColumnType.yesNo: (
                  'Yes / No',
                  Icons.toggle_on_outlined
                ),
                ActivityColumnType.time: ('Time', Icons.access_time),
                ActivityColumnType.hour: (
                  'Hour',
                  Icons.hourglass_bottom_outlined
                ),
                ActivityColumnType.voice: ('Voice', Icons.mic_outlined),
              }.entries)
                ChoiceChip(
                  avatar: Icon(entry.value.$2, size: 18),
                  label: Text(entry.value.$1),
                  selected: _type == entry.key,
                  onSelected: (sel) {
                    if (sel) setState(() => _type = entry.key);
                  },
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
              context, _NewColumnData(widget.controller.text, _type)),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

/// Pick a duration as hours + minutes (rather than typing a number) — used
/// for [ActivityColumnType.hour] cells. Returns the combined value in hours.
class _HourMinutePickerDialog extends StatefulWidget {
  final String title;
  final int initialHours;
  final int initialMinutes;

  const _HourMinutePickerDialog({
    required this.title,
    required this.initialHours,
    required this.initialMinutes,
  });

  @override
  State<_HourMinutePickerDialog> createState() =>
      _HourMinutePickerDialogState();
}

class _HourMinutePickerDialogState extends State<_HourMinutePickerDialog> {
  late int _hours;
  late int _minutes;

  static const _minuteChoices = [0, 15, 30, 45];

  @override
  void initState() {
    super.initState();
    _hours = widget.initialHours.clamp(0, 23);
    // Snap to the nearest offered quarter-hour.
    _minutes = _minuteChoices.reduce((a, b) =>
        (widget.initialMinutes - a).abs() < (widget.initialMinutes - b).abs()
            ? a
            : b);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _hours,
              decoration: const InputDecoration(labelText: 'Hours'),
              items: [
                for (var h = 0; h <= 23; h++)
                  DropdownMenuItem(value: h, child: Text('$h')),
              ],
              onChanged: (v) => setState(() => _hours = v ?? _hours),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _minutes,
              decoration: const InputDecoration(labelText: 'Minutes'),
              items: [
                for (final m in _minuteChoices)
                  DropdownMenuItem(value: m, child: Text('$m')),
              ],
              onChanged: (v) => setState(() => _minutes = v ?? _minutes),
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
          onPressed: () => Navigator.pop(context, _hours + _minutes / 60.0),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
