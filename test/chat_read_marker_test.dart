import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/utils/room_status_extension.dart';
import 'package:extera_next/widgets/background_audio_player.dart';
import 'package:extera_next/widgets/matrix.dart';

class _Database extends Fake implements DatabaseApi {}

class _Client extends Client {
  _Client() : super('read-marker', database: _Database());

  @override
  String get userID => '@me:example.org';

  @override
  Future<CachedPresence> fetchCurrentPresence(
    String userId, {
    bool fetchOnlyFromCached = false,
  }) async => CachedPresence(PresenceType.offline, null, null, false, userId);
}

class _Matrix extends MatrixState {
  @override
  final Client client;
  @override
  final SharedPreferences store;

  _Matrix(this.client, this.store);

  @override
  bool get isMultiAccount => false;
}

class _Timeline extends RoomTimeline {
  _Timeline(Room room, List<Event> events)
    : super(
        room: room,
        chunk: TimelineChunk(events: events),
      );

  @override
  bool get canRequestHistory => false;

  final markers = <String?>[];

  @override
  Future<void> setReadMarker({String? eventId, bool? public}) async {
    markers.add(eventId);
  }
}

class _Room extends Room {
  @override
  String? directChatMatrixID;

  late final List<Event> events;
  late final timeline = _Timeline(this, events);

  _Room(Client client, int unread, {bool own = false})
    : super(id: '!chat:example.org', client: client) {
    const sender = '@bob:example.org';
    for (final id in [client.userID!, sender]) {
      setState(User(id, room: this, displayName: id, membership: 'join'));
    }
    events = List.generate(
      unread + 1,
      (index) => Event(
        room: this,
        eventId: '\$${unread - index}:example.org',
        senderId: own ? client.userID! : sender,
        type: EventTypes.Message,
        originServerTs: DateTime(2026, 1, 1, 12, 0, unread - index),
        content: {'msgtype': MessageTypes.Text, 'body': 'Hello'},
      ),
    );
    lastEvent = events.first;
  }

  @override
  String get fullyRead => r'$0:example.org';

  @override
  bool get hasNewMessages => lastEvent?.eventId != fullyRead;

  @override
  Future<Map<String, Thread>> getThreads() async => {};

  @override
  Future<RoomTimeline> getTimeline({
    void Function(int)? onChange,
    void Function(int)? onRemove,
    void Function(int)? onInsert,
    void Function()? onNewEvent,
    void Function()? onUpdate,
    String? eventContextId,
    int? limit,
  }) async => timeline;
}

Future<_Room> _open(
  WidgetTester tester,
  int unread, {
  bool own = false,
  String? reactionSender,
  int reactionSecond = 2,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  final client = _Client();
  final room = _Room(client, unread, own: own);
  if (reactionSender != null) {
    room.receiptState.global.latestOwnReceipt = LatestReceiptStateData(
      room.fullyRead,
      DateTime(2026, 1, 1, 12, 0, 1).millisecondsSinceEpoch,
    );
    room.events.insert(
      0,
      Event(
        room: room,
        eventId: r'$reaction:example.org',
        senderId: reactionSender,
        type: EventTypes.Reaction,
        originServerTs: DateTime(2026, 1, 1, 12, 0, reactionSecond),
        content: {
          'm.relates_to': {
            'rel_type': 'm.annotation',
            'event_id': room.fullyRead,
            'key': '👍',
          },
        },
      ),
    );
  }
  client.rooms.add(room);
  final matrix = _Matrix(client, await SharedPreferences.getInstance());
  addTearDown(matrix.chatDrafts.dispose);
  final audio = BackgroundAudioPlayerState();
  addTearDown(audio.statusNotifier.dispose);
  addTearDown(audio.trackNotifier.dispose);
  final key = GlobalKey<ChatController>();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<MatrixState>.value(value: matrix),
        Provider<BackgroundAudioPlayerState>.value(value: audio),
      ],
      child: MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        locale: const Locale('en'),
        home: ChatPageWithRoom(key: key, room: room),
      ),
    ),
  );
  for (var i = 0; i < 100 && key.currentState?.initialScrollDone != true; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump();
  expect(key.currentState?.initialScrollDone, isTrue);
  return room;
}

