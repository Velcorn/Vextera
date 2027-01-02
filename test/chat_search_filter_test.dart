import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/pages/chat_search/chat_search_filter.dart';

class _Room extends Fake implements Room {
  @override
  RoomId get id => RoomId("!room:example.org");
}

Event message({
  String type = EventTypes.Message,
  String kind = MessageTypes.Text,
  String body = 'Pizza',
  bool voice = false,
  bool edit = false,
  DateTime? time,
}) => Event(
  room: _Room(),
  eventId: const EventId('id'),
  senderId: const UserId('anna'),
  type: type,
  originServerTs: time ?? DateTime(2026, 3, 29),
  content: {
    'msgtype': kind,
    'body': body,
    if (voice) 'org.matrix.msc3245.voice': {},
    if (edit) 'm.relates_to': {'rel_type': 'm.replace'},
  },
);

class _Redacted extends Fake implements Event {
  @override
  String get type => EventTypes.Message;
  @override
  bool get redacted => true;
}

void main() {
  test('message eligibility and case', () {
    final f = ChatSearchFilter();
    expect(f.matches(message(), ' IZz '), isTrue);
    expect(f.matches(message(), 'pasta'), isFalse);
    expect(f.matches(message(edit: true), ''), isFalse);
    expect(f.matches(message(edit: true), 'pizza'), isTrue);
    expect(f.matches(_Redacted(), ''), isFalse);
    expect(f.matches(message(type: EventTypes.RoomName), ''), isFalse);
  });
  test('content and reply fallback', () {
    for (final (event, kind) in [
      (message(kind: MessageTypes.Image), SearchHas.image),
      (message(type: EventTypes.Sticker), SearchHas.image),
      (message(kind: MessageTypes.Video), SearchHas.video),
      (message(kind: MessageTypes.File), SearchHas.file),
      (message(kind: MessageTypes.Audio), SearchHas.file),
      (message(kind: MessageTypes.Audio, voice: true), SearchHas.voice),
      (message(body: 'HTTPS://example.org'), SearchHas.link),
      (message(body: 'www.example.org'), SearchHas.link),
    ]) {
      expect(SearchHas.values.where((k) => hasContent(event, k)), [kind]);
    }
    expect(
      hasContent(
        message(body: '> <@anna:x> http://x\n> www.x\n\nPizza'),
        SearchHas.link,
      ),
      isFalse,
    );
  });
  test('any sender, all content and text', () {
    final f = ChatSearchFilter(
      senders: {'ben', 'anna'},
      has: {SearchHas.link, SearchHas.image},
    );
    final event = message(kind: MessageTypes.Image, body: 'pizza http://x');
    expect(f.matches(event, 'pizza'), isTrue);
    expect(f.matches(event, 'bread'), isFalse);
    expect(f.copyWith(senders: {'ben'}).matches(event, ''), isFalse);
    expect(f.matches(message(), ''), isFalse);
    expect(f.matches(message(), '', includeHas: false), isTrue);
  });
  test('local DST boundaries and mutually exclusive dates', () {
    final day = DateTime(2026, 3, 29);
    final tomorrow = DateTime(2026, 3, 30);
    final on = ChatSearchFilter().withDate('on', day);
    final before = on.withDate('before', day);
    final after = on.withDate('after', day);
    expect(before.on, isNull);
    expect(after.withDate('on', day).after, isNull);
    for (final (time, f) in [
      (day.subtract(const Duration(seconds: 1)), before),
      (day, on),
      (tomorrow.subtract(const Duration(seconds: 1)), on),
      (tomorrow, after),
    ]) {
      expect(
        [
          before,
          on,
          after,
        ].where((filter) => filter.matches(message(time: time), '')),
        [f],
      );
    }
  });
  test('strict dates', () {
    final now = DateTime(2026, 3, 30, 12);
    for (final value in ['2026-02-31', '2026-3-29', '2026-13-01', 'tomorrow']) {
      expect(parseSearchDate(value, now), isNull);
    }
    expect(parseSearchDate('today', now), DateTime(2026, 3, 30));
    expect(parseSearchDate('yesterday', now), DateTime(2026, 3, 29));
    expect(parseSearchDate('2026-03-29', now), DateTime(2026, 3, 29));
  });
  test('only standalone tokens at the caret', () {
    for (final i in [0, 4, 7]) {
      expect(activeSearchToken('from:an pizza', i), (
        key: 'from',
        value: 'an',
        start: 0,
        end: 7,
      ));
    }
    expect(activeSearchToken('x has:li z', 6)?.value, 'li');
    expect(activeSearchToken('x on:', 5)?.key, 'on');
    for (final text in ['http://x', 'wherefrom:a', 'from:a x']) {
      expect(activeSearchToken(text, text.length), isNull);
    }
  });
}
