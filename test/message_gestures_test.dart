import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:extera_next/pages/chat/events/message_gestures.dart';

void main() {
  testWidgets('mouse clicks and drag selection share the message text', (
    tester,
  ) async {
    var taps = 0;
    final selections = <Offset>[];
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MessageGestures(
              enableSelection: true,
              selectionMode: false,
              onSelect: selections.add,
              onTap: () => taps++,
              child: const Text.rich(TextSpan(text: 'select this message')),
            ),
          ),
        ),
      ),
    );
    final bounds = tester.getRect(find.byType(Text));
    const mouse = PointerDeviceKind.mouse;
    final drag = await tester.startGesture(
      bounds.centerLeft + const Offset(1, 0),
      kind: mouse,
    );
    await drag.moveTo(bounds.center);
    await tester.pump();
    await drag.moveTo(bounds.centerRight);
    await drag.up();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(copied, 'select this message');
    expect(taps, 0);
    expect(selections, isEmpty);

    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(bounds.center, kind: mouse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(bounds.center, kind: mouse);
    expect(taps, 2);
    await tester.tapAt(
      bounds.center,
      kind: mouse,
      buttons: kSecondaryMouseButton,
    );
    expect(selections, [bounds.center]);
  });
}
