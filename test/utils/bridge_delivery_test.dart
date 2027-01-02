import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/utils/bridge_delivery_status.dart';
import 'package:extera_next/utils/room_bridge.dart';

const _bot = '@telegrambot:example.org';

class _Room extends Fake implements Room {
  @override
  RoomId get id => RoomId('!test:example.org');

  @override
  final states = {
    'uk.half-shot.bridge': {
      'telegram': StrippedStateEvent(
        type: 'uk.half-shot.bridge',
        senderId: UserId(_bot),
        content: {
          'bridgebot': _bot,
          'protocol': {'id': 'telegram'},
        },
      ),
    },
  };
}

Event _event(Room room, String id, {required String sender, String? target}) =>
    Event(
      room: room,
      eventId: EventId(id),
      senderId: UserId(sender),
      originServerTs: DateTime.utc(2026),
      type: target == null ? EventTypes.Message : bridgeDeliveryEventType,
      content: target == null
          ? const {}
          : {
              'status': 'SUCCESS',
              'm.relates_to': {'event_id': target},
            },
    );

void main() {
  test('uses the bridge protocol ID for a missing display name', () {
    final room = _Room();
    expect(room.bridgeLabel, 'Telegram');
    expect(room.bridgeBots, {_bot});
  });

  test('uses the latest status from the bridge bot for this message', () {
    final room = _Room();
    final own = _event(room, 'own', sender: '@own:example.org');
    final latest = _event(room, 'latest', sender: _bot, target: own.eventId);
    final raw = [
      _event(
        room,
        'spoofed',
        sender: '@other:example.org',
        target: own.eventId,
      ),
      _event(room, 'unrelated', sender: _bot, target: 'other-message'),
      latest,
      _event(room, 'older', sender: _bot, target: own.eventId),
      own,
    ];

    expect(latestBridgeDeliveryStatus(own, raw), latest);
  });
}
