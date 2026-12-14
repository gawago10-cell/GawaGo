import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gawago_mobile/src/shared/widgets/grow_wrap.dart';

Widget _host(double width, List<Widget> children) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        child: GrowWrap(spacing: 10, runSpacing: 6, children: children),
      ),
    ),
  );
}

void main() {
  testWidgets('children share the spare width of their line equally', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(300, const [
        SizedBox(key: Key('a'), width: 100, height: 20),
        SizedBox(key: Key('b'), width: 60, height: 20),
        SizedBox(key: Key('c'), width: 40, height: 20),
      ]),
    );
    // 200 wide plus two gaps of 10 leaves 80, a third each.
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    final c = tester.getRect(find.byKey(const Key('c')));
    expect(a.width, moreOrLessEquals(100 + 80 / 3));
    expect(b.width, moreOrLessEquals(60 + 80 / 3));
    expect(c.width, moreOrLessEquals(40 + 80 / 3));
    expect(b.left - a.right, moreOrLessEquals(10));
    expect(c.right, moreOrLessEquals(300));
  });

  testWidgets('a child that does not fit starts a new line and fills it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(300, const [
        SizedBox(key: Key('a'), width: 200, height: 20),
        SizedBox(key: Key('b'), width: 150, height: 30),
      ]),
    );
    final a = tester.getRect(find.byKey(const Key('a')));
    final b = tester.getRect(find.byKey(const Key('b')));
    expect(a.width, 300);
    expect(b.width, 300);
    expect(b.top, a.bottom + 6);
    expect(tester.getSize(find.byType(GrowWrap)).height, 20 + 6 + 30);
  });

  testWidgets('a child wider than the line is held to the line', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(120, const [SizedBox(key: Key('a'), width: 400, height: 20)]),
    );
    expect(tester.getSize(find.byKey(const Key('a'))).width, 120);
    expect(tester.takeException(), isNull);
  });
}
