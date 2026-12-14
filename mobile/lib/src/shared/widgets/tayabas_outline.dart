import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants/tayabas_boundary.dart';

/// The search-radius picture drawn on the city outline: a pin, a dashed ring
/// and a few dots. It is only an illustration; the dots are not real people
/// or jobs. Coordinates are in the outline's 360-wide space, as the website's
/// `AboutView` draws them.
class RadiusPicture {
  const RadiusPicture({
    required this.letter,
    required this.squareDots,
    this.pin = const Offset(132, 114),
    this.radius = 58,
    this.dots = const [
      Offset(181, 110),
      Offset(95, 115),
      Offset(147, 148),
      Offset(150, 127),
      Offset(135, 63),
      Offset(96, 84),
      Offset(125, 154),
    ],
  });

  final String letter;
  final bool squareDots;
  final Offset pin;
  final double radius;
  final List<Offset> dots;
}

const _outlineWidth = 360.0;
const _outlinePad = 12.0;

// The city's boundary projected once (equirectangular, scaled by
// cos(latitude) so the shape isn't stretched), as the website does.
class _Outline {
  _Outline._(this.path, this.height);

  final Path path;
  final double height;

  static final _Outline instance = _build();

  static _Outline _build() {
    final pts = tayabasCityBoundary;
    final meanLat = pts.fold<double>(0, (sum, p) => sum + p[0]) / pts.length;
    final k = math.cos(meanLat * math.pi / 180);
    final xs = [for (final p in pts) p[1] * k];
    final ys = [for (final p in pts) -p[0]];
    final minX = xs.reduce(math.min);
    final minY = ys.reduce(math.min);
    final scale =
        (_outlineWidth - _outlinePad * 2) / (xs.reduce(math.max) - minX);
    final height = ((ys.reduce(math.max) - minY) * scale + _outlinePad * 2)
        .roundToDouble();
    final path = Path();
    for (var i = 0; i < pts.length; i++) {
      final x = (xs[i] - minX) * scale + _outlinePad;
      final y = (ys[i] - minY) * scale + _outlinePad;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return _Outline._(path, height);
  }
}

/// The Tayabas City boundary (OpenStreetMap data) for the About Us screens.
class TayabasOutline extends StatelessWidget {
  const TayabasOutline({
    super.key,
    this.dark = false,
    this.label = 'Map of the Tayabas City boundary',
    this.picture,
    this.maxWidth = 360,
  });

  final bool dark;
  final String label;
  final RadiusPicture? picture;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final outline = _Outline.instance;
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: AspectRatio(
            aspectRatio: _outlineWidth / outline.height,
            child: CustomPaint(
              painter: _OutlinePainter(outline.path, dark, picture),
            ),
          ),
        ),
      ),
    );
  }
}

class _OutlinePainter extends CustomPainter {
  const _OutlinePainter(this.path, this.dark, this.picture);

  final Path path;
  final bool dark;
  final RadiusPicture? picture;

  static const _accent = Color(0xFF9EBF5E);
  static const _ink = Color(0xFF1F2A19);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _outlineWidth);
    canvas.drawPath(
      path,
      Paint()..color = dark ? const Color(0xFF2C3A22) : const Color(0xFFD9E6BD),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = dark ? _accent : const Color(0xFF3F5A1F),
    );
    final picture = this.picture;
    if (picture != null) {
      // Whatever is drawn on the map stays inside the city.
      canvas.save();
      canvas.clipPath(path);
      _paintPicture(canvas, picture);
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintPicture(Canvas canvas, RadiusPicture picture) {
    final ring = Path()
      ..addOval(Rect.fromCircle(center: picture.pin, radius: picture.radius));
    canvas.drawCircle(
      picture.pin,
      picture.radius,
      Paint()..color = const Color(0x2E9EBF5E),
    );
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = _accent;
    for (final metric in ring.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 11) {
        canvas.drawPath(
          metric.extractPath(d, math.min(d + 6, metric.length)),
          dash,
        );
      }
    }
    final dotFill = Paint()..color = _accent;
    final dotLine = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = _ink;
    for (final dot in picture.dots) {
      if (picture.squareDots) {
        final box = RRect.fromRectAndRadius(
          Rect.fromCenter(center: dot, width: 9, height: 9),
          const Radius.circular(2),
        );
        canvas.drawRRect(box, dotFill);
        canvas.drawRRect(box, dotLine);
      } else {
        canvas.drawCircle(dot, 4.5, dotFill);
        canvas.drawCircle(dot, 4.5, dotLine);
      }
    }
    canvas.drawCircle(picture.pin, 11, Paint()..color = Colors.white);
    canvas.drawCircle(
      picture.pin,
      11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..color = _accent,
    );
    final text = TextPainter(
      text: TextSpan(
        text: picture.letter,
        style: const TextStyle(
          color: _ink,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, picture.pin - Offset(text.width / 2, text.height / 2));
  }

  @override
  bool shouldRepaint(covariant _OutlinePainter old) =>
      old.dark != dark || old.picture != picture || old.path != path;
}
