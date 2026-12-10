import 'package:flutter/material.dart';

import '../models/reminder.dart';
import '../services/notification_service.dart';
import '../services/reminder_repository.dart';
import '../services/voice_recording_service.dart';
import '../widgets/gradient_decor.dart';

/// Deleted reminders are kept here for [ReminderRepository.trashRetentionDays]
/// days before being purged for good, so an accidental delete is always
/// recoverable for a while.
class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  static final _repo = ReminderRepository.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: const AppBarGradient(),
        title: const Text('Recently deleted'),
        actions: [
          ValueListenableBuilder(
            valueListenable: _repo.trashListenable(),
            builder: (context, box, _) {
              if (_repo.trash.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.delete_forever_outlined),
                tooltip: 'Empty trash',
                onPressed: () => _emptyAll(context),
              );
            },
          ),
        ],
      ),
      body: ValueListenableBuilder(
        valueListenable: _repo.trashListenable(),
        builder: (context, box, _) {
          final items = _repo.trash;
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Nothing here — deleted reminders show up for '
                  '${ReminderRepository.trashRetentionDays} days.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).hintColor),
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: items.length,
            itemBuilder: (context, i) => _TrashTile(reminder: items[i]),
          );
        },
      ),
    );
  }

  static Future<void> _emptyAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Empty trash?'),
        content: const Text(
            'This permanently deletes everything in Recently deleted. This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Empty trash'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    for (final r in _repo.trash) {
      await _discardVoice(r);
      await _repo.deleteForever(r.id);
    }
  }

  static Future<void> _discardVoice(Reminder r) async {
    if (r.voicePath == null) return;
    await NotificationService.instance.unregisterVoice(r);
    await VoiceRecordingService.instance.deleteClip(r.id);
  }
}

class _TrashTile extends StatelessWidget {
  final Reminder reminder;
  const _TrashTile({required this.reminder});

  static final _repo = ReminderRepository.instance;

  @override
  Widget build(BuildContext context) {
    final deletedAt = _repo.trashedAt(reminder.id);
    final daysLeft = deletedAt == null
        ? null
        : ReminderRepository.trashRetentionDays -
            DateTime.now().difference(deletedAt).inDays;
    return ListTile(
      title: Text(reminder.title),
      subtitle: Text(daysLeft == null
          ? 'Deleted'
          : daysLeft <= 0
              ? 'Purging soon'
              : 'Deleted forever in $daysLeft day${daysLeft == 1 ? '' : 's'}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.restore_outlined),
            tooltip: 'Restore',
            onPressed: () async {
              await _repo.restoreFromTrash(reminder.id);
              if (reminder.active) {
                await NotificationService.instance.schedule(reminder);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete_forever_outlined),
            tooltip: 'Delete forever',
            onPressed: () async {
              await TrashScreen._discardVoice(reminder);
              await _repo.deleteForever(reminder.id);
            },
          ),
        ],
      ),
    );
  }
}
