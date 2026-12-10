import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/motivation_image_service.dart';
import '../services/motivation_repository.dart';
import '../services/settings_repository.dart';
import '../widgets/color_picker_sheet.dart';
import '../widgets/gradient_decor.dart';
import '../widgets/year_countdown_card.dart';

/// "Motivation" section: a swipeable deck of short lines the user writes
/// themselves, plus a running countdown to the end of the year.
class MotivationView extends StatefulWidget {
  const MotivationView({super.key});

  @override
  State<MotivationView> createState() => _MotivationViewState();
}

class _MotivationViewState extends State<MotivationView> {
  final _repo = MotivationRepository.instance;
  PageController? _pageController;
  Timer? _autoTimer;

  static const _autoAdvanceInterval = Duration(seconds: 5);

  @override
  void dispose() {
    _autoTimer?.cancel();
    _pageController?.dispose();
    super.dispose();
  }

  // Starts on a random slide each time the tab is opened, rather than
  // always page 1 — a small nudge to keep it feeling fresh, not stale.
  void _ensureController(int slideCount) {
    if (_pageController != null) return;
    final start = slideCount == 0 ? 0 : Random().nextInt(slideCount);
    _pageController = PageController(initialPage: start);
    _scheduleAutoAdvance(slideCount);
  }

  // Auto-advances to the next slide after a few seconds, looping back to
  // the first once it reaches the end (never auto-lands on the "add" card).
  // Restarted on every page change, so a manual swipe resets the countdown
  // instead of fighting it. No-ops while a dialog/sheet is open (callers
  // cancel first) or while the user has switched auto-advance off.
  void _scheduleAutoAdvance(int slideCount) {
    _autoTimer?.cancel();
    if (slideCount < 2) return;
    if (!SettingsRepository.instance.motivationAutoAdvance) return;
    _autoTimer = Timer(_autoAdvanceInterval, () {
      final controller = _pageController;
      if (controller == null || !controller.hasClients) return;
      final current = controller.page?.round() ?? 0;
      final next = current >= slideCount - 1 ? 0 : current + 1;
      controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    });
  }

  /// Lets the user build a slide in one step — a photo, text, or both —
  /// with a live preview, rather than adding bare text and only discovering
  /// the photo/colour/size options afterward on the card itself.
  Future<void> _addSlide() async {
    _autoTimer?.cancel();
    final controller = TextEditingController();
    String? pickedImagePath;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          final hasText = controller.text.trim().isNotEmpty;
          final canSave = hasText || pickedImagePath != null;
          final draft = MotivationSlide(
            id: 'draft',
            text: controller.text,
            createdAt: DateTime.now(),
            imagePath: pickedImagePath,
          );
          return Padding(
            padding: EdgeInsets.fromLTRB(
                20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Add a slide',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'A photo, a line of text, or both.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Theme.of(context).hintColor),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 200,
                  child: _cardBackground(
                    draft,
                    child: Stack(
                      children: [
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              hasText ? controller.text : 'Your text here',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white
                                    .withValues(alpha: hasText ? 1 : 0.5),
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 4,
                          top: 4,
                          child: IconButton.filledTonal(
                            tooltip: pickedImagePath == null
                                ? 'Add photo'
                                : 'Change photo',
                            onPressed: () async {
                              final picked = await ImagePicker().pickImage(
                                  source: ImageSource.gallery,
                                  imageQuality: 85);
                              if (picked != null) {
                                setSheet(() => pickedImagePath = picked.path);
                              }
                            },
                            icon: const Icon(Icons.add_a_photo_outlined),
                          ),
                        ),
                        if (pickedImagePath != null)
                          Positioned(
                            left: 4,
                            top: 4,
                            child: IconButton.filledTonal(
                              tooltip: 'Remove photo',
                              onPressed: () =>
                                  setSheet(() => pickedImagePath = null),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  autofocus: pickedImagePath == null,
                  textCapitalization: TextCapitalization.sentences,
                  textAlign: TextAlign.center,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Have a nice day (optional with a photo)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setSheet(() {}),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed:
                            canSave ? () => Navigator.pop(context, true) : null,
                        child: const Text('Add'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    if (saved != true) {
      _scheduleAutoAdvance(_repo.slides.length);
      return;
    }
    final id =
        await _repo.add(text: controller.text, imagePath: pickedImagePath);
    if (id.isEmpty) {
      _scheduleAutoAdvance(_repo.slides.length);
      return;
    }
    if (pickedImagePath != null) {
      final finalPath =
          await MotivationImageService.instance.adopt(id, pickedImagePath!);
      await _repo.setImage(id, finalPath);
    }
    if (!mounted) return;
    final newIndex = _repo.slides.length - 1;
    _pageController?.animateToPage(
      newIndex,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
    _scheduleAutoAdvance(_repo.slides.length);
  }

  Future<void> _editSlide(MotivationSlide slide, int index) async {
    _autoTimer?.cancel();
    final hasImage = slide.imagePath != null;
    final controller = TextEditingController(text: slide.text);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit slide'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            hintText: hasImage ? 'Caption (optional)' : null,
          ),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ' delete'),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Delete'),
          ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Save')),
        ],
      ),
    );
    if (result == null) {
      _scheduleAutoAdvance(_repo.slides.length);
      return;
    }
    // Clearing the text deletes a text-only slide (there'd be nothing left
    // to show), but just clears the caption on one that still has a photo.
    if (result == ' delete' || (result.trim().isEmpty && !hasImage)) {
      await _removeWithUndo(slide, index);
    } else {
      await _repo.edit(slide.id, result);
    }
    _scheduleAutoAdvance(_repo.slides.length);
  }

  Future<void> _removeWithUndo(MotivationSlide slide, int index) async {
    await _repo.remove(slide.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed "${slide.text}"'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _repo.insertAt(index, slide),
        ),
      ));
  }

