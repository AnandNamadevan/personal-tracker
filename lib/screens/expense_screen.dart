import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/expense_categories.dart';
import '../services/expense_csv.dart';
import '../services/expense_repository.dart';
import '../services/money_format.dart';
import '../services/settings_repository.dart';
import '../widgets/gradient_decor.dart';
import 'expense_insights_screen.dart';

const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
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

/// One Week / Month / Year view of the expense tracker. Only Week is
/// editable — Month and Year are read-only rollups of that day-level data.
/// Each view can be paged back and forward in time.
class ExpenseView extends StatefulWidget {
  final ExpensePeriod period;
  const ExpenseView({super.key, required this.period});

  @override
  State<ExpenseView> createState() => _ExpenseViewState();
}

class _ExpenseViewState extends State<ExpenseView> {
  final _repo = ExpenseRepository.instance;

  /// 0 = current period, -1 = previous, +1 = next…
  int _offset = 0;

  bool get _editable => widget.period == ExpensePeriod.weekly;

  DateTime get _realToday {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime get _currentWeekStart {
    final ws = SettingsRepository.instance.weekStart;
    return _realToday.subtract(Duration(days: (_realToday.weekday - ws) % 7));
  }

  DateTime get _rangeStart => switch (widget.period) {
        ExpensePeriod.weekly =>
          _currentWeekStart.add(Duration(days: _offset * 7)),
        ExpensePeriod.monthly =>
          DateTime(_realToday.year, _realToday.month + _offset, 1),
        ExpensePeriod.yearly => DateTime(_realToday.year + _offset, 1, 1),
      };

  DateTime get _rangeEnd => switch (widget.period) {
        ExpensePeriod.weekly => _rangeStart.add(const Duration(days: 6)),
        ExpensePeriod.monthly =>
          DateTime(_rangeStart.year, _rangeStart.month + 1, 0),
        ExpensePeriod.yearly => DateTime(_rangeStart.year, 12, 31),
      };

  DateTime get _prevStart => switch (widget.period) {
        ExpensePeriod.weekly => _rangeStart.subtract(const Duration(days: 7)),
        ExpensePeriod.monthly =>
          DateTime(_rangeStart.year, _rangeStart.month - 1, 1),
        ExpensePeriod.yearly => DateTime(_rangeStart.year - 1, 1, 1),
      };

  DateTime get _prevEnd => _rangeStart.subtract(const Duration(days: 1));

  String get _rangeLabel => switch (widget.period) {
        ExpensePeriod.weekly =>
          '${_rangeStart.day}/${_rangeStart.month} – ${_rangeEnd.day}/${_rangeEnd.month}',
        ExpensePeriod.monthly =>
          '${_monthNames[_rangeStart.month - 1]} ${_rangeStart.year}',
        ExpensePeriod.yearly => '${_rangeStart.year}',
      };

  String get _totalLabel => switch (_offset) {
        0 => switch (widget.period) {
            ExpensePeriod.weekly => 'Spent this week',
            ExpensePeriod.monthly => 'Spent this month',
            ExpensePeriod.yearly => 'Spent this year',
          },
        _ => 'Spent ($_rangeLabel)',
      };

  List<DateTime> get _rowDates => switch (widget.period) {
        ExpensePeriod.weekly =>
          List.generate(7, (i) => _rangeStart.add(Duration(days: i))),
        ExpensePeriod.monthly => List.generate(_rangeEnd.day,
            (i) => DateTime(_rangeStart.year, _rangeStart.month, i + 1)),
        ExpensePeriod.yearly =>
          List.generate(12, (i) => DateTime(_rangeStart.year, i + 1, 1)),
      };

  String _rowLabel(DateTime d) => switch (widget.period) {
        ExpensePeriod.weekly =>
          '${_weekdayShort[d.weekday - 1]} ${d.day}/${d.month}',
        ExpensePeriod.monthly => '${_weekdayShort[d.weekday - 1]} ${d.day}',
        ExpensePeriod.yearly => _monthNames[d.month - 1],
      };

  double _cellValue(DateTime rowDate, String column) {
    if (widget.period != ExpensePeriod.yearly) {
      return _repo.amount(rowDate, column);
    }
    final monthEnd = DateTime(rowDate.year, rowDate.month + 1, 0);
    return _repo.columnBetween(column, rowDate, monthEnd);
  }

  // ---- actions ----

  Future<void> _addColumn() async {
    final name = await _textDialog(
      title: 'New expense category',
      hint: 'e.g. Tea, Dress, Fuel',
      action: 'Add',
    );
    if (name != null && name.trim().isNotEmpty) {
      await _repo.addColumn(name.trim());
    }
  }

  Future<void> _applyPreset(ExpensePreset preset) async {
    for (final c in preset.categories) {
      await _repo.addColumn(c);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Added ${preset.categories.length} categories')),
      );
    }
  }

