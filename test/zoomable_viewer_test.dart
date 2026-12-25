import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:extera_next/widgets/zoomable_viewer.dart';

const _center = Offset(400, 300);

class _Pager extends StatefulWidget {
  const _Pager();

  @override
  State<_Pager> createState() => _PagerState();
}

class _PagerState extends State<_Pager> {
  bool locked = false;
  int page = 0;
  bool closed = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => closed = true,
    child: PageView(
      scrollDirection: Axis.vertical,
      physics: locked ? const NeverScrollableScrollPhysics() : null,
      onPageChanged: (value) => page = value,
      children: [
        ZoomableViewer(
          onZoomStatusChanged: (value) => setState(() => locked = value),
          child: const ColoredBox(
            color: Colors.blue,
            child: SizedBox(width: 600, height: 400),
          ),
        ),
        const SizedBox.expand(),
      ],
    ),
  );
}

Future<_PagerState> _show(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: _Pager()));
  return tester.state<_PagerState>(find.byType(_Pager));
}

TransformationController _controller(WidgetTester tester) => tester
    .widget<InteractiveViewer>(find.byType(InteractiveViewer))
    .transformationController!;

Future<void> _doubleTap(WidgetTester tester, [Offset point = _center]) async {
  await tester.tapAt(point);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(point);
  await tester.pumpAndSettle();
}

Future<void> _page(WidgetTester tester) async {
  await tester.dragFrom(_center, const Offset(0, -450));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('disposes an untouched viewer without errors', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ZoomableViewer(child: SizedBox())),
    );
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('double tap cycles through zoom levels', (tester) async {
    await _show(tester);
    final controller = _controller(tester);
    expect(controller.value, Matrix4.identity());
    for (final scale in [2.5, 5.0, 1.0]) {
      await _doubleTap(tester);
      expect(controller.value.getMaxScaleOnAxis(), scale);
    }
    expect(controller.value, Matrix4.identity());
  });

  testWidgets(
    'vertical pinch beats paging and double tap advances from 3 to 5',
    (tester) async {
      final pager = await _show(tester);
      final controller = _controller(tester);
      final top = await tester.startGesture(const Offset(400, 240));
      final bottom = await tester.startGesture(const Offset(400, 360));
      await tester.pump();
      // Cross vertical drag slop before the pinch reaches scale slop.
      await top.moveBy(const Offset(0, -24));
      await tester.pump();
      await bottom.moveBy(const Offset(0, 36));
      await tester.pump();
      await top.moveBy(const Offset(0, -132));
      await bottom.moveBy(const Offset(0, 120));
      await tester.pump();
      await top.up();
      await bottom.up();
      await tester.pumpAndSettle();
      expect(controller.value.getMaxScaleOnAxis(), closeTo(3, 0.01));
      expect(pager.page, 0);
      await _doubleTap(tester);
      expect(controller.value.getMaxScaleOnAxis(), 5);
    },
  );

  testWidgets('tap stays anchored and corner zoom leaves no gaps', (
    tester,
  ) async {
    await _show(tester);
    final controller = _controller(tester);
    const point = Offset(350, 260);
    await _doubleTap(tester, point);
    expect(controller.toScene(point), offsetMoreOrLessEquals(point));
    await _doubleTap(tester, const Offset(799, 599));
    final matrix = controller.value;
    expect(matrix.getMaxScaleOnAxis(), 5);
    expect(matrix.getTranslation().x, inInclusiveRange(-3200, 0));
    expect(matrix.getTranslation().y, inInclusiveRange(-2400, 0));
  });

  testWidgets('one finger pages at scale one', (tester) async {
    final pager = await _show(tester);
    await _page(tester);
    expect(pager.page, 1);
  });

  testWidgets('paging resumes only after zooming out', (tester) async {
    final pager = await _show(tester);
    await _doubleTap(tester);
    await _page(tester);
    expect(pager.page, 0);
    await _doubleTap(tester);
    await _doubleTap(tester);
    await _page(tester);
    expect(pager.page, 1);
  });

  testWidgets('only taps outside the image close the viewer', (tester) async {
    final pager = await _show(tester);
    await tester.tapAt(_center);
    await tester.pumpAndSettle();
    expect(pager.closed, isFalse);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(pager.closed, isTrue);
  });
}
