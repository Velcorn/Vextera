import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/pages/chat/chat_app_bar_list_tile.dart';
import 'package:extera_next/pages/chat/pinned_events.dart';
import 'package:extera_next/pages/chat/pinned_events_notifier.dart';
import 'package:extera_next/generated/l10n/l10n.dart';

const _capture = bool.fromEnvironment('VEXTERA_CAPTURE_SCREENSHOTS');
const _screenshotKey = ValueKey('pins-screenshot');

Future<void> _loadScreenshotFonts() async {
  for (final (family, asset) in [
    ('Roboto', 'assets/font/RobotoVariable.ttf'),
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
      final output = File('.screens/pins_$name.png');
      await output.parent.create(recursive: true);
      await output.writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class _Event extends Fake implements Event {
  _Event(this.eventId, {this.redacted = false, this.type = EventTypes.Message});
  @override
  final String type;
  @override
  final EventId eventId;
  @override
  bool redacted;
  @override
  String calcLocalizedBody(
    MatrixLocalizations i18n, {
    bool withSenderNamePrefix = false,
    bool hideReply = false,
    bool hideEdit = false,
    bool plaintextBody = false,
    bool removeMarkdown = false,
  }) => 'Alex: $eventId';
}

Future<void> _pumpPins(
  WidgetTester tester,
  PinnedEventsNotifier pins,
  List<String> scrolls,
  List<String> unpins,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await pins.refresh();
  await tester.pumpWidget(
    RepaintBoundary(
      key: _screenshotKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: pins,
            builder: (_, _) => PinnedEvents(
              events: pins.events,
              onScroll: scrolls.add,
              onUnpin: unpins.add,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    if (_capture) await _loadScreenshotFonts();
  });

  test('shows pins when ids become available after room load', () async {
    final ids = <String>[];
    final pins = PinnedEventsNotifier(
      getIds: () => ids,
      loadEvent: (id) async => _Event(EventId(id)),
    );
    addTearDown(pins.dispose);
    await pins.refresh();
    expect(pins.events, isEmpty);
    ids.add('pin');
    await pins.refresh();
    expect(pins.events.single.eventId, 'pin');
  });

  test('notifies when the same pin decrypts on refresh', () async {
    var event = _Event(const EventId('pin'), type: EventTypes.Encrypted);
    final pins = PinnedEventsNotifier(
      getIds: () => ['pin'],
      loadEvent: (id) async => event,
    );
    addTearDown(pins.dispose);
    await pins.refresh();
    expect(pins.events.single.type, EventTypes.Encrypted);
    var changes = 0;
    pins.addListener(() => changes++);
    event = _Event(const EventId('pin'));
    await pins.refresh();
    expect(changes, 1);
    expect(pins.events.single, same(event));
  });

  test(
    'deduplicates in order, caches misses, retries errors and drops later redactions',
    () async {
      final first = _Event(const EventId('first'));
      final calls = <String>[];
      final pins = PinnedEventsNotifier(
        getIds: () => ['retry', 'missing', 'first', 'first', 'deleted'],
        loadEvent: (id) async {
          calls.add(id);
          if (id == 'retry' && calls.length == 1) throw StateError('offline');
          if (id == 'missing') return null;
          return id == 'first'
              ? first
              : _Event(EventId(id), redacted: id == 'deleted');
        },
      );
      addTearDown(pins.dispose);
      var changes = 0;
      pins.addListener(() => changes++);
      await pins.refresh();
      expect(pins.events, [first]);
      await pins.refresh();
      expect(pins.events.map((e) => e.eventId), ['retry', 'first']);
      await pins.refresh();
      expect(changes, 2);
      expect(calls, ['retry', 'missing', 'first', 'deleted', 'retry']);
      first.redacted = true;
      await pins.refresh();
      expect(pins.events.single.eventId, 'retry');
    },
  );

  test('ignores stale loads and cancels changes on dispose', () async {
    final changes = StreamController<void>();
    addTearDown(changes.close);
    final slow = Completer<Event?>();
    var id = 'old';
    final pins = PinnedEventsNotifier(
      getIds: () => [id],
      loadEvent: (id) async => id == 'old' ? slow.future : _Event(EventId(id)),
      changes: changes.stream,
    );
    final pending = pins.refresh();
    id = 'new';
    await pins.refresh();
    slow.complete(_Event(const EventId('old')));
    await pending;
    expect(pins.events.single.eventId, 'new');
    final changed = Completer<void>();
    pins.addListener(changed.complete);
    pins.markRedacted('new');
    changes.add(null);
    await changed.future;
    expect(pins.events, isEmpty);
    id = 'next';
    final last = pins.refresh();
    pins.dispose();
    await last;
    expect(changes.hasListener, isFalse);
    expect(pins.events, isEmpty);
  });

  testWidgets('last live pin handles scroll and unpin, all dead hides bar', (
    tester,
  ) async {
    final live = _Event(const EventId('Welcome'));
    final pins = PinnedEventsNotifier(
      getIds: () => ['Welcome', 'gone'],
      loadEvent: (id) async => id == 'gone' ? null : live,
    );
    addTearDown(pins.dispose);
    final scrolls = <String>[];
    final unpins = <String>[];
    await _pumpPins(tester, pins, scrolls, unpins);
    await tester.tap(find.byType(ChatAppBarListTile));
    await tester.tap(find.byIcon(Icons.push_pin));
    expect(scrolls, ['Welcome']);
    expect(unpins, ['Welcome']);
    live.redacted = true;
    await pins.refresh();
    await tester.pump();
    expect(find.byType(ChatAppBarListTile), findsNothing);
  });

  testWidgets('popup lists only live pins and scrolls to selection', (
    tester,
  ) async {
    final pins = PinnedEventsNotifier(
      getIds: () => ['Meeting at noon', 'deleted', 'Bring a notebook', 'gone'],
      loadEvent: (id) async =>
          id == 'gone' ? null : _Event(EventId(id), redacted: id == 'deleted'),
    );
    addTearDown(pins.dispose);
    final scrolls = <String>[];
    await _pumpPins(tester, pins, scrolls, []);
    expect(
      tester.widget<ChatAppBarListTile>(find.byType(ChatAppBarListTile)).title,
      'Alex: Bring a notebook',
    );
    if (_capture) await _saveScreenshot(tester, 'bar');
    await tester.tap(find.byType(ChatAppBarListTile));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.push_pin_outlined), findsNWidgets(2));
    expect(find.textContaining('deleted'), findsNothing);
    if (_capture) await _saveScreenshot(tester, 'popup');
    await tester.tap(find.text('Alex: Meeting at noon'));
    await tester.pumpAndSettle();
    expect(scrolls, ['Meeting at noon']);
  });
}
