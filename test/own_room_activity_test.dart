import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/utils/own_room_activity.dart';

class _Client extends Fake implements Client {
  @override
  UserId? userID = const UserId('@ana:example.org');
  @override
  final onTimelineEvent = CachedStreamController<Event>();
}

class _Room extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  RoomId get id => RoomId('!test:example.org');
  @override
  Event? lastEvent;

  Event event(int ms, {String? sender, String type = EventTypes.Message}) =>
      Event(
        room: this,
        eventId: EventId('event-$ms'),
        senderId: UserId(sender ?? client.userID!),
        type: type,
        originServerTs: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
        content: {},
      );
}

void main() {
  testWidgets(
    'only newer own timeline activity persists after the quiet period',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final room = _Room();
      final client = room.client;
      final stream = client.onTimelineEvent;
      final activity = OwnRoomActivity(prefs)..register(client, 'a');
      addTearDown(stream.close);
      addTearDown(activity.dispose);
      stream.add(room.event(100, sender: '@bob:example.org'));
      stream.add(room.event(101, type: EventTypes.RoomMember));
      await tester.pump();
      expect(activity.lastActivity(room), isNull);
      stream.add(room.event(20, type: EventTypes.Sticker));
      await tester.pump();
      expect(activity.lastActivity(room)?.millisecondsSinceEpoch, 20);
      await tester.pump(const Duration(seconds: 1));
      stream.add(room.event(30, type: EventTypes.Reaction));
      stream.add(room.event(10));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(OwnRoomActivity(prefs).lastActivity(room), isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(
        OwnRoomActivity(prefs).lastActivity(room)?.millisecondsSinceEpoch,
        30,
      );
      room.lastEvent = room.event(40);
      expect(activity.lastActivity(room), room.lastEvent!.originServerTs);
      room.lastEvent = null;
      activity.cancel('a');
      stream.add(room.event(50));
      await tester.pump();
      expect(activity.lastActivity(room)?.millisecondsSinceEpoch, 30);
      client.userID = const UserId('@bob:example.org');
      expect(activity.lastActivity(room), isNull);
      activity.register(client, 'b');
      stream.add(room.event(60, type: EventTypes.Encrypted));
      await tester.pump();
      activity.dispose();
      expect(
        OwnRoomActivity(prefs).lastActivity(room)?.millisecondsSinceEpoch,
        60,
      );
      client.userID = null;
      expect(activity.lastActivity(room), isNull);
    },
  );

  test('corrupt history falls back to the latest own message', () async {
    final room = _Room();
    final key = 'own_room_activity_${Uri.encodeComponent(room.client.userID!)}';
    SharedPreferences.setMockInitialValues({key: '{'});
    final activity = OwnRoomActivity(await SharedPreferences.getInstance());
    room.lastEvent = room.event(30, sender: '@bob:example.org');
    expect(activity.lastActivity(room), isNull);
    room.lastEvent = room.event(20);
    expect(activity.lastActivity(room), room.lastEvent!.originServerTs);
  });
}
