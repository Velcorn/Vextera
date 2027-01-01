import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:extera_next/widgets/scroll_refresh_rate.dart';

Widget _list({Axis axis = Axis.vertical}) => Directionality(
  textDirection: TextDirection.ltr,
  child: ScrollRefreshRate(
    child: ListView.builder(
      scrollDirection: axis,
      itemExtent: 64,
      itemCount: 500,
      itemBuilder: (_, _) => const SizedBox.shrink(),
    ),
  ),
);

void main() {
  const channel = MethodChannel('xyz.extera.next/scroll');
  final calls = <bool>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'setScrolling');
          calls.add(call.arguments as bool);
          return null;
        });
  });

  testWidgets('one refresh request spans the drag and fling', (tester) async {
    await tester.pumpWidget(_list());
    expect(calls, isEmpty);
    await tester.fling(find.byType(ListView), const Offset(0, -300), 2000);
    await tester.pump(const Duration(milliseconds: 100));
    expect(calls, [true]);
    await tester.pumpAndSettle();
    expect(calls, [true, false]);
  });

  testWidgets('removing a moving list releases the request', (tester) async {
    await tester.pumpWidget(_list());
    await tester.fling(find.byType(ListView), const Offset(0, -300), 2000);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(calls, [true, false]);
  });

  testWidgets('horizontal lists do not change the rate', (tester) async {
    await tester.pumpWidget(_list(axis: Axis.horizontal));
    await tester.fling(find.byType(ListView), const Offset(-300, 0), 2000);
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });
}
