import 'package:flutter/material.dart';

/// A lightweight HSL colour picker (hue / saturation / lightness sliders plus
/// quick swatches). [onChanged] fires live on every drag so the caller can
/// preview the change; the sheet just closes on "Done".
Future<void> showColorPickerSheet(
  BuildContext context, {
  required Color initial,
  required ValueChanged<Color> onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) =>
        _ColorPickerSheet(initial: initial, onChanged: onChanged),
  );
}

const _gradientSliderTheme = SliderThemeData(
  trackHeight: 12,
  activeTrackColor: Colors.transparent,
  inactiveTrackColor: Colors.transparent,
  thumbColor: Colors.white,
  overlayColor: Colors.white24,
  thumbShape: RoundSliderThumbShape(enabledThumbRadius: 10),
);

const _swatches = <Color>[
  Color(0xFFEF5350),
  Color(0xFFEC407A),
  Color(0xFFAB47BC),
  Color(0xFF7E57C2),
  Color(0xFF5C6BC0),
  Color(0xFF42A5F5),
  Color(0xFF29B6F6),
  Color(0xFF26C6DA),
  Color(0xFF26A69A),
  Color(0xFF66BB6A),
  Color(0xFF9CCC65),
  Color(0xFFD4E157),
  Color(0xFFFFCA28),
  Color(0xFFFFA726),
  Color(0xFFFF7043),
  Color(0xFF8D6E63),
  Color(0xFF78909C),
  Color(0xFF006064),
  Color(0xFF1A237E),
  Color(0xFF880E4F),
];

class _ColorPickerSheet extends StatefulWidget {
  final Color initial;
  final ValueChanged<Color> onChanged;
  const _ColorPickerSheet({required this.initial, required this.onChanged});

  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  late HSLColor _hsl;

  @override
  void initState() {
    super.initState();
    _hsl = HSLColor.fromColor(widget.initial);
    // Keep saturation/lightness in a range that produces a usable accent.
    _hsl = _hsl.withSaturation(_hsl.saturation.clamp(0.35, 1.0));
    _hsl = _hsl.withLightness(_hsl.lightness.clamp(0.30, 0.70));
  }

  Color get _color => _hsl.toColor();

  void _emit() => widget.onChanged(_color);

  String get _hex =>
      '#${_color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 4,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: _color,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: _color.withValues(alpha: 0.5), blurRadius: 16),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Custom colour',
                      style: Theme.of(context).textTheme.titleMedium),
                  Text(_hex,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontFamily: 'monospace',
                          color: Theme.of(context).hintColor)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          _gradientSlider(
            label: 'Hue',
            value: _hsl.hue,
            max: 360,
            gradient: const [
              Color(0xFFFF0000),
              Color(0xFFFFFF00),
              Color(0xFF00FF00),
              Color(0xFF00FFFF),
              Color(0xFF0000FF),
              Color(0xFFFF00FF),
              Color(0xFFFF0000),
            ],
            onChanged: (v) => setState(() {
              _hsl = _hsl.withHue(v);
              _emit();
            }),
          ),
          _gradientSlider(
            label: 'Saturation',
            value: _hsl.saturation,
            max: 1,
            gradient: [
              HSLColor.fromAHSL(1, _hsl.hue, 0, _hsl.lightness).toColor(),
              HSLColor.fromAHSL(1, _hsl.hue, 1, _hsl.lightness).toColor(),
            ],
            onChanged: (v) => setState(() {
              _hsl = _hsl.withSaturation(v);
              _emit();
            }),
          ),
          _gradientSlider(
            label: 'Brightness',
            value: _hsl.lightness,
            max: 1,
            gradient: [
              HSLColor.fromAHSL(1, _hsl.hue, _hsl.saturation, 0.15).toColor(),
              HSLColor.fromAHSL(1, _hsl.hue, _hsl.saturation, 0.5).toColor(),
              HSLColor.fromAHSL(1, _hsl.hue, _hsl.saturation, 0.85).toColor(),
            ],
            onChanged: (v) => setState(() {
              _hsl = _hsl.withLightness(v.clamp(0.2, 0.8));
              _emit();
            }),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in _swatches)
                GestureDetector(
                  onTap: () => setState(() {
                    _hsl = HSLColor.fromColor(c);
                    _emit();
                  }),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: (_color.toARGB32() == c.toARGB32())
                            ? Theme.of(context).colorScheme.onSurface
                            : Colors.transparent,
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Widget _gradientSlider({
    required String label,
    required double value,
    required double max,
    required List<Color> gradient,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelMedium),
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: gradient),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              SliderTheme(
                data: _gradientSliderTheme,
                child: Slider(
                  value: value.clamp(0, max),
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
