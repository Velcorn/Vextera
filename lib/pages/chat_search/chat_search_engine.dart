import 'package:matrix/matrix.dart';

typedef SearchPage = ({
  List<Event> events,
  String? nextBatch,
  DateTime? searchedUntil,
});

Future<SearchPage> fetchSearchPage(
  Room room,
  String batch,
  bool Function(Event) matches,
) => room.searchEvents(
  nextBatch: batch,
  limit: 1000,
  includeEventTypes: const {
    EventTypes.Message,
    EventTypes.Sticker,
    EventTypes.Encrypted,
  },
  searchFunc: matches,
);

List<Event> _sorted(Iterable<Event> events) =>
    events.toList()
      ..sort((a, b) => b.originServerTs.compareTo(a.originServerTs));

Stream<(List<Event>, String?)> searchPages({
  required Room room,
  required Future<SearchPage> Function(String) fetch,
  required bool Function(Event) matches,
  String? prevBatch,
  List<Event> previous = const [],
  DateTime? notBefore,
  required bool Function() isCancelled,
  int maxPages = 10,
  int minResults = 32,
}) async* {
  final results = {for (final event in previous) event.eventId: event};
  final initial = results.length;
  var batch = prevBatch;
  if (batch == null) {
    batch = room.prev_batch;
    const limit = 1000;
    for (var start = 0; !isCancelled(); start += limit) {
      final events = await room.client.database.getEventList(
        room,
        start: start,
        limit: limit,
      );
      if (isCancelled()) return;
      if (events.isEmpty) break;
      for (final event in events.where(matches)) {
        results[event.eventId] = event;
      }
      final oldest = events.last;
      if (oldest.type == EventTypes.RoomCreate ||
          (notBefore != null && oldest.originServerTs.isBefore(notBefore))) {
        batch = null;
        break;
      }
    }
    if (isCancelled()) return;
    if (results.isNotEmpty || batch == null) {
      yield (_sorted(results.values), batch);
    }
    if (batch == null || results.length - initial >= minResults) return;
  }
  final seen = <String?>{batch};
  for (var i = 0; batch != null && i < maxPages && !isCancelled(); i++) {
    SearchPage page;
    try {
      page = await fetch(batch);
    } catch (e) {
      if (isCancelled()) return;
      if (e is MatrixException && e.error == MatrixError.M_FORBIDDEN) {
        batch = null;
      } else if (results.isEmpty) {
        rethrow;
      }
      yield (_sorted(results.values), batch);
      return;
    }
    if (isCancelled()) return;
    for (final event in page.events.where(matches)) {
      results[event.eventId] = event;
    }
    batch = page.nextBatch;
    if (!seen.add(batch) ||
        (notBefore != null &&
            (page.searchedUntil?.isBefore(notBefore) ?? false))) {
      batch = null;
    }
    yield (_sorted(results.values), batch);
    if (batch == null || results.length - initial >= minResults) return;
  }
}
