import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_details/chat_admin_settings.dart';
import 'package:extera_next/pages/chat_details/chat_details.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_index.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_page.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_thumbnail.dart';
import 'package:extera_next/pages/image_viewer/image_viewer.dart';
import 'package:extera_next/pages/chat_list/chat_list_item.dart';
import 'package:extera_next/utils/chat_drafts.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/background_audio_player.dart';
import 'package:extera_next/widgets/matrix.dart';

const _scale = 2.5;
const _roomId = '!trail:example.org';
const _alex = '@alex:example.org';
const _jo = '@jo:example.org';

void main() {
  test(
    'restores the older cursor and persists redactions across opens',
    () async {
      final directory = await Directory.systemTemp.createTemp('shared_media');
      final path = '${directory.path}/index.sqlite';
      addTearDown(() => directory.delete(recursive: true));

      final factory = databaseFactoryFfiNoIsolate;
      var db = await factory.openDatabase(path);
      final firstRoom = _Room(
        _Client(MatrixSdkDatabase.buildWithoutOpen('index-test', database: db)),
      );
      final voice = _voice(firstRoom, 10, _alex, 23000);
      firstRoom.searchPages[null] = (
        events: [voice],
        nextBatch: 'older',
        searchedUntil: voice.originServerTs,
      );
      final first = SharedMediaIndex(firstRoom);
      await first.load();
      await first.catchUp();
      await db.close();

      db = await factory.openDatabase(path);
      addTearDown(db.close);
      final room = _Room(
        _Client(MatrixSdkDatabase.buildWithoutOpen('index-test', database: db)),
      );
      final redaction = Event(
        room: room,
        eventId: const EventId('redaction'),
        senderId: UserId(_alex),
        type: EventTypes.Redaction,
        originServerTs: voice.originServerTs.add(const Duration(days: 1)),
        content: {'redacts': voice.eventId},
      );
      final olderVoice = _voice(room, 20, _jo, 62000);
      room.searchPages.addAll({
        null: (
          events: [redaction],
          nextBatch: 'catch-up',
          searchedUntil: voice.originServerTs,
        ),
      });

      final restored = SharedMediaIndex(room);
      await restored.load();
      expect(restored.events.single.eventId, voice.eventId);
      expect(restored.events.single.room, same(room));
      await restored.catchUp();
      expect(restored.events, isEmpty);
      expect(room.searchBatches, [null]);

      final reopenedRoom = _Room(room.client);
      reopenedRoom.searchPages['older'] = (
        events: [voice, olderVoice],
        nextBatch: null,
        searchedUntil: olderVoice.originServerTs,
      );
      final reopened = SharedMediaIndex(reopenedRoom);
      await reopened.load();
      await reopened.loadOlder();
      await reopened.loadOlder();
      expect(reopenedRoom.searchBatches, ['older']);
      expect(reopened.events.single.eventId, olderVoice.eventId);
      expect(reopened.reachedStart, isTrue);

      await SharedMediaIndex.clearDatabase(db);
      final cleared = SharedMediaIndex(reopenedRoom);
      await cleared.load();
      expect(cleared.events, isEmpty);
      expect(cleared.reachedStart, isFalse);
    },
  );

  for (final scenario in _DetailsScenario.values) {
    testWidgets('captures full details for ${scenario.name}', (tester) async {
      final (_, _, _, capture) = await _pumpSharedMedia(
        tester,
        scenario: scenario,
      );
      final images = find.descendant(
        of: find.byType(SharedMediaThumbnail),
        matching: find.byType(Image),
      );
      expect(images, findsNWidgets(5));
      await tester.runAsync(() async {
        for (final image in tester.widgetList<Image>(images)) {
          await precacheImage(image.image, capture.currentContext!);
        }
      });
      await tester.pumpAndSettle();
      await _save(tester, capture, 'details_${scenario.name}');
      if (scenario == _DetailsScenario.dm) {
        await tester.tap(find.text('Local name'));
        await tester.pumpAndSettle();
        await _save(tester, capture, 'details_localname_dialog');
      }
    }, skip: !const bool.fromEnvironment('CAPTURE_CHAT_INFO'));
  }

  testWidgets('renders chat details and the shared-media overview', (
    tester,
  ) async {
    final (room, client, router, capture) = await _pumpSharedMedia(tester);
    expect(find.text('8 media · 1 file · 5 links'), findsNothing);
    expect(find.byType(SharedMediaThumbnail), findsNWidgets(5));
    expect(find.text('+3'), findsNothing);
    expect(find.text('Threads'), findsNothing);
    expect(find.text('Admin settings'), findsNothing);
    expect(find.text('Custom emojis and stickers'), findsNothing);
    expect(find.text('Widgets'), findsNothing);
    expect(find.text('Privacy settings'), findsOneWidget);
    expect(find.text('Alex Rivera'), findsOneWidget);
    await _save(tester, capture, 'details_bridged');

    room.bridged = false;
    client.onRoomState.add((
      roomId: room.id,
      state: room.getState(EventTypes.RoomName)!,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Threads'), findsOneWidget);
    await _save(tester, capture, 'details_matrix_admin');

    await tester.tap(find.text('Admin settings'));
    await tester.pumpAndSettle();
    expect(find.text('Access and visibility'), findsOneWidget);
    expect(find.text('Chat permissions'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Shared media'));
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    await _save(tester, capture, 'overview_media');

    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('Packing list.pdf'), findsOneWidget);
    expect(find.text('Voice note.ogg'), findsNothing);

    await tester.tap(find.text('Links'));
    await tester.pumpAndSettle();
    expect(find.text('openstreetmap.org'), findsOneWidget);
    expect(find.text('Weekend forecast'), findsOneWidget);
    await _save(tester, capture, 'overview_links');

    await tester.tap(find.text('Voice'));
    await tester.pumpAndSettle();
    expect(find.text('Alex Rivera'), findsOneWidget);
    expect(find.text('0:23'), findsOneWidget);
    await _save(tester, capture, 'overview_voice');

    expect(find.text('1:02'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Load more…'), findsNothing);
  });

  testWidgets('long press shows actions for each shared item type', (
    tester,
  ) async {
    final (_, _, router, capture) = await _pumpSharedMedia(
      tester,
      openMedia: true,
    );

    for (final (tab, target) in [
      ('Media', find.byType(SharedMediaThumbnail).first),
      ('Files', find.text('Packing list.pdf')),
      ('Links', find.text('openstreetmap.org')),
      ('Voice', find.text('Alex Rivera')),
    ]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await tester.longPress(target);
      await tester.pumpAndSettle();

      expect(find.text('Go to message'), findsOneWidget);
      if (tab == 'Links') {
        expect(find.text('Copy link'), findsOneWidget);
        expect(find.text('Open'), findsOneWidget);
      } else {
        expect(find.text('Save'), findsOneWidget);
        expect(find.text('Share'), findsOneWidget);
      }
      if (tab == 'Media') await _save(tester, capture, 'long_press_sheet');

      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Go to message'), findsNothing);
    }
  });

  testWidgets('tapping shared media opens a swipeable viewer', (tester) async {
    await _pumpSharedMedia(tester, openMedia: true);
    await tester.tap(
      find.descendant(
        of: find.byType(SharedMediaPage),
        matching: find.byKey(const ValueKey('media-4')),
      ),
    );
    await tester.pumpAndSettle();

    final viewer = find.byType(ImageViewer);
    final controller = tester.state<ImageViewerController>(viewer);
    expect(controller.currentEvent.eventId, 'media-4');
    expect(
      controller.allEvents.map((event) => event.eventId),
      contains('media-1'),
    );

    await tester.drag(
      find.descendant(of: viewer, matching: find.byType(PageView)),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    expect(controller.currentEvent.eventId, 'media-3');
  });

  for (final (label, sender, peer, read) in [
    ('peer', _jo, _jo, true),
    ('own', _alex, _jo, false),
    ('bridge bot', '@telegrambot:example.org', _jo, false),
    ('group', _jo, null, false),
  ]) {
    testWidgets('chat list handles $label reaction without receipts', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init();
      final drafts = ChatDrafts(await SharedPreferences.getInstance());
      final database = _Database();
      final client = _Client(database)..homeserver = Uri.https('example.org');
      final room = _DirectRoom(client, peer: peer);
      room.lastEvent = Event(
        room: room,
        eventId: const EventId('preview'),
        senderId: UserId(_alex),
        originServerTs: DateTime.utc(2026),
        type: EventTypes.Message,
        content: {'msgtype': MessageTypes.Text, 'body': 'Hello'},
      );
      database.events = [
        Event(
          room: room,
          eventId: const EventId('reaction'),
          senderId: UserId(sender),
          originServerTs: DateTime.utc(2026, 2),
          type: EventTypes.Reaction,
          content: {},
        ),
        room.lastEvent!,
      ];
      addTearDown(drafts.dispose);
      addTearDown(client.onRoomState.close);
      addTearDown(client.onSync.close);
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: _Matrix(client, drafts),
          child: MaterialApp(
            localizationsDelegates: L10n.localizationsDelegates,
            home: Scaffold(body: ChatListItem(room, onTap: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(read ? Icons.done_all : Icons.done), findsOneWidget);
      if (!read) return;
      database.events.removeAt(0);
      client.onSync.add(
        SyncUpdate.fromJson({
          'rooms': {
            'join': {
              room.id: {
                'timeline': {
                  'events': [
                    {
                      'type': EventTypes.Redaction,
                      'content': <String, Object?>{},
                      'event_id': 'redaction',
                      'sender': _jo,
                      'origin_server_ts': 123,
                    },
                  ],
                },
              },
            },
          },
        }),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.done), findsOneWidget);
    });
  }

  testWidgets('chat list orders receipts around the preview', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init();
    final drafts = ChatDrafts(await SharedPreferences.getInstance());
    final database = _Database();
    final client = _Client(database)..homeserver = Uri.https('example.org');
    final room = _DirectRoom(client);
    room.lastEvent = Event(
      room: room,
      eventId: const EventId('preview'),
      senderId: UserId(_alex),
      originServerTs: DateTime.utc(2026),
      type: EventTypes.Message,
      content: {'msgtype': MessageTypes.Text, 'body': 'Hello'},
    );
    room.receiptState.global.otherUsers[_jo] = LatestReceiptStateData(
      const EventId('older'),
      9999999999999,
    );
    addTearDown(drafts.dispose);
    addTearDown(client.onRoomState.close);
    addTearDown(client.onSync.close);
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client, drafts),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          home: Scaffold(body: ChatListItem(room, onTap: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.done), findsOneWidget);
    room.receiptState.global.otherUsers[_jo] = LatestReceiptStateData(
      const EventId('reaction'),
      1,
    );
    client.onSync.add(
      SyncUpdate.fromJson({
        'rooms': {
          'join': {
            room.id: {
              'ephemeral': {
                'events': [
                  {
                    'type': 'm.receipt',
                    'content': {
                      'reaction': {
                        'm.read': {
                          _jo: {'ts': 1},
                        },
                      },
                    },
                  },
                ],
              },
            },
          },
        },
      }),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.done_all), findsOneWidget);
  });

  testWidgets('refreshes a DM avatar when partner state arrives outside sync', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init();
    final drafts = ChatDrafts(await SharedPreferences.getInstance());
    final thumbnails = (await tester.runAsync(_loadFixtures))!;
    final database = _Database()..avatar = thumbnails.first;
    final client = _Client(database)..homeserver = Uri.https('example.org');
    final room = _DirectRoom(client);
    addTearDown(drafts.dispose);
    addTearDown(client.onRoomState.close);
    addTearDown(client.onSync.close);
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: _Matrix(client, drafts),
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          home: Scaffold(body: ChatListItem(room, onTap: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Avatar>(find.byType(Avatar)).mxContent, isNull);

    const url = 'mxc://example.org/jo-avatar';
    room.setState(
      User(UserId(_jo), room: room, membership: 'join', avatarUrl: url),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Avatar>(find.byType(Avatar)).mxContent,
      Uri.parse(url),
    );
  });
}

Future<(_Room, _Client, GoRouter, GlobalKey)> _pumpSharedMedia(
  WidgetTester tester, {
  bool openMedia = false,
  _DetailsScenario? scenario,
}) async {
  tester.view.devicePixelRatio = _scale;
  tester.view.physicalSize = Size(1030, scenario == null ? 2290 : 4000);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  SharedPreferences.setMockInitialValues({});
  await AppSettings.init();
  final thumbnails = (await tester.runAsync(_loadFixtures))!;
  final database = _Database();
  final client = _Client(database);
  final room = scenario == null
      ? _Room(client)
      : _DetailsRoom(client, scenario);
  client.rooms.add(room);
  database.events = _events(room, thumbnails);
  addTearDown(client.onRoomState.close);
  addTearDown(client.onSync.close);

  final capture = GlobalKey();
  final router = GoRouter(
    initialLocation: '/rooms/$_roomId/details${openMedia ? '/media' : ''}',
    routes: [
      GoRoute(
        path: '/rooms/:roomId/details',
        builder: (_, state) =>
            ChatDetails(roomId: state.pathParameters['roomId']!),
        routes: [
          GoRoute(
            path: 'media',
            builder: (_, state) =>
                SharedMediaPage(roomId: state.pathParameters['roomId']!),
          ),
          GoRoute(
            path: 'admin',
            builder: (_, state) =>
                ChatAdminSettings(roomId: state.pathParameters['roomId']!),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  final audio = BackgroundAudioPlayerState();
  addTearDown(audio.statusNotifier.dispose);
  addTearDown(audio.trackNotifier.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<MatrixState>.value(value: _Matrix(client)),
        Provider<BackgroundAudioPlayerState>.value(value: audio),
      ],
      child: RepaintBoundary(
        key: capture,
        child: Builder(
          builder: (context) => MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: FluffyThemes.buildTheme(context, Brightness.dark),
            localizationsDelegates: L10n.localizationsDelegates,
            routerConfig: router,
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(() async {
    await Future.wait([
      for (final bytes in thumbnails)
        precacheImage(MemoryImage(bytes), capture.currentContext!),
    ]);
  });
  await tester.pumpAndSettle();
  return (room, client, router, capture);
}

class _Database extends Fake implements DatabaseApi {
  List<Event> events = [];
  Uint8List? avatar;

  @override
  Future<List<EventId>> getEventIdList(
    Room room, {
    int start = 0,
    bool includeSending = false,
    int? limit,
  }) async => const [EventId('reaction'), EventId('preview'), EventId('older')];

  @override
  Future<Uint8List?> getFile(Uri mxcUri) async => avatar;

  @override
  Future<Event?> getEventById(String eventId, Room room) async =>
      events.where((event) => event.eventId == eventId).firstOrNull;

  @override
  Future<List<Event>> getEventList(
    Room room, {
    int start = 0,
    bool onlySending = false,
    int? limit,
  }) async => events.skip(start).take(limit ?? events.length).toList();
}

class _Client extends Client {
  _Client(DatabaseApi database)
    : super('shared-media-fixture', database: database);

  @override
  UserId get userID => UserId(_alex);

  @override
  Future<CachedPresence> fetchCurrentPresence(
    String userId, {
    bool fetchOnlyFromCached = false,
  }) async =>
      CachedPresence(PresenceType.offline, null, null, false, UserId(userId));
}

class _Matrix extends Fake implements MatrixState {
  @override
  final Client client;

  final ChatDrafts? _drafts;

  _Matrix(this.client, [this._drafts]);

  @override
  ChatDrafts get chatDrafts => _drafts!;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_Matrix';
}

class _DirectRoom extends Room {
  final String? peer;
  _DirectRoom(Client client, {this.peer = _jo})
    : super(id: RoomId(_roomId), client: client) {
    setState(_state(EventTypes.RoomName, {'name': 'Jo'}));
  }

  @override
  UserId? get directChatMatrixID => peer == null ? null : UserId(peer!);

  @override
  Future<User?> requestUser(
    String mxID, {
    bool ignoreErrors = false,
    bool requestState = true,
    bool? requestProfile,
  }) async => null;
}

enum _DetailsScenario { dm, group }

class _DetailsRoom extends _Room {
  final _DetailsScenario scenario;

  _DetailsRoom(super.client, this.scenario)
    : super(dm: scenario == _DetailsScenario.dm) {
    bridged = false;
    if (scenario == _DetailsScenario.dm) {
      setState(_state(EventTypes.RoomName, {'name': 'Jo Park'}));
      setState(_state(EventTypes.RoomPowerLevels, {'state_default': 50}));
      const key = 'im.vextera.local_room_name';
      roomAccountData[key] = BasicEvent(
        type: key,
        content: {'name': 'Jo • Hiking buddy'},
      );
      return;
    }
    summary = RoomSummary.fromJson({'m.joined_member_count': 5});
    for (final name in ['Maya Chen', 'Sam Patel', 'Nora Lee']) {
      final id = '@${name.split(' ').first.toLowerCase()}:example.org';
      setState(
        User(UserId(id), room: this, displayName: name, membership: 'join'),
      );
    }
  }

  @override
  UserId? get directChatMatrixID =>
      scenario == _DetailsScenario.dm ? const UserId(_jo) : null;
}

class _Room extends Room {
  final searchPages = <String?, _SearchPage>{};
  final searchBatches = <String?>[];

  bool bridged = true;

  @override
  Map<String, Map<String, StrippedStateEvent>> get states =>
      bridged ? super.states : (Map.of(super.states)..remove('m.bridge'));

  _Room(Client client, {bool dm = false})
    : super(
        id: RoomId(_roomId),
        client: client,
        summary: RoomSummary.fromJson({'m.joined_member_count': 2}),
      ) {
    setState(_state(EventTypes.RoomName, {'name': 'Winter Trails'}));
    if (!dm) {
      setState(
        _state(EventTypes.RoomTopic, {
          'topic': 'Routes, cabin plans, and weekend trail photos.',
        }),
      );
      setState(
        _state(EventTypes.RoomCanonicalAlias, {
          'alias': '#winter-trails:example.org',
        }),
      );
    }
    setState(
      _state(EventTypes.RoomPowerLevels, {
        'users': {_alex: 100},
        'state_default': 50,
      }),
    );
    setState(
      _state('m.bridge', {
        'protocol': {'id': 'telegram'},
      }, key: 'trail'),
    );
    setState(
      User(
        UserId(_alex),
        room: this,
        displayName: 'Alex Rivera',
        membership: 'join',
      ),
    );
    setState(
      User(UserId(_jo), room: this, displayName: 'Jo Park', membership: 'join'),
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
    final mockPage = searchPages[nextBatch];
    final events =
        mockPage?.events ??
        (nextBatch == null
            ? await client.database.getEventList(this, limit: limit)
            : [_voice(this, 20, _jo, 62000)]);
    return (
      events: events
          .where((event) => includeEventTypes.contains(event.type))
          .where(searchFunc!)
          .toList(),
      nextBatch: mockPage == null
          ? (nextBatch == null ? 'older' : null)
          : mockPage.nextBatch,
      searchedUntil:
          mockPage?.searchedUntil ?? events.lastOrNull?.originServerTs,
    );
  }
}

typedef _SearchPage = ({
  List<Event> events,
  String? nextBatch,
  DateTime? searchedUntil,
});

StrippedStateEvent _state(
  String type,
  Map<String, Object?> content, {
  String key = '',
}) => StrippedStateEvent(
  type: type,
  content: content,
  stateKey: key,
  senderId: UserId(_alex),
);

class _MediaEvent extends Event {
  final Uint8List thumbnail;

  _MediaEvent(Room room, int index, this.thumbnail)
    : super(
        room: room,
        eventId: EventId('media-$index'),
        senderId: UserId(_alex),
        type: EventTypes.Message,
        originServerTs: DateTime(2026, index < 6 ? 12 : 11, 12 - index),
        content: {
          'msgtype': index == 1 ? MessageTypes.Video : MessageTypes.Image,
          'body': 'Trail photo',
          'url': 'mxc://example.org/media-$index',
          'info': {
            'thumbnail_url': 'mxc://example.org/thumb-$index',
            if (index == 1) 'duration': 42000,
          },
        },
      );

  @override
  Future<MatrixFile> downloadAndDecryptAttachment({
    bool getThumbnail = false,
    Future<Uint8List> Function(Uri)? downloadCallback,
    bool fromLocalStoreOnly = false,
    bool skipScanner = false,
    void Function(int)? onDownloadProgress,
  }) async => MatrixImageFile(
    bytes: thumbnail,
    name: 'trail.png',
    mimeType: 'image/png',
  );
}

Event _voice(Room room, int index, String sender, int duration) => Event(
  room: room,
  eventId: EventId('voice-$index'),
  senderId: UserId(sender),
  type: EventTypes.Message,
  originServerTs: DateTime(2026, 12, 12 - index),
  content: {
    'msgtype': MessageTypes.Audio,
    'body': 'Voice note.ogg',
    'org.matrix.msc3245.voice': {},
    'info': {'duration': duration},
  },
);

List<Event> _events(Room room, List<Uint8List> thumbnails) => [
  for (var index = 0; index < thumbnails.length; index++)
    _MediaEvent(room, index, thumbnails[index]),
  _voice(room, 1, _alex, 23000),
  _voice(room, 4, _jo, 18000),
  Event(
    room: room,
    eventId: const EventId('file'),
    senderId: UserId(_alex),
    type: EventTypes.Message,
    originServerTs: DateTime(2026, 12, 12),
    content: {'msgtype': MessageTypes.File, 'body': 'Packing list.pdf'},
  ),
  for (final (index, body) in [
    'https://openstreetmap.org/trails/Winter%20trail%20map',
    'https://weather.example/Weekend%20forecast https://photos.example/Route%20photos',
    'https://trails.example/Cabin%20booking',
    'https://notes.example/Gear%20checklist',
  ].indexed)
    Event(
      room: room,
      eventId: EventId('link-$index'),
      senderId: UserId(_jo),
      type: EventTypes.Message,
      originServerTs: DateTime(2026, 12, 12 - index * 2),
      content: {'msgtype': MessageTypes.Text, 'body': body},
    ),
];

Future<List<Uint8List>> _loadFixtures() async {
  await (FontLoader(
    'Roboto',
  )..addFont(rootBundle.load('assets/font/RobotoVariable.ttf'))).load();
  await (FontLoader(
    'Roboto Mono',
  )..addFont(rootBundle.load('assets/font/RobotoMonoVariable.ttf'))).load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();

  const colors = [
    Color(0xFF597D85),
    Color(0xFFB08469),
    Color(0xFF83977C),
    Color(0xFF8A81AF),
    Color(0xFFAE9875),
    Color(0xFF6D88AB),
    Color(0xFF85A6A7),
    Color(0xFFC39179),
  ];
  final thumbnails = <Uint8List>[];
  for (final color in colors) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const rect = Rect.fromLTWH(0, 0, 128, 128);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, .65)!],
        ).createShader(rect),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(128, 128);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    thumbnails.add(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
    );
    image.dispose();
    picture.dispose();
  }
  return thumbnails;
}

Future<void> _save(WidgetTester tester, GlobalKey capture, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_CHAT_INFO')) return;
  await tester.runAsync(() async {
    final boundary =
        capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _scale);
    try {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final output = await Directory('.plans/screens').create(recursive: true);
      await File('${output.path}/$name.png').writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}
