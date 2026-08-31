import 'package:flutter/material.dart';

import '../services/activity_csv_export.dart';
import '../services/activity_repository.dart';
import '../services/tracker_templates.dart';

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

  DateTime get _weekStart =>
      _today.subtract(Duration(days: _today.weekday - 1));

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
            .map((d) => '${_weekdayShortNames[d.weekday - 1]} ${d.day}/${d.month}')
            .toList();
      case ActivityPeriod.monthly:
        return _rowDates
            .map((d) => '${_weekdayShortNames[d.weekday - 1]} ${d.day}')
            .toList();
      case ActivityPeriod.yearly:
        return _rowDates.map((d) => _monthNames[d.month - 1]).toList();
    }
  }

  /// Row -> column -> value. For weekly/monthly this is a direct read of
  /// each day; for yearly each cell joins that month's non-empty days.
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
              c: List.generate(daysInMonth,
                      (i) => _repo.getValue(
                          DateTime(monthStart.year, monthStart.month, i + 1),
                          c))
                  .where((v) => v.isNotEmpty)
                  .join('; '),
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
    final added = template.columns
        .where((c) => !_repo.columns.contains(c.name))
        .length;
    await template.applyTo(_repo);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added $added column(s) from ${template.name}')),
      );
    }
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
    final controller = TextEditingController(text: _repo.getValue(date, column));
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

  Future<void> _editWeekNote() async {
    final controller = TextEditingController(text: _repo.getWeekNote(_weekStart));
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('What skill did you learn this week?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration:
              const InputDecoration(hintText: 'e.g. Flutter animations'),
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
      await _repo.setWeekNote(_weekStart, value.trim());
    }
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
      rowValues: _rowValues(columns),
      notes: notes,
    );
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
                        )
                      : _ActivityTable(
                          rowDates: _rowDates,
                          rowLabels: _rowLabels,
                          columns: columns,
                          editable: _editable,
                          values: _rowValues(columns),
                          onEditCell: _editable ? _onCellTap : null,
                          onRemoveColumn: _editable ? _removeColumn : null,
                        ),
            ),
            if (_editable)
              _NoteRow(
                question: 'What skill did you learn this week?',
                value: _repo.getWeekNote(_weekStart),
                onTap: _editWeekNote,
              )
            else
              _ReadOnlyNotesRow(entries: _noteEntriesForExport()),
          ],
        );
      },
    );
  }
}

class _NoteRow extends StatelessWidget {
  final String question;
  final String value;
  final VoidCallback onTap;

  const _NoteRow(
      {required this.question, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).dividerColor),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.school_outlined, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(question,
                        style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 2),
                    Text(
                      value.isEmpty ? 'Tap to add' : value,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: value.isEmpty
                                ? Theme.of(context).hintColor
                                : null,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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
                Text('Skills learned', style: Theme.of(context).textTheme.labelLarge),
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
  int get daysWithData => values
      .where((row) => row.values.any((v) => v.isNotEmpty))
      .length;
}

/// Yearly view rendered as a month-by-month accordion. Each month is a
/// collapsible tile; expanding it shows that month's full daily table —
/// the same read-only day-by-day layout as the Month Log. The current
/// month starts expanded.
class _YearlyAccordion extends StatelessWidget {
  final List<_MonthBreakdown> months;
  final List<String> columns;

  const _YearlyAccordion({required this.months, required this.columns});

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
              _ActivityTable(
                rowDates: month.rowDates,
                rowLabels: month.rowLabels,
                columns: columns,
                editable: false,
                values: month.values,
                onEditCell: null,
                onRemoveColumn: null,
                scrollable: false,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ActivityTable extends StatelessWidget {
  final List<DateTime> rowDates;
  final List<String> rowLabels;
  final List<String> columns;
  final bool editable;
  final List<Map<String, String>> values;
  final void Function(DateTime date, String column)? onEditCell;
  final void Function(String column)? onRemoveColumn;

  /// When false, the table lays out at its natural height with no internal
  /// vertical scroll — used inside the yearly accordion, where the enclosing
  /// list already scrolls.
  final bool scrollable;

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
    required this.onRemoveColumn,
    this.scrollable = true,
  });

  @override
  Widget build(BuildContext context) {
    final dividerColor = Theme.of(context).dividerColor;

    final table = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _dateColWidth,
            child: Column(
              children: [
                Container(
                  height: _rowHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: dividerColor)),
                  ),
                  child: const Text('Row',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                for (final label in rowLabels)
                  Container(
                    height: _rowHeight,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom:
                            BorderSide(color: dividerColor.withValues(alpha: 0.3)),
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (final column in columns)
                        Container(
                          width: _dataColWidth,
                          height: _rowHeight,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border(
                                bottom: BorderSide(color: dividerColor)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  column,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              if (editable && onRemoveColumn != null)
                                InkWell(
                                  onTap: () => onRemoveColumn!(column),
                                  child: const Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: Icon(Icons.close, size: 16),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  for (var i = 0; i < rowDates.length; i++)
                    Row(
                      children: [
                        for (final column in columns)
                          _cell(context, dividerColor, i, column),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
    );

    if (!scrollable) return table;
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: table,
    );
  }

  Widget _cell(
      BuildContext context, Color dividerColor, int rowIndex, String column) {
    final text = values[rowIndex][column] ?? '';
    final isYesNo =
        ActivityRepository.instance.columnType(column) == ActivityColumnType.yesNo;
    Color? textColor;
    if (isYesNo) {
      if (text == 'Yes') textColor = Colors.green;
      if (text == 'No') textColor = Colors.red;
    }
    final content = Container(
      width: _dataColWidth,
      height: _rowHeight,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: dividerColor.withValues(alpha: 0.3)),
        ),
      ),
      child: Text(
        text.isEmpty ? '—' : text,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: textColor != null
            ? TextStyle(color: textColor, fontWeight: FontWeight.w600)
            : null,
      ),
    );
    if (!editable || onEditCell == null) return content;
    return InkWell(
      onTap: () => onEditCell!(rowDates[rowIndex], column),
      child: content,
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

  @override
  Widget build(BuildContext context) {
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
              hintText: _type == ActivityColumnType.yesNo
                  ? 'e.g. Have you woken up today?'
                  : 'e.g. Morning food %',
            ),
          ),
          const SizedBox(height: 16),
          SegmentedButton<ActivityColumnType>(
            segments: const [
              ButtonSegment(
                value: ActivityColumnType.text,
                label: Text('Text'),
                icon: Icon(Icons.short_text),
              ),
              ButtonSegment(
                value: ActivityColumnType.yesNo,
                label: Text('Yes / No'),
                icon: Icon(Icons.toggle_on_outlined),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (selection) =>
                setState(() => _type = selection.first),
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
