import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/reminder.dart';
import '../services/activity_repository.dart';
import '../services/nlp_parser.dart';
import '../services/notification_service.dart';
import '../services/reminder_categories.dart';
import '../services/reminder_repository.dart';
import '../services/shared_text_service.dart';
import '../services/today_widget_service.dart';
import '../services/weekly_summary_service.dart';
import '../widgets/add_birthday_sheet.dart';
import '../widgets/confirm_reminder_sheet.dart';
import '../widgets/reminder_card.dart';
import 'insights_screen.dart';
import 'settings_screen.dart';
import 'weekly_activity_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _reminderTabs;
  late final TabController _trackerTabs;
  final TextEditingController _inputController = TextEditingController();
  final _uuid = const Uuid();
  final _repo = ReminderRepository.instance;

  int _section = 0; // 0 = Reminders, 1 = Tracker, 2 = Birthdays
  bool _notificationsBlocked = false;

  @override
  void initState() {
    super.initState();
    _reminderTabs = TabController(length: 5, vsync: this)
      ..addListener(() {
        if (mounted) setState(() {});
      });
    _trackerTabs = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addObserver(this);
    _repo.listenable().addListener(_refreshWidget);
    _checkNotificationPermission();
    _topUpRepeats();
    WeeklySummaryService.maybeShow();
    _checkSharedText();
    TodayWidgetService.refresh();
  }

  void _refreshWidget() => TodayWidgetService.refresh();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkSharedText();
      _topUpRepeats();
    }
  }

  /// Roll any past-due "every N days" reminders forward and re-schedule them.
  Future<void> _topUpRepeats() async {
    final moved = await _repo.advanceOverdueRepeats(DateTime.now());
    for (final r in moved) {
      await _trySchedule(r);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _repo.listenable().removeListener(_refreshWidget);
    _reminderTabs.dispose();
    _trackerTabs.dispose();
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _checkNotificationPermission() async {
    final enabled =
        await NotificationService.instance.areNotificationsEnabled();
    if (mounted) setState(() => _notificationsBlocked = !enabled);
  }

  ReminderType get _composeType {
    switch (_reminderTabs.index) {
      case 1:
        return ReminderType.weekly;
      case 2:
        return ReminderType.daily;
      case 3:
        return ReminderType.monthly;
      case 4:
        return ReminderType.everyNDays;
      default:
        return ReminderType.once;
    }
  }

  // ---- create / edit / delete ----

  Future<void> _handleSubmit() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    final saved = await _createFromText(text, _composeType);
    if (saved) {
      _inputController.clear();
      if (mounted) FocusScope.of(context).unfocus();
    }
  }

  /// Run the parse → confirm sheet → save flow for [text]. Returns true if a
  /// reminder was actually created. Shared by the compose bar and the
  /// Android "share text into the app" entry point.
  Future<bool> _createFromText(String text, ReminderType type) async {
    final parsed = switch (type) {
      ReminderType.once => NlpParser.parseOnce(text),
      ReminderType.weekly => NlpParser.parseWeekly(text),
      ReminderType.daily => NlpParser.parseDaily(text),
      ReminderType.monthly => NlpParser.parseMonthly(text),
      ReminderType.everyNDays => NlpParser.parseOnce(text),
      ReminderType.birthday => NlpParser.parseOnce(text),
    };

    if (!mounted) return false;
    final confirmed = await showConfirmReminderSheet(
      context: context,
      type: type,
      parsed: parsed,
    );
    if (confirmed == null) return false;

    final reminder = Reminder(
      id: _uuid.v4(),
      title: confirmed.title,
      rawText: text,
      dateTime: confirmed.dateTime,
      type: type,
      weekday: confirmed.weekday,
      notificationId: _repo.nextNotificationId(),
      isAlarm: confirmed.isAlarm,
      category: confirmed.category,
      intervalDays: confirmed.intervalDays,
    );

    await _repo.put(reminder);
    await _trySchedule(reminder);
    if (mounted) _toast('Reminder saved');
    return true;
  }

  /// If another app shared text into us, drop the user on the Reminders tab
  /// with the confirm sheet open on that text.
  Future<void> _checkSharedText() async {
    final text = await SharedTextService.consume();
    if (text == null || !mounted) return;
    setState(() {
      _section = 0;
      _reminderTabs.index = 0;
    });
    await _createFromText(text, ReminderType.once);
  }

  /// Type a phrase like "friday 5pm" / "tomorrow 9am" / "in 3 days" to move an
  /// existing reminder without opening the full editor.
  Future<void> _rescheduleReminder(Reminder reminder) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reschedule "${reminder.title}"'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.none,
          decoration: InputDecoration(
            hintText: switch (reminder.type) {
              ReminderType.weekly => 'e.g. friday 6pm',
              ReminderType.daily => 'e.g. 7:30am',
              ReminderType.monthly => 'e.g. 15th 9am',
              _ => 'e.g. friday 5pm, tomorrow, in 3 days',
            },
          ),
          onSubmitted: (_) => Navigator.pop(context, controller.text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Move')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final t = text.trim();

    switch (reminder.type) {
      case ReminderType.weekly:
        final p = NlpParser.parseWeekly(t);
        reminder
          ..weekday = p.weekday ?? reminder.weekday
          ..dateTime = DateTime(2000, 1, 1, p.dateTime.hour, p.dateTime.minute);
      case ReminderType.daily:
        final p = NlpParser.parseDaily(t);
        reminder.dateTime =
            DateTime(2000, 1, 1, p.dateTime.hour, p.dateTime.minute);
      case ReminderType.monthly:
        final p = NlpParser.parseMonthly(t);
        reminder.dateTime = DateTime(
            2000, 1, p.dateTime.day, p.dateTime.hour, p.dateTime.minute);
      case ReminderType.birthday:
        final p = NlpParser.parseOnce(t);
        reminder.dateTime = DateTime(2000, p.dateTime.month, p.dateTime.day,
            p.dateTime.hour, p.dateTime.minute);
      case ReminderType.once:
      case ReminderType.everyNDays:
        reminder.dateTime = NlpParser.parseOnce(t).dateTime;
    }

    await _repo.put(reminder);
    await NotificationService.instance.cancel(reminder.notificationId);
    if (reminder.active) await _trySchedule(reminder);
    if (mounted) _toast('Rescheduled');
  }

  Future<void> _editReminder(Reminder reminder) async {
    if (reminder.type == ReminderType.birthday) {
      final data = await showAddBirthdaySheet(
        context,
        initial: BirthdayData(
          name: reminder.title,
          month: reminder.dateTime.month,
          day: reminder.dateTime.day,
          hour: reminder.dateTime.hour,
          minute: reminder.dateTime.minute,
          isAlarm: reminder.isAlarm,
        ),
      );
      if (data == null) return;
      reminder
        ..title = data.name
        ..rawText = '🎂 Happy Birthday, ${data.name}!'
        ..dateTime = DateTime(2000, data.month, data.day, data.hour, data.minute)
        ..isAlarm = data.isAlarm;
      await _repo.put(reminder);
      await NotificationService.instance.cancel(reminder.notificationId);
      if (reminder.active) await _trySchedule(reminder);
      if (mounted) _toast('Birthday updated');
      return;
    }

    final parsed = ParsedReminder(
      title: reminder.title,
      dateTime: reminder.dateTime,
      weekday: reminder.weekday,
    );
    final confirmed = await showConfirmReminderSheet(
      context: context,
      type: reminder.type,
      parsed: parsed,
      isEdit: true,
      initialIsAlarm: reminder.isAlarm,
      initialCategory: reminder.category,
      initialIntervalDays: reminder.intervalDays,
    );
    if (confirmed == null) return;

    reminder
      ..title = confirmed.title
      ..dateTime = confirmed.dateTime
      ..weekday = confirmed.weekday
      ..isAlarm = confirmed.isAlarm
      ..category = confirmed.category
      ..intervalDays = confirmed.intervalDays ?? reminder.intervalDays;
    await _repo.put(reminder);

    await NotificationService.instance.cancel(reminder.notificationId);
    if (reminder.active) await _trySchedule(reminder);
    if (mounted) _toast('Reminder updated');
  }

  Future<void> _addBirthday() async {
    final data = await showAddBirthdaySheet(context);
    if (data == null) return;

    final reminder = Reminder(
      id: _uuid.v4(),
      title: data.name,
      rawText: '🎂 Happy Birthday, ${data.name}!',
      dateTime: DateTime(2000, data.month, data.day, data.hour, data.minute),
      type: ReminderType.birthday,
      notificationId: _repo.nextNotificationId(),
      isAlarm: data.isAlarm,
    );

    await _repo.put(reminder);
    await _trySchedule(reminder);
    if (mounted) _toast('Birthday saved');
  }

  Future<void> _trySchedule(Reminder reminder) async {
    try {
      await _scheduleReminder(reminder);
    } catch (e) {
      if (mounted) _toast('Could not schedule notification: $e');
    }
  }

  Future<void> _scheduleReminder(Reminder reminder) {
    switch (reminder.type) {
      case ReminderType.once:
        return NotificationService.instance.scheduleOnce(reminder);
      case ReminderType.weekly:
        return NotificationService.instance.scheduleWeekly(reminder);
      case ReminderType.daily:
        return NotificationService.instance.scheduleDaily(reminder);
      case ReminderType.monthly:
        return NotificationService.instance.scheduleMonthly(reminder);
      case ReminderType.everyNDays:
        return NotificationService.instance.scheduleEveryNDays(reminder);
      case ReminderType.birthday:
        return NotificationService.instance.scheduleBirthday(reminder);
    }
  }

  Future<void> _toggleActive(Reminder reminder, bool active) async {
    reminder.active = active;
    await _repo.put(reminder);
    if (active) {
      await _trySchedule(reminder);
    } else {
      await NotificationService.instance.cancel(reminder.notificationId);
    }
  }

  Future<void> _deleteReminder(Reminder reminder) async {
    await NotificationService.instance.cancel(reminder.notificationId);
    await _repo.delete(reminder.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Deleted "${reminder.title}"'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await _repo.put(reminder);
              if (reminder.active) await _trySchedule(reminder);
            },
          ),
        ),
      );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _fillExample(String text) async {
    _inputController.text = text;
    _inputController.selection =
        TextSelection.collapsed(offset: text.length);
    setState(() {});
  }

  // ---- build ----

  static const _titles = ['Reminders', 'Activity Tracker', 'Birthdays'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_section]),
        bottom: _section == 0
            ? TabBar(
                controller: _reminderTabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: const [
                  Tab(text: 'One-time'),
                  Tab(text: 'Weekly'),
                  Tab(text: 'Daily'),
                  Tab(text: 'Monthly'),
                  Tab(text: 'Repeating'),
                ],
              )
            : _section == 1
                ? TabBar(
                    controller: _trackerTabs,
                    tabs: const [
                      Tab(text: 'Week'),
                      Tab(text: 'Month'),
                      Tab(text: 'Year'),
                    ],
                  )
                : null,
        actions: [
          if (_section == 1)
            IconButton(
              icon: const Icon(Icons.query_stats_outlined),
              tooltip: 'Insights',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const InsightsScreen()),
                );
              },
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
        ],
      ),
      floatingActionButton: _section == 2
          ? FloatingActionButton.extended(
              onPressed: _addBirthday,
              icon: const Icon(Icons.add),
              label: const Text('Birthday'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (i) => setState(() => _section = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.notifications_outlined),
              selectedIcon: Icon(Icons.notifications),
              label: 'Reminders'),
          NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: 'Tracker'),
          NavigationDestination(
              icon: Icon(Icons.cake_outlined),
              selectedIcon: Icon(Icons.cake),
              label: 'Birthdays'),
        ],
      ),
      body: Column(
        children: [
          if (_notificationsBlocked) _permissionBanner(),
          Expanded(
            child: IndexedStack(
              index: _section,
              children: [
                _remindersSection(),
                _trackerSection(),
                _ReminderList(
                  type: ReminderType.birthday,
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                  onReschedule: _rescheduleReminder,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _permissionBanner() {
    return MaterialBanner(
      content: const Text(
          'Notifications are turned off — reminders won\'t alert you.'),
      leading: const Icon(Icons.notifications_off_outlined),
      actions: [
        TextButton(
          onPressed: () async {
            await NotificationService.instance.requestPermission();
            _checkNotificationPermission();
          },
          child: const Text('Turn on'),
        ),
      ],
    );
  }

  Widget _remindersSection() {
    return Column(
      children: [
        Expanded(
          child: TabBarView(
            controller: _reminderTabs,
            children: [
              _ReminderList(
                  type: ReminderType.once,
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                  onReschedule: _rescheduleReminder),
              _ReminderList(
                  type: ReminderType.weekly,
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                  onReschedule: _rescheduleReminder),
              _ReminderList(
                  type: ReminderType.daily,
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                  onReschedule: _rescheduleReminder),
              _ReminderList(
                  type: ReminderType.monthly,
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                  onReschedule: _rescheduleReminder),
              _ReminderList(
                  type: ReminderType.everyNDays,
                  repo: _repo,
                  onToggle: _toggleActive,
                  onDelete: _deleteReminder,
                  onEdit: _editReminder,
                  onReschedule: _rescheduleReminder),
            ],
          ),
        ),
        _ComposeBar(
          controller: _inputController,
          hintText: switch (_composeType) {
            ReminderType.once => 'e.g. tomorrow 4pm eat dosa',
            ReminderType.weekly => 'e.g. every monday 9am gym',
            ReminderType.daily => 'e.g. every day 9am take medicine',
            ReminderType.monthly => 'e.g. 1st 10am pay rent',
            ReminderType.everyNDays => 'e.g. water plants 8am',
            ReminderType.birthday => '',
          },
          examples: switch (_composeType) {
            ReminderType.once => const [
                'tomorrow 9am call bank',
                'today 6pm gym',
                '25 dec buy gifts',
              ],
            ReminderType.weekly => const [
                'every monday 7am gym',
                'every friday 6pm call home',
              ],
            ReminderType.daily => const [
                'every day 9am take medicine',
                'every day 11pm sleep',
              ],
            ReminderType.monthly => const [
                '1st 10am pay rent',
                '15th 9am pay bills',
              ],
            ReminderType.everyNDays => const [
                'water plants 8am',
                'change bedsheet 9am',
              ],
            ReminderType.birthday => const [],
          },
          onExample: _fillExample,
          onSubmit: _handleSubmit,
        ),
      ],
    );
  }

  Widget _trackerSection() {
    return TabBarView(
      controller: _trackerTabs,
      children: const [
        ActivityView(period: ActivityPeriod.weekly),
        ActivityView(period: ActivityPeriod.monthly),
        ActivityView(period: ActivityPeriod.yearly),
      ],
    );
  }

}

/// A reminder list for one [type]. One-time reminders are grouped by when
/// they fire (Overdue / Today / Tomorrow / …); recurring ones stay flat.
/// A category filter row appears when more than one category is in use.
class _ReminderList extends StatefulWidget {
  final ReminderType type;
  final ReminderRepository repo;
  final Future<void> Function(Reminder, bool) onToggle;
  final Future<void> Function(Reminder) onDelete;
  final Future<void> Function(Reminder) onEdit;
  final Future<void> Function(Reminder) onReschedule;

  const _ReminderList({
    required this.type,
    required this.repo,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
    required this.onReschedule,
  });

  @override
  State<_ReminderList> createState() => _ReminderListState();
}

class _ReminderListState extends State<_ReminderList> {
  // null = show all; '' = show only uncategorized; otherwise a category name.
  String? _filter;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: widget.repo.listenable(),
      builder: (context, box, _) {
        final all = widget.repo.getByType(widget.type);
        if (all.isEmpty) return _EmptyState(type: widget.type);

        final usedCategories = {
          for (final r in all) r.category ?? '',
        };
        final showFilter = usedCategories.length > 1;
        if (_filter != null && !usedCategories.contains(_filter)) {
          _filter = null; // a filtered category disappeared
        }

        final items = _filter == null
            ? all
            : all.where((r) => (r.category ?? '') == _filter).toList();

        final children = <Widget>[];
        if (widget.type == ReminderType.once) {
          for (final group in _groupOnce(items)) {
            children.add(_SectionHeader(group.label));
            for (final r in group.items) {
              children.add(_card(r));
            }
          }
        } else {
          for (final r in items) {
            children.add(_card(r));
          }
        }

        return Column(
          children: [
            if (showFilter) _filterRow(usedCategories),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(top: 8, bottom: 96),
                children: children,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _filterRow(Set<String> used) {
    final ordered = [
      for (final c in kReminderCategories)
        if (used.contains(c)) c,
      if (used.contains('')) '',
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: const Text('All'),
              selected: _filter == null,
              onSelected: (_) => setState(() => _filter = null),
            ),
          ),
          for (final c in ordered)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(c.isEmpty ? 'None' : c),
                selected: _filter == c,
                onSelected: (_) => setState(() => _filter = c),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(Reminder r) => ReminderCard(
        reminder: r,
        onActiveChanged: (v) => widget.onToggle(r, v),
        onDelete: () => widget.onDelete(r),
        onEdit: () => widget.onEdit(r),
        onReschedule: () => widget.onReschedule(r),
      );

  List<_ReminderGroup> _groupOnce(List<Reminder> items) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final weekEnd = today.add(const Duration(days: 7));

    final overdue = <Reminder>[];
    final todayItems = <Reminder>[];
    final tomorrowItems = <Reminder>[];
    final thisWeek = <Reminder>[];
    final later = <Reminder>[];

    for (final r in items) {
      final d = r.dateTime;
      final day = DateTime(d.year, d.month, d.day);
      if (d.isBefore(now)) {
        overdue.add(r);
      } else if (day == today) {
        todayItems.add(r);
      } else if (day == tomorrow) {
        tomorrowItems.add(r);
      } else if (day.isBefore(weekEnd)) {
        thisWeek.add(r);
      } else {
        later.add(r);
      }
    }

    return [
      if (overdue.isNotEmpty) _ReminderGroup('Overdue', overdue),
      if (todayItems.isNotEmpty) _ReminderGroup('Today', todayItems),
      if (tomorrowItems.isNotEmpty) _ReminderGroup('Tomorrow', tomorrowItems),
      if (thisWeek.isNotEmpty) _ReminderGroup('This week', thisWeek),
      if (later.isNotEmpty) _ReminderGroup('Later', later),
    ];
  }
}

class _ReminderGroup {
  final String label;
  final List<Reminder> items;
  _ReminderGroup(this.label, this.items);
}

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final ReminderType type;
  const _EmptyState({required this.type});

  @override
  Widget build(BuildContext context) {
    final (icon, title, subtitle) = switch (type) {
      ReminderType.once => (
          Icons.event_available_outlined,
          'No one-time reminders',
          'Type something like "tomorrow 4pm eat dosa" below.'
        ),
      ReminderType.weekly => (
          Icons.repeat,
          'No weekly reminders',
          'Type something like "every monday 9am gym" below.'
        ),
      ReminderType.daily => (
          Icons.today_outlined,
          'No daily reminders',
          'Type something like "every day 9am take medicine" below.'
        ),
      ReminderType.monthly => (
          Icons.calendar_month_outlined,
          'No monthly reminders',
          'Type something like "1st 10am pay rent" below.'
        ),
      ReminderType.everyNDays => (
          Icons.autorenew,
          'No repeating reminders',
          'Type a reminder, then pick "every 2 days", "every week", etc.'
        ),
      ReminderType.birthday => (
          Icons.cake_outlined,
          'No birthdays yet',
          'Tap the + button to add one.'
        ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).hintColor),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposeBar extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final List<String> examples;
  final ValueChanged<String> onExample;
  final VoidCallback onSubmit;

  const _ComposeBar({
    required this.controller,
    required this.hintText,
    required this.examples,
    required this.onExample,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 3,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (examples.isNotEmpty)
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: examples.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) => ActionChip(
                      label: Text(examples[i]),
                      onPressed: () => onExample(examples[i]),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              if (examples.isNotEmpty) const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: hintText,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                      ),
                      onSubmitted: (_) => onSubmit(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: onSubmit,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
