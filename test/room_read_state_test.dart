import 'package:flutter_test/flutter_test.dart';

import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/utils/room_read_state.dart';

const _preview = r'$preview:example.org';
const _newest = r'$reaction:example.org';

class _Database extends Fake implements DatabaseApi {}

class _Client extends Client {
  _Client() : super('room-read-state', database: _Database());

  Event? newest;
  (String, Direction, int?)? eventsRequest;

  @override
  Future<GetRoomEventsResponse> getRoomEvents(
    String roomId,
    Direction dir, {
    String? from,
    String? to,
    int? limit,
    String? filter,
  }) async {
    eventsRequest = (roomId, dir, limit);
    if (newest == null) throw StateError('Offline');
    return GetRoomEventsResponse(start: 'start', chunk: [newest!]);
  }
}

class _Room extends Room {
  _Room({int count = 0, this.hasNewMessages = false, this.markedUnread = false})
    : super(
        id: const RoomId('!chat:example.org'),
        client: _Client(),
        notificationCount: count,
      );

  @override
  final bool hasNewMessages;

  @override
  bool markedUnread;

  final markers = <(String?, String?, bool?)>[];
  bool failReceipt = false;

  @override
  Future<void> setReadMarker(
    String? eventId, {
    String? mRead,
    bool? public,
  }) async {
    if (failReceipt) throw StateError('Receipt failed');
    markers.add((eventId, mRead, public));
  }

  @override
  Future<void> markUnread(bool unread) async {
    markedUnread = unread;
  }
}

Event _event(Room room, String id) => Event(
  room: room,
  eventId: EventId(id),
  senderId: const UserId('@bob:example.org'),
  type: EventTypes.Message,
  originServerTs: DateTime(2026),
  content: {'msgtype': MessageTypes.Text, 'body': 'Hello'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  test('notifications make a room unread', () {
    expect(_Room(count: 1).showsAsUnread, isTrue);
  });

  test('new messages without notifications make a room unread', () {
    expect(_Room(hasNewMessages: true).showsAsUnread, isTrue);
  });

  test('a read room stays read', () {
    expect(_Room().showsAsUnread, isFalse);
  });

  test('notifications use the newest server event for the receipt', () async {
    final room = _Room(count: 1);
    room.lastEvent = _event(room, _preview);
    final client = room.client as _Client;
    client.newest = _event(room, _newest);
    await room.markAsRead();
    expect(client.eventsRequest, (room.id, Direction.b, 1));
    expect(room.markers, [
      (_newest, _newest, AppSettings.sendPublicReadReceipts.value),
    ]);
  });

  test('failed fetch falls back to the preview', () async {
    final room = _Room(count: 1);
    room.lastEvent = _event(room, _preview);
    await room.markAsRead();
    expect(room.markers, [
      (_preview, _preview, AppSettings.sendPublicReadReceipts.value),
    ]);
  });

  test('a successful receipt clears the unread flag', () async {
    final room = _Room(markedUnread: true);
    room.lastEvent = _event(room, _preview);
    await room.markAsRead();
    expect(room.markers.single.$2, _preview);
    expect(room.markedUnread, isFalse);
  });

  test('a failed receipt preserves the unread flag', () async {
    final room = _Room(markedUnread: true)..failReceipt = true;
    room.lastEvent = _event(room, _preview);
    await expectLater(room.markAsRead(), throwsStateError);
    expect(room.markedUnread, isTrue);
  });

  test('the unread flag alone can be cleared', () async {
    final room = _Room(markedUnread: true);
    expect(room.showsAsUnread, isTrue);
    await room.markAsRead();
    expect(room.showsAsUnread, isFalse);
    expect(room.markers, isEmpty);
  });

  test('local echoes receive no receipt', () async {
    final room = _Room(hasNewMessages: true);
    room.lastEvent = _event(room, 'local-echo');
    await room.markAsRead();
    expect(room.markers, isEmpty);
  });
}
