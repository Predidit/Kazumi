import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/video/edge_swipe_back_detector.dart';

Future<void> mountDetector(
  WidgetTester tester, {
  required VoidCallback onSwipeBack,
  TextDirection direction = TextDirection.ltr,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Stack(
          children: [
            const ColoredBox(color: Colors.black),
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: 20,
              child: EdgeSwipeBackDetector(onSwipeBack: onSwipeBack),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> slowDrag(
  WidgetTester tester, {
  double firstStep = 15,
  double secondStep = 15,
}) async {
  final gesture = await tester.startGesture(const Offset(4, 100));
  await gesture.moveBy(Offset(firstStep, 0));
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.moveBy(Offset(secondStep, 0));
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('long swipe from the leading edge reports swipe back',
      (tester) async {
    var calls = 0;
    await mountDetector(tester, onSwipeBack: () => calls++);

    await tester.dragFrom(const Offset(4, 100), const Offset(120, 0));
    await tester.pumpAndSettle();

    expect(calls, 1);
  });

  testWidgets('short slow drag from the edge does not report swipe back',
      (tester) async {
    var calls = 0;
    await mountDetector(tester, onSwipeBack: () => calls++);

    await slowDrag(tester, firstStep: 10, secondStep: 10);

    expect(calls, 0);
  });

  testWidgets('swipe away from the edge does not report swipe back',
      (tester) async {
    var calls = 0;
    await mountDetector(tester, onSwipeBack: () => calls++);

    final gesture = await tester.startGesture(const Offset(16, 100));
    await gesture.moveBy(const Offset(-60, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(calls, 0);
  });

  testWidgets('RTL swipe from the right edge reports swipe back',
      (tester) async {
    var calls = 0;
    await mountDetector(
      tester,
      onSwipeBack: () => calls++,
      direction: TextDirection.rtl,
    );

    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.dragFrom(Offset(size.width - 4, 100), const Offset(-120, 0));
    await tester.pumpAndSettle();

    expect(calls, 1);
  });

  testWidgets('a rejected drag does not leak distance into the next drag',
      (tester) async {
    var calls = 0;
    await mountDetector(tester, onSwipeBack: () => calls++);

    await slowDrag(tester);
    expect(calls, 0);

    // 30 + 30 would pass the distance trigger if the first drag leaked.
    await slowDrag(tester);
    expect(calls, 0);
  });
}
