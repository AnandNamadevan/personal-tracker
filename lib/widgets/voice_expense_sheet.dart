import 'package:flutter/material.dart';

import '../services/expense_categories.dart';
import '../services/expense_repository.dart';
import '../services/expense_voice_parser.dart';
import '../services/money_format.dart';
import '../services/settings_repository.dart';
import '../services/voice_input_service.dart';

/// Tapping the Expense section's FAB opens this chooser first — a single
/// obvious "+"-style entry point that offers either a voice or a typed
/// route into the same confirm-before-save form, rather than jumping
/// straight into listening.
Future<void> showAddExpenseSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(
                color: Theme.of(sheetContext).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Text('Add an expense',
              textAlign: TextAlign.center,
              style: Theme.of(sheetContext).textTheme.titleMedium),
          const SizedBox(height: 20),
          _ChooserTile(
            icon: Icons.mic,
            title: 'Speak it',
            subtitle: 'e.g. "today fuel 500"',
            onTap: () {
              Navigator.of(sheetContext).pop();
              _showExpenseSheet(context, startListening: true);
            },
          ),
          const SizedBox(height: 12),
          _ChooserTile(
            icon: Icons.keyboard_alt_outlined,
            title: 'Type it',
            subtitle: 'Enter category, amount and date',
            onTap: () {
              Navigator.of(sheetContext).pop();
              _showExpenseSheet(context, startListening: false);
            },
          ),
        ],
      ),
    ),
  );
}

class _ChooserTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ChooserTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: scheme.primaryContainer,
                foregroundColor: scheme.onPrimaryContainer,
                child: Icon(icon),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    Text(subtitle,
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showExpenseSheet(BuildContext context,
    {required bool startListening}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _VoiceExpenseSheet(startListening: startListening),
  );
}

enum _Stage { listening, review, failed }

class _VoiceExpenseSheet extends StatefulWidget {
  final bool startListening;
  const _VoiceExpenseSheet({this.startListening = true});

  @override
  State<_VoiceExpenseSheet> createState() => _VoiceExpenseSheetState();
}