  /// Immediately stops auto-advance the moment the Settings toggle turns it
  /// off, and re-arms it (without resetting an already-running countdown) if
  /// it's turned back on.
  void _syncAutoAdvance(int slideCount) {
    if (!SettingsRepository.instance.motivationAutoAdvance) {
      _autoTimer?.cancel();
    } else if (_autoTimer == null && _pageController != null) {
      _scheduleAutoAdvance(slideCount);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GradientListener(
      builder: (context) => ValueListenableBuilder(
        valueListenable: SettingsRepository.instance.listenable(),
        builder: (context, __, ___) => ValueListenableBuilder(
          valueListenable: _repo.listenable(),
          builder: (context, box, _) {
            final slides = _repo.slides;
            _ensureController(slides.length);
            _syncAutoAdvance(slides.length);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: _countdownCard(),
                ),
                Expanded(child: _deck(slides)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _countdownCard() => const YearCountdownCard();

  Widget _deck(List<MotivationSlide> slides) {
    if (slides.isEmpty) return _welcomeCard();
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            onPageChanged: (_) => _scheduleAutoAdvance(slides.length),
            itemCount: slides.length + 1, // + trailing "add" card
            itemBuilder: (context, i) => i == slides.length
                ? _addCard()
                : _slideCard(slides[i], i),
          ),
        ),
        _dots(slides.length + 1),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _dots(int total) {
    final controller = _pageController;
    if (controller == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final page = controller.hasClients && controller.page != null
            ? controller.page!.round()
            : controller.initialPage;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < total; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == page ? 20 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: i == page
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        );
      },
    );
  }

  /// A stable colour for a slide that hasn't been custom-coloured — derived
  /// from its id (not its position) so it never shifts around on reorder.
  Color _defaultSlideColor(String id) {
    final hue = (id.hashCode % 360).abs().toDouble();
    return HSLColor.fromAHSL(1, hue, 0.55, 0.45).toColor();
  }

  /// Deep → bright stops from one seed colour, same derivation the app uses
  /// for its own custom-theme gradient, so a hand-picked slide colour still
  /// reads as "on brand" rather than a flat block of colour.
  LinearGradient _gradientFor(MotivationSlide slide) {
    final seed = slide.color != null
        ? Color(slide.color!)
        : _defaultSlideColor(slide.id);
    final hsl = HSLColor.fromColor(seed);
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        hsl
            .withLightness((hsl.lightness - 0.18).clamp(0.12, 0.45))
            .withSaturation((hsl.saturation + 0.05).clamp(0.0, 1.0))
            .toColor(),
        seed,
        hsl
            .withLightness((hsl.lightness + 0.20).clamp(0.55, 0.85))
            .withSaturation((hsl.saturation + 0.05).clamp(0.0, 1.0))
            .toColor(),
      ],
    );
  }

  Future<void> _customizeColor(MotivationSlide slide) async {
    _autoTimer?.cancel();
    final initial =
        slide.color != null ? Color(slide.color!) : _defaultSlideColor(slide.id);
    await showColorPickerSheet(
      context,
      initial: initial,
      onChanged: (color) => _repo.setColor(slide.id, color),
    );
    _scheduleAutoAdvance(_repo.slides.length);
  }

  static const _defaultFontSize = 26.0;
  static const _minFontSize = 16.0;
  static const _maxFontSize = 44.0;

  Future<void> _customizeFontSize(MotivationSlide slide) async {
    _autoTimer?.cancel();
    var value = slide.fontSize ?? _defaultFontSize;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Text size', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 220,
                child: _cardBackground(
                  slide,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        slide.text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: value,
                          fontWeight: FontWeight.w800,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Slider(
                value: value.clamp(_minFontSize, _maxFontSize),
                min: _minFontSize,
                max: _maxFontSize,
                divisions: ((_maxFontSize - _minFontSize) ~/ 2),
                label: value.round().toString(),
                onChanged: (v) {
                  setSheet(() => value = v);
                  _repo.setFontSize(slide.id, v);
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    setSheet(() => value = _defaultFontSize);
                    _repo.setFontSize(slide.id, null);
                  },
                  child: const Text('Reset to default'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    _scheduleAutoAdvance(_repo.slides.length);
  }

  Future<void> _pickImage(MotivationSlide slide) async {
    _autoTimer?.cancel();
    XFile? picked;
    try {
      picked = await ImagePicker()
          .pickImage(source: ImageSource.gallery, imageQuality: 85);
    } catch (_) {
      picked = null;
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
              content: Text('Could not open the photo picker.')));
      }
    }
    if (picked == null) {
      _scheduleAutoAdvance(_repo.slides.length);
      return;
    }
    final path =
        await MotivationImageService.instance.adopt(slide.id, picked.path);
    await _repo.setImage(slide.id, path);
    _scheduleAutoAdvance(_repo.slides.length);
  }

  /// Clears a slide's photo — and if that leaves it with no text either,
  /// there's nothing left to show, so it's removed the same as clearing the
  /// last of a text-only slide's text would.
  Future<void> _removeImage(MotivationSlide slide, int index) async {
    await MotivationImageService.instance.deleteImage(slide.id);
    if (slide.text.trim().isEmpty) {
      await _removeWithUndo(slide, index);
    } else {
      await _repo.setImage(slide.id, null);
    }
  }

  /// Straight to the picker for a slide with no photo yet; offers
  /// change/remove for one that already has one.
  Future<void> _onImageIconTap(MotivationSlide slide, int index) async {
    if (slide.imagePath == null) {
      await _pickImage(slide);
      return;
    }
    _autoTimer?.cancel();
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: const Text('Change photo'),
              onTap: () => Navigator.pop(context, 'change'),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image_outlined),
              title: const Text('Remove photo'),
              onTap: () => Navigator.pop(context, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (action == 'change') {
      await _pickImage(slide);
    } else if (action == 'remove') {
      await _removeImage(slide, index);
      _scheduleAutoAdvance(_repo.slides.length);
    } else {
      _scheduleAutoAdvance(_repo.slides.length);
    }
  }

  /// The card's background — a slide's photo (cropped to fill, with a dark
  /// scrim so the text stays readable) or, absent one, its colour gradient.
  Widget _cardBackground(MotivationSlide slide, {required Widget child}) {
    final gradient = _gradientFor(slide);
    final imagePath = slide.imagePath;
    return Container(
      decoration: BoxDecoration(
        gradient: imagePath == null ? gradient : null,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: gradient.colors.last.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imagePath != null)
              Image.file(
                File(imagePath),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) =>
                    Container(decoration: BoxDecoration(gradient: gradient)),
              ),
            if (imagePath != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.15),
                      Colors.black.withValues(alpha: 0.45),
                    ],
                  ),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }

  Widget _slideCard(MotivationSlide slide, int index) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: GestureDetector(
        onTap: () => _editSlide(slide, index),
        child: SizedBox(
          width: double.infinity,
          child: _cardBackground(
            slide,
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      slide.text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: slide.fontSize ?? _defaultFontSize,
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                        shadows: slide.imagePath == null
                            ? null
                            : const [
                                Shadow(
                                    color: Colors.black45,
                                    blurRadius: 6,
                                    offset: Offset(0, 1)),
                              ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 4,
                  top: 4,
                  child: IconButton(
                    tooltip: 'Photo',
                    onPressed: () => _onImageIconTap(slide, index),
                    icon: const Icon(Icons.image_outlined,
                        color: Colors.white70),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: IconButton(
                    tooltip: 'Text size',
                    onPressed: () => _customizeFontSize(slide),
                    icon:
                        const Icon(Icons.format_size, color: Colors.white70),
                  ),
                ),
                Positioned(
                  left: 4,
                  bottom: 4,
                  child: IconButton(
                    tooltip: 'Colour',
                    onPressed: () => _customizeColor(slide),
                    icon: const Icon(Icons.palette_outlined,
                        color: Colors.white70),
                  ),
                ),
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: IconButton(
                    tooltip: 'Delete',
                    onPressed: () => _removeWithUndo(slide, index),
                    icon: const Icon(Icons.delete_outline,
                        color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _addCard() {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: _addSlide,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant, width: 2),
            borderRadius: BorderRadius.circular(28),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_circle_outline, size: 48, color: scheme.primary),
              const SizedBox(height: 12),
              Text('Add a slide', style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      ),
    );
  }

  Widget _welcomeCard() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🌟', style: TextStyle(fontSize: 54)),
            const SizedBox(height: 12),
            Text('Write yourself a little motivation',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              '"Have a nice day", "Do something different" — a photo, a '
              'line of text, or both. Add as many as you like, then swipe '
              'through them any time.',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: Theme.of(context).hintColor),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _addSlide,
              icon: const Icon(Icons.add),
              label: const Text('Add your first slide'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a drag-to-reorder list of every slide — swiping through the deck
/// isn't a practical way to reorder many items, so that one action gets its
/// own sheet (same pattern as reordering expense categories).
Future<void> showMotivationReorderSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    enableDrag: false,
    builder: (context) => const _ReorderSlidesSheet(),
  );
}

class _ReorderSlidesSheet extends StatelessWidget {
  const _ReorderSlidesSheet();

  @override
  Widget build(BuildContext context) {
    final repo = MotivationRepository.instance;
    return SafeArea(
      top: false,
      child: ValueListenableBuilder(
        valueListenable: repo.listenable(),
        builder: (context, box, _) {
          final slides = repo.slides;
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
                  child: Text('Reorder lines',
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                Flexible(
                  child: slides.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          child: Text('Nothing to reorder yet.',
                              style: TextStyle(
                                  color: Theme.of(context).hintColor)),
                        )
                      : ReorderableListView.builder(
                          shrinkWrap: true,
                          buildDefaultDragHandles: false,
                          padding: const EdgeInsets.only(bottom: 12),
                          itemCount: slides.length,
                          // ignore: deprecated_member_use
                          onReorder: (oldIndex, newIndex) =>
                              repo.reorder(oldIndex, newIndex),
                          itemBuilder: (context, i) => ListTile(
                            key: ValueKey(slides[i].id),
                            title: Text(slides[i].text,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing: ReorderableDragStartListener(
                              index: i,
                              child: const Icon(Icons.drag_handle),
                            ),
                          ),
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
