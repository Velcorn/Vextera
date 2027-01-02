import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/pages/chat_search/chat_search_page.dart';
import 'package:extera_next/pages/chat_search/chat_search_engine.dart';
import 'package:extera_next/generated/l10n/l10n.dart';

class _Database extends Fake implements DatabaseApi {
  @override
  Future<List<Event>> getEventList(
    Room room, {
    int start = 0,
    bool onlySending = false,
    int? limit,
  }) async => [];
}

const _capture = bool.fromEnvironment('VEXTERA_CAPTURE_SCREENSHOTS');
const _screenshotKey = ValueKey('search-screenshot');

Future<void> _loadScreenshotFonts() async {
  for (final (family, asset) in [
    ('Roboto', 'assets/font/RobotoVariable.ttf'),
    ('Roboto Mono', 'assets/font/RobotoMonoVariable.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
  }
}

Future<void> _saveScreenshot(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_screenshotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final output = File('.screens/search_$name.png');
      await output.parent.create(recursive: true);
      await output.writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class _Client extends Fake implements Client {
  @override
  final _Database database = _Database();
  @override
  bool get formatLocalpart => false;
  @override
  bool get mxidLocalPartFallback => true;
}

class _Room extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  // ignore: non_constant_identifier_names
  String? prev_batch = 'server';
  @override
  RoomId get id => RoomId('!weekend:example.org');
  @override
  final Map<String, BasicEvent> roomAccountData = {};
  @override
  String getLocalizedDisplayname([MatrixLocalizations? i18n]) => 'Weekend crew';
  late final people = [
    for (final name in ['Anna', 'Andre', 'Hannah'])
      User(
        UserId('@${name.toLowerCase()}:example.org'),
        displayName: name,
        membership: name == 'Hannah' ? 'leave' : 'join',
        room: this,
      ),
  ];
  @override
  User unsafeGetUserFromMemoryOrFallback(String mxID) =>
      people.firstWhere((user) => user.id == mxID);
  @override
  List<User> getParticipants([List<Membership> filter = const []]) =>
      people.take(2).toList();
  @override
  Future<List<User>> requestParticipants([
    List<Membership> filter = const [],
    bool suppressWarning = false,
    bool? cache,
    bool enforceFetchFromServer = false,
  ]) async => filter.contains(Membership.leave) ? people : getParticipants();
  int calls = 0;
  bool fail = false;
  @override
  Future<SearchPage> searchEvents({
    String? searchTerm,
    bool Function(Event)? searchFunc,
    String? nextBatch,
    int limit = 1000,
    Set<String> includeEventTypes = const {},
  }) async {
    calls++;
    if (fail) throw StateError('offline');
    final events = <Event>[
      for (final (i, body) in [
        'This pizza place looks great https://example.org/menu',
        'Dough recipe for pizza night: https://example.org/dough',
        'Pizza or ramen on Friday? https://example.org/poll',
      ].indexed)
        Event(
          content: {'body': body, 'msgtype': MessageTypes.Text},
          type: EventTypes.Message,
          eventId: EventId('e$i'),
          senderId: people.first.id,
          originServerTs: DateTime.now().subtract(Duration(days: 4 + i * 31)),
          room: this,
        ),
    ];
    return (
      events: events.where(searchFunc!).toList(),
      nextBatch: 'older$calls',
      searchedUntil: null,
    );
  }
}

class _Page extends ChatSearchPage {
  const _Page() : super(roomId: 'weekend');
  @override
  ChatSearchController createState() => _Controller();
}

class _Controller extends ChatSearchController {
  @override
  final _Room room = _Room();
}

Future<_Room> _pump(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _screenshotKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: const _Page(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester.state<_Controller>(find.byType(_Page)).room;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await _loadScreenshotFonts();
  });
  testWidgets('suggestions, chips and date sheet', (tester) async {
    final room = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'from:an');
    await tester.pumpAndSettle();
    expect(room.calls, 0);
    if (_capture) await _saveScreenshot(tester, 'suggest');
    await tester.tap(find.text('Anna'));
    await tester.pumpAndSettle();
    expect(find.text('from: Anna'), findsOneWidget);
    expect(room.calls, 10);
    await tester.tap(find.widgetWithText(ActionChip, 'Date'));
    await tester.pumpAndSettle();
    expect(find.text('Before a day'), findsOneWidget);
    if (_capture) await _saveScreenshot(tester, 'date');
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'pizza has:li');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    expect(room.calls, 20);
    expect(find.text('has: link'), findsOneWidget);
    if (_capture) await _saveScreenshot(tester, 'results');
    await tester.tap(find.byTooltip('Remove has: link'));
    await tester.pumpAndSettle();
    expect(room.calls, 30);
  });
  testWidgets('left member and gallery filters', (tester) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(ActionChip, 'From'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hannah'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(find.text('from: Hannah'), findsOneWidget);
    await tester.tap(find.text('Gallery'));
    await tester.pumpAndSettle();
    expect(find.text('Has'), findsNothing);
    expect(find.text('from: Hannah'), findsOneWidget);
  });
  testWidgets('submit only match, continue, and keep ambiguous token as text', (
    tester,
  ) async {
    final room = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'has:lin');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('has: link'), findsOneWidget);
    await tester.tap(find.textContaining('Search more'));
    await tester.pumpAndSettle();
    expect(room.calls, 20);
    await tester.enterText(find.byType(TextField), 'from:an');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('from:an'), findsOneWidget);
    expect(find.text('Anna'), findsNothing);
    expect(room.calls, 30);
  });
  testWidgets('date token works in Files and ignores free text', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'pizza before:2026-03-29');
    await tester.pumpAndSettle();
    await tester.tap(find.text('2026-03-29'));
    await tester.pumpAndSettle();
    expect(find.text('before: 2026-03-29'), findsOneWidget);
    expect(find.text('Has'), findsNothing);
    expect(find.textContaining('Search more'), findsOneWidget);
  });
  testWidgets('retry failed search', (tester) async {
    final room = await _pump(tester);
    room.fail = true;
    await tester.enterText(find.byType(TextField), 'pizza');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    room.fail = false;
    await tester.tap(find.textContaining('Retry'));
    await tester.pumpAndSettle();
    expect(room.calls, 11);
  });
  testWidgets('submitting an exact member applies the from filter', (
    tester,
  ) async {
    final room = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'from:anna');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('from: Anna'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(room.calls, 10);
  });
  testWidgets('submitting a date token applies the on filter', (tester) async {
    final room = await _pump(tester);
    await tester.enterText(find.byType(TextField), 'on:2026-05-01');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('on: 2026-05-01'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(room.calls, 10);
  });
  testWidgets('from sheet checkboxes toggle the sender chip', (tester) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(ActionChip, 'From'));
    await tester.pumpAndSettle();
    // Result tiles behind the sheet also show the member name.
    final checkbox = find
        .descendant(
          of: find.byType(CheckboxListTile),
          matching: find.text('Anna'),
        )
        .first;
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(find.text('from: Anna'), findsOneWidget);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(find.text('from: Anna'), findsNothing);
    await tester.tapAt(const Offset(10, 100));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
  });
}
