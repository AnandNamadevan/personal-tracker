import 'package:flutter/material.dart';

/// The brand gradient for the Personal Tracker logo — a fixed teal→emerald so
/// the app mark stays recognisable regardless of the user's chosen theme.
const List<Color> kBrandGradient = [
  Color(0xFF0C5A52),
  Color(0xFF0E9C8E),
  Color(0xFF37D1A6),
];

const Color kBrandInk = Color(0xFF0E9C8E);

/// Fills [size] with the rounded-square (or round) brand tile: the gradient
/// plus a soft top-left sheen.
void paintBrandBackground(Canvas canvas, Size size, {bool round = false}) {
  final rect = Offset.zero & size;
  final clip = round
      ? (Path()..addOval(rect))
      : (Path()
        ..addRRect(RRect.fromRectAndRadius(
            rect, Radius.circular(size.width * 0.235))));
  canvas.save();
  canvas.clipPath(clip);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: kBrandGradient,
      ).createShader(rect),
  );
  final sheenCenter = Offset(size.width * 0.22, size.height * 0.16);
  final sheenRect =
      Rect.fromCircle(center: sheenCenter, radius: size.width * 0.6);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: 0.24),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(sheenRect),
  );
  canvas.restore();
}

/// Draws the white check-mark + spark, filling [size]. The caller positions it.
void paintBrandMark(Canvas canvas, Size size, {Color color = Colors.white}) {
  final w = size.width;
  final h = size.height;

  final check = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = w * 0.128
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  canvas.drawPath(
    Path()
      ..moveTo(w * 0.15, h * 0.55)
      ..lineTo(w * 0.41, h * 0.80)
      ..lineTo(w * 0.80, h * 0.33),
    check,
  );

  // Four-point spark, set clear of the tip of the check.
  final c = Offset(w * 0.85, h * 0.14);
  final s = w * 0.093;
  canvas.drawPath(
    Path()
      ..moveTo(c.dx, c.dy - s)
      ..quadraticBezierTo(c.dx + s * 0.30, c.dy - s * 0.30, c.dx + s, c.dy)
      ..quadraticBezierTo(c.dx + s * 0.30, c.dy + s * 0.30, c.dx, c.dy + s)
      ..quadraticBezierTo(c.dx - s * 0.30, c.dy + s * 0.30, c.dx - s, c.dy)
      ..quadraticBezierTo(c.dx - s * 0.30, c.dy - s * 0.30, c.dx, c.dy - s)
      ..close(),
    Paint()..color = color,
  );
}

/// The Personal Tracker logo as a widget (resolution-independent — no asset).
class AppLogo extends StatelessWidget {
  final double size;

  /// When false, draws just the mark (in [kBrandInk]) with no gradient tile.
  final bool showTile;

  const AppLogo({super.key, this.size = 96, this.showTile = true});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _LogoPainter(showTile: showTile)),
    );
  }
}

class _LogoPainter extends CustomPainter {
  final bool showTile;
  _LogoPainter({required this.showTile});

  @override
  void paint(Canvas canvas, Size size) {
    if (showTile) paintBrandBackground(canvas, size);
    final markSize = size.width * (showTile ? 0.62 : 0.94);
    final offset = (size.width - markSize) / 2;
    canvas.save();
    canvas.translate(offset, offset);
    paintBrandMark(canvas, Size(markSize, markSize),
        color: showTile ? Colors.white : kBrandInk);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LogoPainter old) => old.showTile != showTile;
}
