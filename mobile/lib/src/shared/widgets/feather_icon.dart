import 'package:flutter/widgets.dart';

/// The website's outline icons (Feather: 24-unit grid, 2-unit round
/// stroke), drawn from the same SVG path data so a screen can show the
/// web's exact icon instead of a Material lookalike.
///
/// Each icon is a list of SVG path `d` strings; circles, rects, lines and
/// polylines are written as paths.
class FeatherIcons {
  FeatherIcons._();

  static const flag = [
    'M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z',
    'M4 22L4 15',
  ];
  static const creditCard = [
    'M3 4H21A2 2 0 0 1 23 6V18A2 2 0 0 1 21 20H3A2 2 0 0 1 1 18V6A2 2 0 0 1 3 4Z',
    'M1 10L23 10',
  ];
  static const star = [
    'M12 2L15 8.5L22 9.5L17 14.5L18.3 21.5L12 18L5.7 21.5L7 14.5L2 9.5L9 8.5L12 2Z',
  ];
  static const clock = [
    'M2 12A10 10 0 1 0 22 12A10 10 0 1 0 2 12Z',
    'M12 6L12 12L16 14',
  ];
  static const alertTriangle = [
    'M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3L13.71 3.86a2 2 0 00-3.42 0z',
    'M12 9L12 13',
    'M12 17L12.01 17',
  ];
  static const messageCircle = [
    'M21 11.5a8.38 8.38 0 01-.9 3.8 8.5 8.5 0 01-7.6 4.7 8.38 8.38 0 01-3.8-.9'
        'L3 21l1.9-5.7a8.38 8.38 0 01-.9-3.8 8.5 8.5 0 014.7-7.6 8.38 8.38 0 '
        '013.8-.9h.5a8.48 8.48 0 018 8v.5z',
  ];
  static const camera = [
    'M23 19a2 2 0 01-2 2H3a2 2 0 01-2-2V8a2 2 0 012-2h4l2-3h6l2 3h4a2 2 0 012 2z',
    'M8 13A4 4 0 1 0 16 13A4 4 0 1 0 8 13Z',
  ];
  static const checkCircle = [
    'M2 12A10 10 0 1 0 22 12A10 10 0 1 0 2 12Z',
    'M9 12L11 14L15 10',
  ];
}

/// Draws one of [FeatherIcons] at [size] in [color]. Decorative: it adds
/// nothing for screen readers, like the web's `aria-hidden` SVGs.
class FeatherIcon extends StatelessWidget {
  const FeatherIcon(
    this.paths, {
    super.key,
    this.size = 24,
    required this.color,
    this.strokeWidth = 2,
  });

  final List<String> paths;
  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _FeatherPainter(paths, color, strokeWidth)),
    );
  }
}

class _FeatherPainter extends CustomPainter {
  _FeatherPainter(this.paths, this.color, this.strokeWidth);

  final List<String> paths;
  final Color color;
  final double strokeWidth;

  static final Map<String, Path> _cache = {};

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    for (final d in paths) {
      canvas.drawPath(_cache.putIfAbsent(d, () => parseSvgPath(d)), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FeatherPainter old) =>
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      !identical(old.paths, paths);
}

/// Turns SVG path data into a [Path]. Handles M, L, H, V, C, S, A and Z,
/// absolute and relative, including packed arc flags ("0 01-.9 3.8").
@visibleForTesting
Path parseSvgPath(String d) => _SvgPathReader(d).read();

class _SvgPathReader {
  _SvgPathReader(this.d);

  final String d;
  int _i = 0;

  static final _number = RegExp(r'[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?');
  static final _letter = RegExp(r'[A-Za-z]');

  void _skip() {
    while (_i < d.length && (d[_i] == ' ' || d[_i] == ',' || d[_i] == '\n')) {
      _i++;
    }
  }

  bool _hasNumber() {
    _skip();
    if (_i >= d.length) return false;
    final c = d.codeUnitAt(_i);
    return (c >= 48 && c <= 57) || c == 45 || c == 43 || c == 46;
  }

  double _num() {
    _skip();
    final m = _number.matchAsPrefix(d, _i);
    if (m == null) throw FormatException('Expected a number', d, _i);
    _i = m.end;
    return double.parse(m.group(0)!);
  }

  bool _flag() {
    _skip();
    final c = d[_i++];
    if (c != '0' && c != '1') throw FormatException('Expected a flag', d, _i);
    return c == '1';
  }

  Path read() {
    final path = Path();
    var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0;
    // The second control point of the last cubic, for S.
    double? lastCx, lastCy;
    String? command;
    while (true) {
      _skip();
      if (_i >= d.length) break;
      final c = d[_i];
      if (_letter.hasMatch(c)) {
        command = c;
        _i++;
      } else if (command == null) {
        throw FormatException('Expected a command', d, _i);
      } else if (command == 'M') {
        command = 'L';
      } else if (command == 'm') {
        command = 'l';
      }
      final rel = command.toLowerCase() == command;
      final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
      double? nextCx, nextCy;
      switch (command.toUpperCase()) {
        case 'M':
          x = ox + _num();
          y = oy + _num();
          startX = x;
          startY = y;
          path.moveTo(x, y);
        case 'L':
          x = ox + _num();
          y = oy + _num();
          path.lineTo(x, y);
        case 'H':
          x = ox + _num();
          path.lineTo(x, y);
        case 'V':
          y = oy + _num();
          path.lineTo(x, y);
        case 'C':
          final x1 = ox + _num(), y1 = oy + _num();
          final x2 = ox + _num(), y2 = oy + _num();
          x = ox + _num();
          y = oy + _num();
          path.cubicTo(x1, y1, x2, y2, x, y);
          nextCx = x2;
          nextCy = y2;
        case 'S':
          final x1 = lastCx == null ? x : 2 * x - lastCx;
          final y1 = lastCy == null ? y : 2 * y - lastCy;
          final x2 = ox + _num(), y2 = oy + _num();
          x = ox + _num();
          y = oy + _num();
          path.cubicTo(x1, y1, x2, y2, x, y);
          nextCx = x2;
          nextCy = y2;
        case 'A':
          final rx = _num(), ry = _num(), rotation = _num();
          final large = _flag(), sweep = _flag();
          x = ox + _num();
          y = oy + _num();
          path.arcToPoint(
            Offset(x, y),
            radius: Radius.elliptical(rx, ry),
            rotation: rotation,
            largeArc: large,
            clockwise: sweep,
          );
        case 'Z':
          path.close();
          x = startX;
          y = startY;
        default:
          throw FormatException('Unsupported command $command', d, _i);
      }
      lastCx = nextCx;
      lastCy = nextCy;
      // Z takes no numbers: the next thing must be a command.
      if (command.toUpperCase() == 'Z' && _hasNumber()) {
        throw FormatException('Numbers after Z', d, _i);
      }
    }
    return path;
  }
}
