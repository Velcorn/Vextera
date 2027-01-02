import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/pages/chat_search/chat_search_engine.dart';

class _Event extends Fake implements Event {
  _Event(this.n, [this.type = EventTypes.Message]);
  @override
  final String type;
  final int n;
  @override
  EventId get eventId => EventId('e$n');
  @override
  DateTime get originServerTs => DateTime(2026, 1, n);
}

class _Forbidden extends Fake implements MatrixException {
  @override
  MatrixError get error => MatrixError.M_FORBIDDEN;
}

SearchPage _page(String? next, List<Event> events) => (
  events: events,
  nextBatch: next,
  searchedUntil: events.lastOrNull?.originServerTs,
);

class _Database extends Fake implements DatabaseApi {
  final starts = <int>[];
  List<Event> events = [];
  @override
  Future<List<Event>> getEventList(
    Room room, {
    int start = 0,
    bool onlySending = false,
    int? limit,
  }) async {
    starts.add(start);
    return events.skip(start).take(limit!).toList();
  }
}

class _Client extends Fake implements Client {
  @override
  final _Database database = _Database();
}

class _Room extends Fake implements Room {
  @override
  final _Client client = _Client();
  @override
  // ignore: non_constant_identifier_names
  String? prev_batch = 'server';
}

void main() {
  late _Room room;
  setUp(() => room = _Room());

  test('local results arrive before the first server response', () async {
    room.client.database.events = [_Event(2)];
    final response = Completer<SearchPage>();
    final requested = Completer<String>();
    final pages = StreamIterator(
      searchPages(
        room: room,
        fetch: (batch) {
          requested.complete(batch);
          return response.future;
        },
        matches: (_) => true,
        isCancelled: () => false,
      ),
    );
    expect(await pages.moveNext(), isTrue);
    expect(pages.current.$1.single.eventId, 'e2');
    final next = pages.moveNext();
    expect(await requested.future, 'server');
    response.complete(_page(null, [_Event(1)]));
    expect(await next, isTrue);
    expect(pages.current.$1.length, 2);
    await pages.cancel();
  });

  test('offline keeps local matches and retry cursor', () async {
    room.client.database.events = [_Event(2)];
    final pages = await searchPages(
      room: room,
      fetch: (_) async => throw StateError('offline'),
      matches: (_) => true,
      isCancelled: () => false,
    ).toList();
    expect(pages.last.$1.single.eventId, 'e2');
    expect(pages.last.$2, 'server');
  });

  test('room creation, absent cursor or date cutoff stop locally', () async {
    for (final reason in ['create', 'cursor', 'date']) {
      room = _Room();
      if (reason == 'cursor') room.prev_batch = null;
      room.client.database.events = [
        _Event(3),
        _Event(
          1,
          reason == 'create' ? EventTypes.RoomCreate : EventTypes.Message,
        ),
      ];
      var calls = 0;
      final page = await searchPages(
        room: room,
        fetch: (_) async => _page('${++calls}', []),
        matches: (event) => event.eventId == 'e3',
        notBefore: reason == 'date' ? DateTime(2026, 1, 2) : null,
        isCancelled: () => false,
      ).single;
      expect(page.$2, isNull);
      expect(calls, 0);
      if (reason == 'date') expect(room.client.database.starts, [0]);
    }
  });
  test('whole local page, sorted and unique, preserves continuation', () async {
    room.client.database.events = [...List.generate(40, _Event.new), _Event(1)];
    var calls = 0;
    final page = await searchPages(
      room: room,
      fetch: (_) async => _page('${++calls}', []),
      matches: (_) => true,
      isCancelled: () => false,
    ).single;
    expect(calls, 0);
    expect(page.$1.length, 40);
    expect(page.$1.first.eventId, 'e39');
    expect(page.$2, 'server');
  });
  test(
    'no matches continues, previous and duplicates do not count toward minimum',
    () async {
      final pages = await searchPages(
        room: room,
        previous: [_Event(2)],
        prevBatch: 'a',
        minResults: 1,
        fetch: (batch) async => switch (batch) {
          'a' => _page('b', [_Event(1)]),
          'b' => _page('c', [_Event(2)]),
          _ => _page('d', [_Event(3)]),
        },
        matches: (event) => event.eventId != 'e1',
        isCancelled: () => false,
      ).toList();
      expect(pages.length, 3);
      expect(pages.last.$1.length, 2);
      expect(pages.last.$2, 'd');
    },
  );
  test('exhaustion, stalled batch and date stop', () async {
    for (final next in [null, 'a', 'b']) {
      final page = await searchPages(
        room: room,
        prevBatch: 'a',
        notBefore: next == 'b' ? DateTime(2026, 1, 2) : null,
        fetch: (_) async => _page(next, [_Event(1)]),
        matches: (_) => true,
        isCancelled: () => false,
      ).single;
      expect(page.$2, isNull);
    }
  });
  test('page cap keeps cursor', () async {
    var count = 0;
    final pages = await searchPages(
      room: room,
      maxPages: 2,
      fetch: (_) async => _page('${++count}', []),
      matches: (_) => true,
      isCancelled: () => false,
    ).toList();
    expect(pages.last.$2, '2');
  });
  test('cancel during fetch', () async {
    var cancelled = false;
    final pages = await searchPages(
      room: room,
      fetch: (_) async {
        cancelled = true;
        return _page(null, [_Event(1)]);
      },
      matches: (_) => true,
      isCancelled: () => cancelled,
    ).toList();
    expect(pages, isEmpty);
  });
  test('forbidden keeps results, other errors propagate', () async {
    final pages = await searchPages(
      room: room,
      fetch: (batch) async =>
          batch == 'server' ? _page('b', [_Event(1)]) : throw _Forbidden(),
      matches: (_) => true,
      isCancelled: () => false,
    ).toList();
    expect(pages.last.$1.single.eventId, 'e1');
    expect(pages.last.$2, isNull);
    await expectLater(
      searchPages(
        room: room,
        fetch: (_) async => throw StateError('offline'),
        matches: (_) => true,
        isCancelled: () => false,
      ),
      emitsError(isStateError),
    );
  });
}
