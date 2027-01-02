import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/utils/date_time_extension.dart';
import 'package:extera_next/utils/room_status_extension.dart';
import 'package:extera_next/widgets/background_audio_player.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/overflow_marquee.dart';

class _Database extends Fake implements DatabaseApi {}

class _Client extends Client {
  _Client() : super('read-marker', database: _Database());

  @override
  UserId get userID => UserId('@me:example.org');

  @override
  String get prevBatch => 'test';

  @override
  Future<CachedPresence> fetchCurrentPresence(
    String userId, {
    bool fetchOnlyFromCached = false,
  }) async =>
      CachedPresence(PresenceType.offline, null, null, false, UserId(userId));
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
  UserId? directChatMatrixID;

  late final List<Event> events;
  late final timeline = _Timeline(this, events);

  _Room(Client client, int unread, {bool own = false, this.directChatMatrixID})
    : super(id: const RoomId('!chat:example.org'), client: client) {
    final sender = directChatMatrixID ?? '@bob:example.org';
    for (final id in [client.userID!, sender]) {
      setState(
        User(UserId(id), room: this, displayName: id, membership: 'join'),
      );
    }
    events = List.generate(
      unread + 1,
      (index) => Event(
        room: this,
        eventId: EventId('\$${unread - index}:example.org'),
        senderId: UserId(own ? client.userID! : sender),
        type: EventTypes.Message,
        originServerTs: DateTime(2026, 1, 1, 12, 0, unread - index),
        content: {'msgtype': MessageTypes.Text, 'body': 'Hello'},
      ),
    );
    lastEvent = events.first;
  }

  @override
  EventId get fullyRead => EventId(r'$0:example.org');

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
  UserId? peer,
  String? reactionSender,
  int reactionSecond = 2,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  final client = _Client();
  if (peer != null) {
    client.onSync.add(SyncUpdate.fromJson({'next_batch': 'test'}));
  }
  final room = _Room(client, unread, own: own, directChatMatrixID: peer);
  if (reactionSender != null) {
    room.receiptState.global.latestOwnReceipt = LatestReceiptStateData(
      room.fullyRead,
      DateTime(2026, 1, 1, 12, 0, 1).millisecondsSinceEpoch,
    );
    room.events.insert(
      0,
      Event(
        room: room,
        eventId: const EventId(r'$reaction:example.org'),
        senderId: UserId(reactionSender),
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
  testWidgets(
    'a bridged DM shows the newer message time until presence catches up',
    (tester) async {
      const peer = UserId('@telegram_123:example.org');
      final room = await _open(tester, 0, peer: peer);
      final sent = DateTime.now().subtract(const Duration(minutes: 40));
      room.events.insert(
        0,
        Event(
          room: room,
          senderId: peer,
          eventId: const EventId(r'$new'),
          type: EventTypes.Message,
          content: {'msgtype': MessageTypes.Text, 'body': 'Hi'},
          originServerTs: sent,
        ),
      );
      final stale = sent.subtract(const Duration(days: 10));
      final presence = CachedPresence(
        PresenceType.offline,
        null,
        'Away',
        false,
        peer,
      )..lastActiveTimestamp = stale;
      room.client.onPresenceChanged.add(presence);
      await tester.pump();
      await tester.pump();
      final context = tester.element(find.byType(ChatPageWithRoom));
      final l10n = L10n.of(context);
      expect(
        tester
            .widgetList<OverflowMarquee>(find.byType(OverflowMarquee))
            .map((w) => w.text),
        contains(
          '${l10n.lastActiveAgo(sent.localizedTimeShort(context))} | Away',
        ),
      );
      expect(presence.lastActiveTimestamp, stale);
      presence.currentlyActive = true;
      room.client.onPresenceChanged.add(presence);
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widgetList<OverflowMarquee>(find.byType(OverflowMarquee))
            .map((w) => w.text),
        contains('${l10n.currentlyActive} | Away'),
      );
    },
  );

  test(
    'DM activity ignores our replies, bridge notices and absent presence',
    () {
      const peer = UserId('@bob:example.org');
      final room = _Room(_Client(), 0, own: true)..directChatMatrixID = peer;
      final presence = CachedPresence.neverSeen(peer);
      final message = Event(
        room: room,
        senderId: peer,
        eventId: const EventId(r'$message'),
        type: EventTypes.Message,
        content: {'msgtype': MessageTypes.Text},
        originServerTs: DateTime(2025, 12, 31),
      );
      room.events.addAll([
        Event(
          room: room,
          senderId: const UserId('@telegrambot:example.org'),
          eventId: const EventId(r'$notice'),
          type: EventTypes.Message,
          content: {'msgtype': MessageTypes.Notice},
          originServerTs: DateTime(2026),
        ),
        message,
      ]);
      expect(room.dmLastActive(presence, room.events), isNull);
      presence.lastActiveTimestamp = DateTime(2025);
      expect(room.dmLastActive(presence, room.events), message.originServerTs);
      presence.lastActiveTimestamp = DateTime(2026);
      expect(room.dmLastActive(presence, room.events), DateTime(2026));
      room.lastEvent = message;
      presence.lastActiveTimestamp = DateTime(2025);
      expect(room.dmLastActive(presence, const []), message.originServerTs);
    },
  );

  test('a bridge bot DM supplies neither activity nor receipts', () {
    const bot = UserId('@telegrambot:example.org');
    final room = _Room(_Client(), 0, own: true)..directChatMatrixID = bot;
    room.events.insert(
      0,
      Event(
        room: room,
        senderId: bot,
        eventId: const EventId('bot'),
        type: EventTypes.Message,
        originServerTs: DateTime.utc(2026),
        content: {},
      ),
    );
    room.receiptState.global.otherUsers[bot] = LatestReceiptStateData(
      const EventId('bot'),
      1,
    );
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