void main() {
  test('a bridge bot DM supplies neither activity nor receipts', () {
    const bot = '@telegrambot:example.org';
    final room = _Room(_Client(), 0, own: true)..directChatMatrixID = bot;
    room.events.insert(
      0,
      Event(
        room: room,
        senderId: bot,
        eventId: 'bot',
        type: EventTypes.Message,
        originServerTs: DateTime.utc(2026),
        content: {},
      ),
    );
    room.receiptState.global.otherUsers[bot] = LatestReceiptStateData('bot', 1);
    expect(room.readMessages(room.timeline), isEmpty);
  });

  testWidgets('receipt-only sync redraws the own message', (tester) async {
    final room = await _open(tester, 0, own: true);
    expect(find.byIcon(Icons.check), findsWidgets);
    expect(find.byIcon(Icons.done_all), findsNothing);
    const peer = '@bob:example.org';
    final id = room.events.first.eventId;
    room.receiptState.global.otherUsers[peer] = LatestReceiptStateData(id, 1);
    room.client.onSync.add(
      SyncUpdate.fromJson({
        'rooms': {
          'join': {
            room.id: {
              'ephemeral': {
                'events': [
                  {
                    'type': 'm.receipt',
                    'content': {
                      id: {
                        'm.read': {
                          peer: {'ts': 1},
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
    await tester.pump();
    expect(find.byIcon(Icons.done_all), findsWidgets);
    expect(room.timeline.markers, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('limited sync shrinks the SDK list while chat stays frozen', (
    tester,
  ) async {
    final room = await _open(tester, 3);
    final controller = tester.state<ChatController>(
      find.byType(ChatPageWithRoom),
    );
    room.timeline.isRequestingHistory = true;
    await controller.updateView();
    room.client.onSync.add(
      SyncUpdate.fromJson({
        'rooms': {
          'join': {
            room.id: {
              'timeline': {'limited': true, 'events': <Object>[]},
            },
          },
        },
      }),
    );
    await tester.pump();
    expect(room.timeline.events, isEmpty);
    await controller.updateView();
    expect(controller.filteredEvents, hasLength(4));
    room.timeline.isRequestingHistory = false;
    await tester.pump(const Duration(seconds: 1));
    expect(controller.filteredEvents, isEmpty);
  });

  testWidgets('opening a chat marks visible unread messages read', (
    tester,
  ) async {
    final room = await _open(tester, 3);
    final controller = tester.state<ChatController>(
      find.byType(ChatPageWithRoom),
    );
    expect(controller.scrollController.position.maxScrollExtent, 0);
    expect(room.timeline.markers, [room.lastEvent!.eventId]);
  });

  testWidgets('opening a chat scrolled up leaves messages unread', (
    tester,
  ) async {
    final room = await _open(tester, 40);
    final controller = tester.state<ChatController>(
      find.byType(ChatPageWithRoom),
    );
    expect(controller.scrollController.offset, greaterThan(0));
    expect(room.timeline.markers, isEmpty);
  });

  testWidgets('a new reaction advances the read marker', (tester) async {
    final room = await _open(tester, 0, reactionSender: '@bob:example.org');
    expect(room.timeline.markers, [r'$reaction:example.org']);
  });

  testWidgets('own reactions leave the read marker unchanged', (tester) async {
    final room = await _open(tester, 0, reactionSender: '@me:example.org');
    expect(room.timeline.markers, isEmpty);
  });

  testWidgets('already read reactions leave the marker unchanged', (
    tester,
  ) async {
    final room = await _open(
      tester,
      0,
      reactionSender: '@bob:example.org',
      reactionSecond: 0,
    );
    expect(room.timeline.markers, isEmpty);
  });
}
