import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../services/notes_repository.dart';
import '../widgets/gradient_decor.dart';

String _noteAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  final wk = diff.inDays ~/ 7;
  if (wk < 5) return '${wk}w ago';
  return '${d.day}/${d.month}/${d.year}';
}

/// The "Note" tab of Reminders — a plain jot-anything list. Notes never fire;
/// they're just text you keep. Pin the important ones, tint them, search them.
class NotesView extends StatefulWidget {
  const NotesView({super.key});

  @override
  State<NotesView> createState() => _NotesViewState();
}

class _NotesViewState extends State<NotesView> {
  final _repo = NotesRepository.instance;
  final _uuid = const Uuid();
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEditor([Note? existing]) async {
    final result = await showModalBottomSheet<_EditorResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _NoteEditorSheet(
        initial: existing,
        newId: _uuid.v4(),
      ),
    );
    if (result == null) return;
    if (result.deleted) {
      if (existing != null) await _deleteWithUndo(existing);
      return;
    }
    if (result.note.text.trim().isEmpty) return;
    await _repo.upsert(result.note);
  }

  Future<void> _deleteWithUndo(Note note) async {
    await _repo.delete(note.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted "${note.title}"'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _repo.restore(note),
        ),
      ));
  }

  Future<void> _pickColor(Note note) async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Note colour', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (var i = 0; i < kNoteColors.length; i++)
                  GestureDetector(
                    onTap: () => Navigator.pop(context, i),
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: i == 0
                            ? Theme.of(context).colorScheme.surfaceContainerHigh
                            : kNoteColors[i],
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: note.color == i
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: note.color == i ? 3 : 1,
                        ),
                      ),
                      child: i == 0
                          ? Icon(Icons.format_color_reset_outlined,
                              size: 20,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)
                          : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked != null) await _repo.setColor(note.id, picked);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: GradientFab(
        heroTag: 'notes-fab',
        onPressed: () => _openEditor(),
        icon: Icons.edit_note,
        label: 'Note',
      ),
      body: ValueListenableBuilder(
        valueListenable: _repo.listenable(),
        builder: (context, box, _) {
          final all = _repo.notes;
          final q = _query.trim().toLowerCase();
          final notes = q.isEmpty
              ? all
              : all.where((n) => n.text.toLowerCase().contains(q)).toList();

          return Column(
            children: [
              if (all.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search notes',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              Expanded(
                child: all.isEmpty
                    ? _empty()
                    : notes.isEmpty
                        ? Center(
                            child: Text('No notes match "$_query"',
                                style: TextStyle(
                                    color: Theme.of(context).hintColor)),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                            itemCount: notes.length,
                            itemBuilder: (context, i) => _noteCard(notes[i]),
                          ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _noteCard(Note note) {
    final scheme = Theme.of(context).colorScheme;
    final tint = note.color == 0 ? null : kNoteColors[note.color];
    final onTint = tint == null ? null : const Color(0xFF1C1B1F);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Material(
        color: tint ?? scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openEditor(note),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        note.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                                fontWeight: FontWeight.w700, color: onTint),
                      ),
                    ),
                    if (note.pinned)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, left: 4),
                        child: Icon(Icons.push_pin,
                            size: 15, color: onTint ?? scheme.onSurfaceVariant),
                      ),
                  ],
                ),
                if (note.preview.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    note.preview,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: onTint?.withValues(alpha: 0.75) ??
                            scheme.onSurfaceVariant),
                  ),
                ],
                Row(
                  children: [
                    Text(
                      _noteAgo(note.updatedAt),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: onTint?.withValues(alpha: 0.7) ??
                              scheme.onSurfaceVariant),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: note.pinned ? 'Unpin' : 'Pin',
                      icon: Icon(
                        note.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        size: 18,
                        color: onTint ?? scheme.onSurfaceVariant,
                      ),
                      onPressed: () => _repo.togglePin(note.id),
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert,
                          size: 18, color: onTint ?? scheme.onSurfaceVariant),
                      onSelected: (v) {
                        switch (v) {
                          case 'colour':
                            _pickColor(note);
                          case 'copy':
                            Clipboard.setData(ClipboardData(text: note.text));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Copied')),
                            );
                          case 'delete':
                            _deleteWithUndo(note);
                        }
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(value: 'colour', child: Text('Colour')),
                        PopupMenuItem(value: 'copy', child: Text('Copy text')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🗒️', style: TextStyle(fontSize: 52)),
            const SizedBox(height: 12),
            Text('No notes yet',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              'Jot down anything — ideas, lists, links, things to remember. '
              'Notes never buzz you; they just stay here, on your device.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('New note'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorResult {
  final Note note;
  final bool deleted;
  const _EditorResult(this.note, {this.deleted = false});
}

class _NoteEditorSheet extends StatefulWidget {
  final Note? initial;
  final String newId;
  const _NoteEditorSheet({required this.initial, required this.newId});

  @override
  State<_NoteEditorSheet> createState() => _NoteEditorSheetState();
}

class _NoteEditorSheetState extends State<_NoteEditorSheet> {
  late final TextEditingController _text;
  late int _color;
  late bool _pinned;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.initial?.text ?? '');
    _color = widget.initial?.color ?? 0;
    _pinned = widget.initial?.pinned ?? false;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Note _build() {
    final now = DateTime.now();
    final note = widget.initial ??
        Note(
          id: widget.newId,
          text: '',
          createdAt: now,
          updatedAt: now,
        );
    note
      ..text = _text.text
      ..color = _color
      ..pinned = _pinned;
    return note;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 2,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.initial == null ? 'New note' : 'Edit note',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: _pinned ? 'Unpin' : 'Pin',
                icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
                onPressed: () => setState(() => _pinned = !_pinned),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.42,
            ),
            child: TextField(
              controller: _text,
              autofocus: true,
              maxLines: null,
              expands: false,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText:
                    'Write your note…\n(the first line becomes the title)',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 34,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kNoteColors.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => setState(() => _color = i),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color:
                        i == 0 ? scheme.surfaceContainerHigh : kNoteColors[i],
                    shape: BoxShape.circle,
                    border: Border.all(
                      color:
                          _color == i ? scheme.primary : scheme.outlineVariant,
                      width: _color == i ? 3 : 1,
                    ),
                  ),
                  child: i == 0
                      ? Icon(Icons.format_color_reset_outlined,
                          size: 16, color: scheme.onSurfaceVariant)
                      : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (widget.initial != null)
                TextButton.icon(
                  onPressed: () => Navigator.pop(
                      context, _EditorResult(_build(), deleted: true)),
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  icon: const Icon(Icons.delete_outline, size: 20),
                  label: const Text('Delete'),
                ),
              const Spacer(),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(context, _EditorResult(_build())),
                child: const Text('Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
