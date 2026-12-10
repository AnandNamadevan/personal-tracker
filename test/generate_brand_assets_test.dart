// Not a real test — a generator. Run it to (re)create the launcher icon and
// native splash images from the single source of truth in
// lib/widgets/app_logo.dart:
//
//   flutter test test/generate_brand_assets_test.dart
//
// It writes PNGs into android/app/src/main/res/** and assets/brand/.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_reminder/widgets/app_logo.dart';

const _densities = <String, double>{
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

Future<Uint8List> _renderPng(
  int px,
  void Function(Canvas canvas, Size size) draw,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  draw(canvas, Size(px.toDouble(), px.toDouble()));
  final image = await recorder.endRecording().toImage(px, px);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

Future<void> _write(String relPath, Uint8List bytes) async {
  final file = File('${Directory.current.path}/$relPath');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes);
}

void _fullIcon(Canvas canvas, Size size, {bool round = false}) {
  paintBrandBackground(canvas, size, round: round);
  final mark = size.width * 0.60;
  final off = (size.width - mark) / 2;
  canvas.save();
  canvas.translate(off, off);
  paintBrandMark(canvas, Size(mark, mark));
  canvas.restore();
}

void _adaptiveForeground(Canvas canvas, Size size) {
  // 108dp canvas, ~66dp safe zone — keep the mark ~42% of the full width.
  final mark = size.width * 0.44;
  final off = (size.width - mark) / 2;
  canvas.save();
  canvas.translate(off, off);
  paintBrandMark(canvas, Size(mark, mark));
  canvas.restore();
}

void main() {
  test('generate brand assets', () async {
    // Legacy square + round launcher icons (48dp base).
    for (final entry in _densities.entries) {
      final px = (48 * entry.value).round();
      await _write(
        'android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png',
        await _renderPng(px, (c, s) => _fullIcon(c, s)),
      );
      await _write(
        'android/app/src/main/res/mipmap-${entry.key}/ic_launcher_round.png',
        await _renderPng(px, (c, s) => _fullIcon(c, s, round: true)),
      );
    }

    // Adaptive-icon foreground (108dp base, transparent).
    for (final entry in _densities.entries) {
      final px = (108 * entry.value).round();
      await _write(
        'android/app/src/main/res/drawable-${entry.key}/ic_launcher_foreground.png',
        await _renderPng(px, _adaptiveForeground),
      );
    }

    // Native splash logo — mark on transparent, ~120dp.
    for (final entry in _densities.entries) {
      final px = (120 * entry.value).round();
      await _write(
        'android/app/src/main/res/drawable-${entry.key}/brand_splash_logo.png',
        await _renderPng(px, (c, s) {
          final mark = s.width * 0.9;
          final off = (s.width - mark) / 2;
          c.translate(off, off);
          paintBrandMark(c, Size(mark, mark));
        }),
      );
    }

    // High-res master for the Play Store listing / sharing.
    await _write(
      'assets/brand/app_logo.png',
      await _renderPng(1024, (c, s) => _fullIcon(c, s)),
    );

    // Sanity: files exist and are non-trivial.
    final sample = File(
        '${Directory.current.path}/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png');
    expect(await sample.exists(), isTrue);
    expect((await sample.length()) > 500, isTrue);
  });
}
