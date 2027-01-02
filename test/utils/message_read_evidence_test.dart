import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/utils/message_read_evidence.dart';

class _Room extends Fake implements Room {
  @override
  RoomId get id => RoomId('!test:example.org');
}

const _own = '@own:example.org';
const _peer = '@peer:example.org';

Event _event(
  String id, {
  String sender = _own,
  String type = EventTypes.Message,
  Map<String, Object?> content = const {},
}) => Event(
  room: _Room(),
  eventId: EventId(id),
  senderId: UserId(sender),
  originServerTs: DateTime.utc(2026),
  type: type,
  content: content,
);

void main() {
  test(
    'a receipt on a hidden event covers older messages in timeline order',
    () {
      final raw = [
        _event('new'),
        _event('hidden', sender: _peer, type: EventTypes.Reaction),
        _event('old'),
        _event('older'),
      ];

      expect(readMessageIds(raw, senderId: _own, receiptEventIds: {'hidden'}), {
        'old',
        'older',
      });
    },
  );

  test('peer reactions and replies cover only older messages', () {
    final raw = [
      _event('newer'),
      _event(
        'reaction',
        sender: _peer,
        type: EventTypes.Reaction,
        content: {
          'm.relates_to': {'rel_type': 'm.annotation', 'event_id': 'reacted'},
        },
      ),
      _event(
        'reply',
        sender: _peer,
        content: {
          'm.relates_to': {
            'm.in_reply_to': {'event_id': 'replied'},
          },
        },
      ),
      _event(
        'non-peer reaction',
        sender: '@other:example.org',
        type: EventTypes.Reaction,
        content: {
          'm.relates_to': {'rel_type': 'm.annotation', 'event_id': 'between'},
        },
      ),
      _event('reacted'),
      _event('between'),
      _event('replied'),
      _event('older'),
    ];

    expect(
      readMessageIds(raw, senderId: _own, receiptEventIds: {}, peerId: _peer),
      {'reacted', 'between', 'replied', 'older'},
    );
    expect(readMessageIds(raw, senderId: _own, receiptEventIds: {}), isEmpty);
  });

  test(
    'fallback replies count while redactions and bridge statuses do not',
    () {
      final reaction = _event(
        'redacted',
        sender: _peer,
        type: EventTypes.Reaction,
        content: {
          'm.relates_to': {'rel_type': 'm.annotation', 'event_id': 'target'},
        },
      );
      reaction.setRedactionEvent(
        _event('redaction', sender: _peer, type: EventTypes.Redaction),
      );
      final raw = [
        _event(
          'status',
          sender: _peer,
          type: 'com.beeper.message_send_status',
          content: {
            'm.relates_to': {
              'm.in_reply_to': {'event_id': 'target'},
            },
          },
        ),
        reaction,
        _event('unread'),
        _event(
          'fallback',
          sender: _peer,
          content: {
            'm.relates_to': {
              'is_falling_back': true,
              'm.in_reply_to': {'event_id': 'target'},
            },
          },
        ),
        _event('target'),
      ];
      expect(
        readMessageIds(raw, senderId: _own, receiptEventIds: {}, peerId: _peer),
        {'target'},
      );
    },
  );

  for (final type in [
    EventTypes.Message,
    EventTypes.Sticker,
    EventTypes.Encrypted,
    EventTypes.Reaction,
  ]) {
    test('peer $type covers older messages only in DMs', () {
      final raw = [
        _event('new'),
        _event('activity', sender: _peer, type: type),
        _event('old'),
      ];
      expect(
        readMessageIds(raw, senderId: _own, receiptEventIds: {}, peerId: _peer),
        {'old'},
      );
      expect(readMessageIds(raw, senderId: _own, receiptEventIds: {}), isEmpty);
    });
  }

  test('peer edits count in timeline order', () {
    final raw = [
      _event(
        'edit',
        sender: _peer,
        content: {
          'm.relates_to': {'rel_type': 'm.replace', 'event_id': 'original'},
        },
      ),
      _event('old'),
    ];
    expect(
      readMessageIds(raw, senderId: _own, receiptEventIds: {}, peerId: _peer),
      {'old'},
    );
  });
}
