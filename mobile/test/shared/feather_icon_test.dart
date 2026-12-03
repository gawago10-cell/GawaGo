import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/widgets/feather_icon.dart';

void main() {
  // Path.getBounds counts curve control points; walk the outline instead.
  Rect tight(Path path) {
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d <= metric.length; d += 0.005) {
        final p = metric.getTangentForOffset(d)!.position;
        if (p.dx < l) l = p.dx;
        if (p.dy < t) t = p.dy;
        if (p.dx > r) r = p.dx;
        if (p.dy > b) b = p.dy;
      }
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  Rect bounds(String d) => tight(parseSvgPath(d));

  void expectRect(Rect actual, Rect expected) {
    expect(actual.left, closeTo(expected.left, 0.05));
    expect(actual.top, closeTo(expected.top, 0.05));
    expect(actual.right, closeTo(expected.right, 0.05));
    expect(actual.bottom, closeTo(expected.bottom, 0.05));
  }

  test('reads lines, H/V and relative moves', () {
    expectRect(bounds('M1 10L23 10'), const Rect.fromLTRB(1, 10, 23, 10));
    expectRect(bounds('M2 3h4v5'), const Rect.fromLTRB(2, 3, 6, 8));
    // Pairs after M are line-tos.
    expectRect(bounds('M12 6 12 12 16 14'), const Rect.fromLTRB(12, 6, 16, 14));
  });

  test('the flag stays on the web icon\'s grid (S reflects controls)', () {
    // Pole from y 22 up to 15, cloth from x 4 to 20 and y 2..16.
    final cloth = parseSvgPath(FeatherIcons.flag.first);
    expect(cloth.contains(const Offset(12, 9)), isTrue);
    final b = tight(cloth);
    expect(b.left, closeTo(4, 0.05));
    expect(b.right, closeTo(20, 0.05));
    expect(b.top, greaterThanOrEqualTo(2));
    expect(b.bottom, lessThanOrEqualTo(16.1));
    expectRect(
      bounds(FeatherIcons.flag.last),
      const Rect.fromLTRB(4, 15, 4, 22),
    );
  });

  test('reads arcs, with packed flags, as circles and rounded corners', () {
    expectRect(
      bounds(FeatherIcons.clock.first),
      const Rect.fromLTRB(2, 2, 22, 22),
    );
    expectRect(
      bounds(FeatherIcons.creditCard.first),
      const Rect.fromLTRB(1, 4, 23, 20),
    );
    // "a2 2 0 001.71 3" packs large-arc 0 and sweep 0.
    final triangle = bounds(FeatherIcons.alertTriangle.first);
    expect(triangle.top, closeTo(2.897, 0.01)); // the rounded apex
    expect(triangle.bottom, closeTo(21, 0.01));
    expect(triangle.left, inInclusiveRange(1, 1.82));
    expect(triangle.right, inInclusiveRange(22.18, 23));
    expect(triangle.center.dx, closeTo(12, 0.01));
    final camera = bounds(FeatherIcons.camera.first);
    expectRect(camera, const Rect.fromLTRB(1, 3, 23, 21));
    final bubble = bounds(FeatherIcons.messageCircle.first);
    expect(bubble.left, closeTo(3, 0.05));
    expect(bubble.bottom, closeTo(21, 0.05));
    expect(bubble.right, closeTo(21, 0.1));
  });

  test('rejects broken path data', () {
    expect(() => parseSvgPath('12 4'), throwsFormatException);
    expect(() => parseSvgPath('M1 1A2 2 0 2 0 3 3'), throwsFormatException);
  });

  testWidgets('paints at the asked size and adds nothing for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: FeatherIcon(FeatherIcons.flag, size: 19, color: Colors.green),
        ),
      ),
    );
    expect(tester.getSize(find.byType(FeatherIcon)), const Size(19, 19));
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
