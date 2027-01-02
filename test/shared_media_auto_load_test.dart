import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_page.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_thumbnail.dart';
import 'package:extera_next/widgets/background_audio_player.dart';
import 'package:extera_next/widgets/matrix.dart';

const _roomId = '!media:example.org';
const _alex = '@alex:example.org';

typedef _SearchPage = ({
  List<Event> events,
  String? nextBatch,
  DateTime? searchedUntil,
});

class _Database extends Fake implements DatabaseApi {}

class _Client extends Client {
  _Client(DatabaseApi database)
    : super('auto-load-fixture', database: database);

  @override
  UserId get userID => UserId(_alex);
}

class _Room extends Room {
  final searchPages = <String?, _SearchPage>{};
  final searchBatches = <String?>[];
  var fail = false;

  _Room(Client client)
    : super(
        id: RoomId(_roomId),
        client: client,
        summary: RoomSummary.fromJson({'m.joined_member_count': 2}),
      ) {
    setState(
      User(
        UserId(_alex),
        room: this,
        displayName: 'Alex Rivera',
        membership: 'join',
      ),
    );
  }

  @override
  Future<_SearchPage> searchEvents({
    String? searchTerm,
    bool Function(Event)? searchFunc,
    String? nextBatch,
    int limit = 1000,
    Set<String> includeEventTypes = const {
      EventTypes.Message,
      EventTypes.Encrypted,
    },
  }) async {
    searchBatches.add(nextBatch);
    if (fail && nextBatch == null) throw StateError('offline');
    final page = searchPages[nextBatch];
    if (page == null) throw StateError('unexpected batch $nextBatch');
    return (
      events: page.events
          .where((event) => includeEventTypes.contains(event.type))
          .where(searchFunc!)
          .toList(),
      nextBatch: page.nextBatch,
      searchedUntil: page.searchedUntil,
    );
  }
}

class _Matrix extends Fake implements MatrixState {
  _Matrix(this.client);

  @override
  final Client client;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_Matrix';
}

/// Images without an mxc url render the placeholder, so no attachment
/// download is involved and the test stays synchronous.
List<Event> _images(_Room room, int start, int count) => [
  for (var i = start; i < start + count; i++)
    Event(
      room: room,
      eventId: EventId('image-$i'),
      senderId: UserId(_alex),
      type: EventTypes.Message,
      originServerTs: DateTime.utc(2026, 12, 12, i ~/ 60, i % 60),
      content: {'msgtype': MessageTypes.Image, 'body': 'Photo $i'},
    ),
];

Event _voice(_Room room) => Event(
  room: room,
  eventId: const EventId('voice'),
  senderId: UserId(_alex),
  type: EventTypes.Message,
  originServerTs: DateTime.utc(2026, 12, 12, 3),
  content: {
    'msgtype': MessageTypes.Audio,
    'body': 'Voice note.ogg',
    'org.matrix.msc3245.voice': {},
    'info': {'duration': 23000},
  },
);

Future<void> _pump(WidgetTester tester, _Room room) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.reset);
  final client = room.client as _Client;
  client.rooms.add(room);
  addTearDown(client.onRoomState.close);
  addTearDown(client.onSync.close);
  final audio = BackgroundAudioPlayerState();
  addTearDown(audio.statusNotifier.dispose);
  addTearDown(audio.trackNotifier.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<MatrixState>.value(value: _Matrix(client)),
        Provider<BackgroundAudioPlayerState>.value(value: audio),
      ],
      child: MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: SharedMediaPage(roomId: _roomId),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  testWidgets('fills the viewport with one older page and stops', (
    tester,
  ) async {
    final room = _Room(_Client(_Database()));
    room.searchPages[null] = (
      events: _images(room, 0, 3),
      nextBatch: 'b1',
      searchedUntil: DateTime.utc(2026, 12, 12),
    );
    room.searchPages['b1'] = (
      events: _images(room, 3, 60),
      nextBatch: null,
      searchedUntil: DateTime.utc(2026, 11, 30),
    );
    await _pump(tester, room);

    // The grid builds lazily, so only the newest items are materialized.
    expect(find.byKey(const ValueKey('image-62')), findsOneWidget);
    expect(find.byKey(const ValueKey('image-54')), findsOneWidget);
    expect(find.byKey(const ValueKey('image-53')), findsNothing);
    expect(room.searchBatches, [null, 'b1']);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Nothing found...'), findsNothing);

    // The whole history is reachable and scrolling does not resume loading.
    final grid = find.byType(CustomScrollView);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('image-0')),
      grid,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(room.searchBatches, [null, 'b1']);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('stops auto-loading a tab that gains nothing after five pages', (
    tester,
  ) async {
    final room = _Room(_Client(_Database()));
    room.searchPages[null] = (
      events: [..._images(room, 0, 30), _voice(room)],
      nextBatch: 'b1',
      searchedUntil: DateTime.utc(2026, 12, 12),
    );
    for (var i = 1; i <= 5; i++) {
      room.searchPages['b$i'] = (
        events: _images(room, 24 + i * 6, 6),
        nextBatch: 'b${i + 1}',
        searchedUntil: DateTime.utc(2026, 11, 30),
      );
    }
    // b6 is deliberately missing: fetching it must fail the test.
    await _pump(tester, room);
    expect(find.byKey(const ValueKey('image-29')), findsOneWidget);
    expect(room.searchBatches, [null]);

    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
    expect(find.text('0:23'), findsOneWidget);
    expect(find.text('Alex Rivera'), findsOneWidget);
    expect(room.searchBatches, [null, 'b1', 'b2', 'b3', 'b4', 'b5']);

    await tester.tap(find.text('Media'));
    await tester.pumpAndSettle();
    // The pages loaded for the voice budget are in the media grid, yet the
    // refilled viewport does not resume paging.
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('image-30')),
      find.byType(CustomScrollView),
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    expect(room.searchBatches, [null, 'b1', 'b2', 'b3', 'b4', 'b5']);
  });

  testWidgets('shows the placeholder with retry after a failed load', (
    tester,
  ) async {
    final room = _Room(_Client(_Database()));
    room.fail = true;
    room.searchPages[null] = (
      events: _images(room, 0, 3),
      nextBatch: null,
      searchedUntil: DateTime.utc(2026, 12, 12),
    );
    await _pump(tester, room);

    expect(find.byType(SharedMediaThumbnail), findsNothing);
    expect(find.text('Nothing found...'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
    expect(room.searchBatches, [null]);

    room.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(SharedMediaThumbnail), findsNWidgets(3));
    expect(find.text('Nothing found...'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(room.searchBatches, [null, null]);
  });
}
