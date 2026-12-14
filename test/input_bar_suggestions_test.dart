import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/pages/chat/input_bar.dart';
import 'package:extera_next/widgets/matrix.dart';

class _Client extends Fake implements Client {
  @override
  final Map<String, BasicEvent> accountData = {};
}

class _Room extends Fake implements Room {
  _Room(this.client);

  @override
  final Client client;

  @override
  final Map<String, Map<String, StrippedStateEvent>> states = {};
}

class _MatrixState extends MatrixState {
  @override
  final Client client = _Client();
}

Future<TextEditingController> _showSuggestions(
  WidgetTester tester,
  String query,
) async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  await tester.binding.setSurfaceSize(const Size(480, 260));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = TextEditingController();
  final focus = FocusNode();
  final visible = ValueNotifier(false);
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  addTearDown(visible.dispose);
  final matrix = _MatrixState();
  await tester.pumpWidget(
    Provider<MatrixState>.value(
      value: matrix,
      child: MaterialApp(
        home: Scaffold(
          bottomNavigationBar: InputBar(
            room: _Room(matrix.client),
            controller: controller,
            focusNode: focus,
            suggestionsVisible: visible,
            decoration: const InputDecoration(),
            onChanged: (_) {},
            onSubmitted: (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.enterText(find.byType(TextField), query);
  await tester.pumpAndSettle();
  return controller;
}

String _checkHighlight(WidgetTester tester, int index) {
  final rows = find.byType(ListTile);
  final selected = find.byWidgetPredicate((w) => w is ListTile && w.selected);
  expect(selected, findsOneWidget);
  expect(tester.element(selected), tester.element(rows.at(index)));
  final viewport = tester.getRect(
    find.ancestor(of: selected, matching: find.byType(SingleChildScrollView)),
  );
  final row = tester.getRect(selected);
  expect(row.top, greaterThanOrEqualTo(viewport.top));
  expect(row.bottom, lessThanOrEqualTo(viewport.bottom));
  return tester
      .widget<Text>(
        find.descendant(of: selected, matching: find.byType(Text)).first,
      )
      .data!;
}

void main() {
  testWidgets('Arrow Down keeps each emoji visible and Enter inserts it', (
    tester,
  ) async {
    final controller = await _showSuggestions(tester, ':s');
    expect(find.byType(ListTile).evaluate().length, greaterThan(10));
    var emoji = _checkHighlight(tester, 0);
    for (var i = 1; i <= 10; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      emoji = _checkHighlight(tester, i);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '$emoji ');
  });

  testWidgets('Arrow Up wraps to the last emoji and Enter inserts it', (
    tester,
  ) async {
    final controller = await _showSuggestions(tester, ':s');
    final count = find.byType(ListTile).evaluate().length;
    expect(count, greaterThan(10));
    _checkHighlight(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    final emoji = _checkHighlight(tester, count - 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '$emoji ');
  });

  testWidgets('Enter replaces a capitalized emoji query', (tester) async {
    final controller = await _showSuggestions(tester, ':Smi');
    final emoji = _checkHighlight(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.text, '$emoji ');
  });
}