class _VoiceExpenseSheetState extends State<_VoiceExpenseSheet>
    with SingleTickerProviderStateMixin {
  final _voice = VoiceInputService.instance;
  final _repo = ExpenseRepository.instance;

  late _Stage _stage;
  String _partial = '';
  String? _heard;
  VoiceListenFailure? _failure;

  late final AnimationController _pulse;
  final _categoryController = TextEditingController();
  final _amountController = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    if (widget.startListening) {
      _stage = _Stage.listening;
      _startListening();
    } else {
      _stage = _Stage.review;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _voice.cancel();
    _categoryController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _startListening() async {
    setState(() {
      _stage = _Stage.listening;
      _partial = '';
      _failure = null;
      _heard = null;
    });
    final result = await _voice.listenOnce(
      onPartial: (text) {
        if (mounted) setState(() => _partial = text);
      },
    );
    if (!mounted) return;
    if (!result.isSuccess) {
      setState(() {
        _stage = _Stage.failed;
        _failure = result.failure;
      });
      return;
    }
    _heard = result.text;
    final parsed =
        ExpenseVoiceParser.parse(result.text!, now: DateTime.now());
    if (parsed == null) {
      setState(() {
        _stage = _Stage.failed;
        _failure = null; // heard something, just couldn't find an amount
      });
      return;
    }
    _categoryController.text = parsed.category;
    _amountController.text = _plainNumber(parsed.amount);
    _date = parsed.date;
    setState(() => _stage = _Stage.review);
  }

  void _enterManually() {
    setState(() {
      _categoryController.clear();
      _amountController.clear();
      _date = DateTime.now();
      _stage = _Stage.review;
    });
  }

  String _plainNumber(double n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toString();

  bool get _isNewCategory {
    final c = _categoryController.text.trim();
    return c.isNotEmpty && !_repo.columns.contains(c);
  }

  Future<void> _confirm() async {
    final category = _categoryController.text.trim();
    final amount = double.tryParse(_amountController.text.trim());
    if (category.isEmpty || amount == null || amount <= 0) return;
    if (!_repo.columns.contains(category)) {
      await _repo.addColumn(category);
    }
    await _repo.addToAmount(_date, category, amount);
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        'Added ${formatMoney(amount)} to $category for ${_dateLabel(_date)}',
      ),
    ));
  }

  String _dateLabel(DateTime d) {
    final today = DateTime.now();
    final t = DateTime(today.year, today.month, today.day);
    if (d == t) return 'today';
    if (d == t.subtract(const Duration(days: 1))) return 'yesterday';
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          switch (_stage) {
            _Stage.listening => _listeningView(context),
            _Stage.review => _reviewView(context),
            _Stage.failed => _failedView(context),
          },
        ],
      ),
    );
  }

  Widget _listeningView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Say an expense', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'e.g. "today fuel 500" or "yesterday tea 40"',
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        Center(
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              final scale = 1.0 + _pulse.value * 0.15;
              return Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primaryContainer
                      .withValues(alpha: 0.5 + _pulse.value * 0.5),
                ),
                child: Transform.scale(scale: scale, child: child),
              );
            },
            child: Icon(Icons.mic, size: 40, color: scheme.onPrimaryContainer),
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 44,
          child: Center(
            child: Text(
              _partial.isEmpty ? 'Listening…' : '"$_partial"',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton(
              onPressed: () {
                _voice.cancel();
                Navigator.of(context).pop();
              },
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: () => _voice.stop(),
              child: const Text('Done speaking'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _reviewView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currency = SettingsRepository.instance.currencySymbol;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Confirm expense',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium),
        if (_heard != null) ...[
          const SizedBox(height: 4),
          Text('Heard: "$_heard"',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant)),
        ],
        const SizedBox(height: 20),
        TextField(
          controller: _categoryController,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Category',
            prefixIcon: Padding(
              padding: const EdgeInsets.all(10),
              child: CircleAvatar(
                radius: 8,
                backgroundColor: _categoryController.text.trim().isEmpty
                    ? scheme.outlineVariant
                    : expenseCategoryColor(_categoryController.text.trim()),
              ),
            ),
            suffixIcon: _isNewCategory
                ? const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: Center(
                      widthFactor: 1,
                      child: Chip(
                        label: Text('New', style: TextStyle(fontSize: 11)),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  )
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Amount',
            prefixText: '$currency ',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Today'),
              selected: _isSameDay(_date, DateTime.now()),
              onSelected: (_) => setState(() => _date = _today()),
            ),
            ChoiceChip(
              label: const Text('Yesterday'),
              selected: _isSameDay(
                  _date, DateTime.now().subtract(const Duration(days: 1))),
              onSelected: (_) => setState(() =>
                  _date = _today().subtract(const Duration(days: 1))),
            ),
            ActionChip(
              avatar: const Icon(Icons.calendar_today_outlined, size: 16),
              label: Text(_isSameDay(_date, DateTime.now()) ||
                      _isSameDay(_date,
                          DateTime.now().subtract(const Duration(days: 1)))
                  ? 'Pick date'
                  : '${_date.day}/${_date.month}/${_date.year}'),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
              },
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _startListening,
                icon: const Icon(Icons.mic_none),
                label: const Text('Try again'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: _canConfirm() ? _confirm : null,
                icon: const Icon(Icons.check),
                label: const Text('Add'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  bool _canConfirm() {
    final amount = double.tryParse(_amountController.text.trim());
    return _categoryController.text.trim().isNotEmpty &&
        amount != null &&
        amount > 0;
  }

  DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _failedView(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, title, message) = switch (_failure) {
      VoiceListenFailure.unavailable => (
          Icons.mic_off_outlined,
          "Can't listen right now",
          'No speech recognizer is available, or the microphone '
              'permission was denied. Check Settings → Apps → Personal '
              'Tracker → Permissions.',
        ),
      VoiceListenFailure.onDeviceUnsupported => (
          Icons.cloud_off_outlined,
          'Offline voice typing not set up',
          "This app never sends audio over the network, so it needs "
              "your phone's on-device speech model. Turn it on in "
              "Settings → System → Languages → On-device recognition, "
              "then try again.",
        ),
      VoiceListenFailure.noSpeech => (
          Icons.hearing_disabled_outlined,
          "Didn't catch that",
          'No speech was detected — try again a little closer to the mic.',
        ),
      VoiceListenFailure.error => (
          Icons.error_outline,
          'Something went wrong',
          'The voice recognizer hit an error. You can try again or '
              'enter the expense manually.',
        ),
      null => (
          Icons.help_outline,
          "Couldn't find an amount",
          _heard == null
              ? 'Try including a number, e.g. "fuel 500".'
              : 'Heard "$_heard" but no amount in it — try again, or '
                  'enter it manually.',
        ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(icon, size: 40, color: scheme.onSurfaceVariant),
        const SizedBox(height: 12),
        Text(title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(message,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: _enterManually,
                child: const Text('Enter manually'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _startListening,
                icon: const Icon(Icons.mic_none),
                label: const Text('Try again'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