  Future<void> _renameColumn(String column) async {
    final name = await _textDialog(
      title: 'Rename category',
      hint: column,
      initial: column,
      action: 'Rename',
    );
    if (name != null && name.trim().isNotEmpty && name.trim() != column) {
      await _repo.renameColumn(column, name.trim());
    }
  }

  Future<void> _removeColumn(String column) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove category?'),
        content:
            Text('This removes "$column" and every amount saved under it.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) await _repo.removeColumn(column);
  }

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

  Future<void> _editCell(DateTime date, String column) async {
    final controller = TextEditingController();
    final current = _repo.amount(date, column);
    final mode = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$column · ${_rowLabel(date)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (current > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Already saved: ${formatMoney(current)}',
                    style: TextStyle(color: Theme.of(context).hintColor)),
              ),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: InputDecoration(
                prefixText: '${SettingsRepository.instance.currencySymbol} ',
                hintText: '0',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          if (current > 0)
            TextButton(
                onPressed: () => Navigator.pop(context, 'add'),
                child: const Text('Add to it')),
          FilledButton(
              onPressed: () => Navigator.pop(context, 'set'),
              child: const Text('Set')),
        ],
      ),
    );
    if (mode == null) return;
    final entered = double.tryParse(controller.text.trim());
    if (entered == null) return;
    if (mode == 'add') {
      await _repo.addToAmount(date, column, entered);
    } else {
      await _repo.setAmount(date, column, entered.toString());
    }
  }

  Future<void> _clearCell(DateTime date, String column) async {
    if (_repo.amount(date, column) == 0) return;
    await _repo.setAmount(date, column, '');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cleared $column · ${_rowLabel(date)}')),
      );
    }
  }

  Future<void> _setBudget() async {
    final controller = TextEditingController(
        text: _repo.monthlyBudget?.toStringAsFixed(0) ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Monthly budget'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          decoration: InputDecoration(
            prefixText: '${SettingsRepository.instance.currencySymbol} ',
            hintText: 'Leave blank to remove',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (value == null) return;
    await _repo.setMonthlyBudget(double.tryParse(value.trim()));
  }

  Future<void> _pickCurrency() async {
    final symbol = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            for (final s in kCurrencySymbols)
              ListTile(
                title: Text(s, style: const TextStyle(fontSize: 18)),
                trailing: s == SettingsRepository.instance.currencySymbol
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, s),
              ),
          ],
        ),
      ),
    );
    if (symbol != null) {
      await SettingsRepository.instance.setCurrencySymbol(symbol);
    }
  }

  Future<void> _exportCsv() async {
    if (_repo.columns.isEmpty) {
      _snack('Add a category first.');
      return;
    }
    await ExpenseCsv.share(_repo);
  }

  Future<void> _importCsv() async {
    final csv = await _pasteDialog(
      title: 'Import expense CSV',
      body: 'Paste a CSV with a "Date" column (YYYY-MM-DD) followed by one '
          'column per category. New categories are created automatically.',
      hint: 'Date,Tea,Dress\n2026-09-07,10,300',
    );
    if (csv == null || csv.trim().isEmpty) return;
    try {
      final r = await ExpenseCsv.import(csv, _repo);
      _snack('Imported ${r.rows} day(s)'
          '${r.categoriesCreated > 0 ? ', added ${r.categoriesCreated} category(ies)' : ''}.');
    } on ExpenseCsvException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _shareSummary() async {
    final total = _repo.totalBetween(_rangeStart, _rangeEnd);
    final rows = [
      for (final c in _repo.columns)
        (c, _repo.columnBetween(c, _rangeStart, _rangeEnd)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final buffer = StringBuffer('$_rangeLabel · spent ${formatMoney(total)}');
    for (final (name, amt) in rows.take(5)) {
      if (amt > 0) buffer.write('\n• $name: ${formatMoney(amt)}');
    }
    await Share.share(buffer.toString(), subject: 'Expense summary');
  }

  /// Opens the vertical "Reorder categories" list (Week is the only editable
  /// view — Month/Year are read-only rollups of this same data). Moving a
  /// category here moves its whole day-by-day line with it, since every row
  /// renders by iterating this same ordered list. The Total column is always
  /// last and isn't part of the reorder.
  Future<void> _openReorderSheet() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // A drag-to-dismiss sheet competes with (and, right at the top of the
      // list, always wins against) the reorder list's own drag.
      enableDrag: false,
      builder: (context) => _ReorderCategoriesSheet(repo: _repo),
    );
  }

  void _openInsights() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ExpenseInsightsScreen(
        periodLabel: _rangeLabel,
        rangeStart: _rangeStart,
        rangeEnd: _rangeEnd,
        prevStart: _prevStart,
        prevEnd: _prevEnd,
      ),
    ));
  }

  // ---- small dialog helpers ----

  Future<String?> _textDialog({
    required String title,
    required String hint,
    String? initial,
    required String action,
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (_) => Navigator.pop(context, controller.text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: Text(action)),
        ],
      ),
    );
  }

  Future<String?> _pasteDialog(
      {required String title, required String body, required String hint}) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(body),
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
              decoration: InputDecoration(
                  hintText: hint, border: const OutlineInputBorder()),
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
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _repo.listenable(),
      builder: (context, box, _) {
        return ValueListenableBuilder(
          valueListenable: SettingsRepository.instance.listenable(),
          builder: (context, _, __) {
            final columns = [..._repo.columns, ExpenseRepository.totalColumn];
            final periodTotal = _repo.totalBetween(_rangeStart, _rangeEnd);
            final hasCategories = _repo.columns.isNotEmpty;
            return Column(
              children: [
                _header(hasCategories),
                if (!_editable)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Read-only — enter amounts in the Week view.',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Theme.of(context).hintColor),
                      ),
                    ),
                  ),
                Expanded(
                  child: !hasCategories
                      ? _EmptyExpense(
                          editable: _editable,
                          onAdd: _addColumn,
                          onPreset: _applyPreset,
                        )
                      : widget.period == ExpensePeriod.yearly
                          ? _YearlyExpenseAccordion(
                              year: _rangeStart.year,
                              columns: columns,
                              repo: _repo,
                            )
                          : _ExpenseTable(
                              rowDates: _rowDates,
                              rowLabels: [
                                for (final d in _rowDates) _rowLabel(d)
                              ],
                              columns: columns,
                              editable: _editable,
                              today: _realToday,
                              showTodayHighlight: true,
                              valueFor: _cellValue,
                              onEditCell: _editable ? _editCell : null,
                              onClearCell: _editable ? _clearCell : null,
                              onColumnMenu: _editable ? _columnMenu : null,
                            ),
                ),
                _TotalBanner(
                  label: _totalLabel,
                  amount: periodTotal,
                  budget: widget.period == ExpensePeriod.monthly
                      ? _repo.monthlyBudget
                      : null,
                  // Only the Week view has the "Add expense" FAB floating
                  // over this banner's corner — Month/Year don't need the
                  // extra clearance.
                  reserveFabSpace: widget.period == ExpensePeriod.weekly,
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _header(bool hasCategories) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 4, 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Previous',
            onPressed: () => setState(() => _offset -= 1),
          ),
          Expanded(
            child: GestureDetector(
              onTap: _offset == 0 ? null : () => setState(() => _offset = 0),
              child: Text(
                _rangeLabel,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Next',
            onPressed: () => setState(() => _offset += 1),
          ),
          if (hasCategories)
            IconButton(
              icon: const Icon(Icons.pie_chart_outline),
              tooltip: 'Insights',
              onPressed: _openInsights,
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              switch (v) {
                case 'add':
                  _addColumn();
                case 'reorder':
                  _openReorderSheet();
                case 'budget':
                  _setBudget();
                case 'currency':
                  _pickCurrency();
                case 'export':
                  _exportCsv();
                case 'import':
                  _importCsv();
                case 'share':
                  _shareSummary();
              }
            },
            itemBuilder: (context) => [
              if (_editable)
                const PopupMenuItem(value: 'add', child: Text('Add category')),
              if (_editable && _repo.columns.length > 1)
                const PopupMenuItem(
                    value: 'reorder', child: Text('Reorder categories…')),
              const PopupMenuItem(
                  value: 'budget', child: Text('Monthly budget…')),
              const PopupMenuItem(
                  value: 'currency', child: Text('Currency symbol…')),
              if (_editable)
                const PopupMenuItem(value: 'import', child: Text('Import CSV')),
              const PopupMenuItem(value: 'export', child: Text('Export CSV')),
              const PopupMenuItem(value: 'share', child: Text('Share summary')),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyExpense extends StatelessWidget {
  final bool editable;
  final VoidCallback onAdd;
  final void Function(ExpensePreset) onPreset;
  const _EmptyExpense({
    required this.editable,
    required this.onAdd,
    required this.onPreset,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            const SizedBox(height: 8),
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.account_balance_wallet_outlined,
                  size: 46, color: scheme.primary),
            ),
            const SizedBox(height: 16),
            Text('No categories yet',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              editable
                  ? 'Add a category, then tap a day to enter what you spent.'
                  : 'Add categories and amounts in the Week view first.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
            if (editable) ...[
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: const Text('Add category'),
              ),
              const SizedBox(height: 24),
              Text('or start from a pack',
                  style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  for (final p in kExpensePresets)
                    ActionChip(
                      avatar: Icon(p.icon, size: 18),
                      label: Text(p.name),
                      onPressed: () => onPreset(p),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Yearly view rendered as a month-by-month accordion, same as the Activity
/// Tracker's Year tab — each month is a collapsible tile; expanding it shows
/// that month's full day-by-day spending table. The current month starts
/// expanded (only when viewing the current year).
class _YearlyExpenseAccordion extends StatelessWidget {
  final int year;
  final List<String> columns;
  final ExpenseRepository repo;

  const _YearlyExpenseAccordion({
    required this.year,
    required this.columns,
    required this.repo,
  });

  /// Height for a month's table: tall enough to fit every day without
  /// scrolling when the month is short, capped once it's long enough that
  /// the pinned header + internal scroll is the better fit.
  static const double _maxMonthTableHeight = 360;

  double _monthTableHeight(int dayCount) {
    final natural =
        (dayCount + 1) * _ExpenseTable._rowHeight; // +1 for the header row
    return natural < _maxMonthTableHeight ? natural : _maxMonthTableHeight;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final currentMonthIndex = now.year == year ? now.month - 1 : -1;
    return ListView.builder(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      itemCount: 12,
      itemBuilder: (context, i) {
        final monthStart = DateTime(year, i + 1, 1);
        final monthEnd = DateTime(year, i + 2, 0);
        final rowDates =
            List.generate(monthEnd.day, (d) => DateTime(year, i + 1, d + 1));
        final monthTotal = repo.totalBetween(monthStart, monthEnd);
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: i == currentMonthIndex,
            title: Text(
              _monthNames[i],
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              monthTotal == 0 ? 'No spending' : formatMoney(monthTotal),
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
                height: _monthTableHeight(rowDates.length),
                child: _ExpenseTable(
                  rowDates: rowDates,
                  rowLabels: [
                    for (final d in rowDates)
                      '${_weekdayShort[d.weekday - 1]} ${d.day}',
                  ],
                  columns: columns,
                  editable: false,
                  today: now,
                  showTodayHighlight: true,
                  valueFor: repo.amount,
                  onEditCell: null,
                  onClearCell: null,
                  onColumnMenu: null,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ExpenseTable extends StatefulWidget {
  final List<DateTime> rowDates;
  final List<String> rowLabels;
  final List<String> columns;
  final bool editable;
  final DateTime today;
  final bool showTodayHighlight;
  final double Function(DateTime rowDate, String column) valueFor;
  final void Function(DateTime date, String column)? onEditCell;
  final void Function(DateTime date, String column)? onClearCell;
  final void Function(String column)? onColumnMenu;

  const _ExpenseTable({
    required this.rowDates,
    required this.rowLabels,
    required this.columns,
    required this.editable,
    required this.today,
    required this.showTodayHighlight,
    required this.valueFor,
    required this.onEditCell,
    required this.onClearCell,
    required this.onColumnMenu,
  });

  static const double _dateColWidth = 92;
  static const double _dataColWidth = 116;
  static const double _rowHeight = 48;

  @override
  State<_ExpenseTable> createState() => _ExpenseTableState();
}

class _ExpenseTableState extends State<_ExpenseTable> {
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

  bool _isToday(DateTime d) =>
      widget.showTodayHighlight &&
      d.year == widget.today.year &&
      d.month == widget.today.month &&
      d.day == widget.today.day;

  @override
  Widget build(BuildContext context) {
    final divider = Theme.of(context).dividerColor;
    final scheme = Theme.of(context).colorScheme;

    // The header row stays outside the vertical scroll area below, so it
    // stays pinned at the top while the rows scroll underneath it.
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _ExpenseTable._dateColWidth,
          child: _headerCell(context, 'Day', divider),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            controller: _headerHController,
            child: Row(
              children: [
                for (final column in widget.columns)
                  _columnHeader(context, column, divider, scheme),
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
          width: _ExpenseTable._dateColWidth,
          child: Column(
            children: [
              for (var i = 0; i < widget.rowLabels.length; i++)
                Container(
                  height: _ExpenseTable._rowHeight,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: _isToday(widget.rowDates[i])
                        ? scheme.primary.withValues(alpha: 0.10)
                        : null,
                    border: Border(
                        bottom: BorderSide(
                            color: divider.withValues(alpha: 0.3))),
                  ),
                  child: Text(widget.rowLabels[i],
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontWeight: _isToday(widget.rowDates[i])
                              ? FontWeight.bold
                              : FontWeight.normal)),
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
                        _cell(context, divider, scheme, widget.rowDates[i],
                            column),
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

  Widget _columnHeader(
      BuildContext context, String column, Color divider, ColorScheme scheme) {
    final isTotal = column == ExpenseRepository.totalColumn;
    return InkWell(
      onTap: (widget.editable && widget.onColumnMenu != null && !isTotal)
          ? () => widget.onColumnMenu!(column)
          : null,
      child: Container(
        width: _ExpenseTable._dataColWidth,
        height: _ExpenseTable._rowHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isTotal ? scheme.primary.withValues(alpha: 0.10) : null,
          border: Border(bottom: BorderSide(color: divider)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!isTotal)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(right: 5),
                decoration: BoxDecoration(
                    color: expenseCategoryColor(column),
                    shape: BoxShape.circle),
              ),
            Flexible(
              child: Text(
                column,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isTotal ? scheme.primary : null,
                ),
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
            if (widget.editable && widget.onColumnMenu != null && !isTotal)
              const Padding(
                padding: EdgeInsets.only(left: 2),
                child: Icon(Icons.more_vert, size: 14),
              ),
          ],
        ),
      ),
    );
  }

  Widget _headerCell(BuildContext context, String text, Color divider) =>
      Container(
        height: _ExpenseTable._rowHeight,
        alignment: Alignment.center,
        decoration:
            BoxDecoration(border: Border(bottom: BorderSide(color: divider))),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
      );

  Widget _cell(BuildContext context, Color divider, ColorScheme scheme,
      DateTime date, String column) {
    final isTotal = column == ExpenseRepository.totalColumn;
    final value = widget.valueFor(date, column);
    final text =
        value == 0 ? (isTotal ? formatMoney(0) : '—') : formatMoney(value);
    final canEdit = widget.editable && widget.onEditCell != null && !isTotal;
    return InkWell(
      onTap: canEdit ? () => widget.onEditCell!(date, column) : null,
      onLongPress: (canEdit && widget.onClearCell != null)
          ? () => widget.onClearCell!(date, column)
          : null,
      child: Container(
        width: _ExpenseTable._dataColWidth,
        height: _ExpenseTable._rowHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isTotal
              ? scheme.primary.withValues(alpha: 0.06)
              : (_isToday(date)
                  ? scheme.primary.withValues(alpha: 0.06)
                  : null),
          border:
              Border(bottom: BorderSide(color: divider.withValues(alpha: 0.3))),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
            color: value == 0 && !isTotal ? Theme.of(context).hintColor : null,
          ),
        ),
      ),
    );
  }
}

class _TotalBanner extends StatelessWidget {
  final String label;
  final double amount;
  final double? budget;
  final bool reserveFabSpace;
  const _TotalBanner({
    required this.label,
    required this.amount,
    this.budget,
    this.reserveFabSpace = false,
  });

  @override
  Widget build(BuildContext context) {
    return GradientListener(builder: _build);
  }

  Widget _build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final over = budget != null && amount > budget!;
    final fg = over ? scheme.onErrorContainer : Colors.white;
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        // Extra bottom margin only where the "Add expense" FAB floats over
        // this banner's bottom-right corner — otherwise it'd hide the total.
        margin: EdgeInsets.fromLTRB(12, 6, 12, reserveFabSpace ? 88 : 12),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: over ? scheme.errorContainer : null,
          gradient: over ? null : currentAppGradient(),
          borderRadius: BorderRadius.circular(18),
          boxShadow: over
              ? null
              : [
                  BoxShadow(
                    color: currentAppGradient()
                        .colors
                        .last
                        .withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.account_balance_wallet, color: fg),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(label,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: fg)),
                ),
                Text(
                  budget == null
                      ? formatMoney(amount)
                      : '${formatMoney(amount)} / ${formatMoney(budget!)}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ],
            ),
            if (budget != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (amount / budget!).clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: fg.withValues(alpha: 0.15),
                  valueColor: AlwaysStoppedAnimation(fg),
                ),
              ),
              if (over)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Over budget by ${formatMoney(amount - budget!)}',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: fg),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A plain vertical drag-to-reorder list for the Week table's categories —
/// deliberately its own list rather than a drag-in-place header, since a
/// vertical reorder here has nothing else fighting it for the same swipe
/// (unlike dragging a header sideways inside a row that also scrolls
/// sideways, where the scroll reliably wins the gesture). The synthetic
/// "Total" column isn't shown here — it's always pinned last.
class _ReorderCategoriesSheet extends StatelessWidget {
  final ExpenseRepository repo;

  const _ReorderCategoriesSheet({required this.repo});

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
                      Text('Reorder categories',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        'Drag a category by its handle to change the order '
                        'it appears in. Total always stays last.',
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
                      leading: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: expenseCategoryColor(columns[i]),
                          shape: BoxShape.circle,
                        ),
                      ),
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
