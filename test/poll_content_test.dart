import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/events/poll_content.dart';

class _Database extends Fake implements DatabaseApi {}

class _Timeline extends Fake implements Timeline {
  @override
  final aggregatedEvents = <String, Map<String, Set<Event>>>{};

  @override
  Future<void> fetchAggregatedEvents(
    String eventId,
    String relType, {
    String? eventType,
  }) async {}
}

class _Poll {
  final room = Room(
    id: '!test:example.org',
    client: Client('test', database: _Database()),
  );
  final timeline = _Timeline();
  final events = <Event>{};
  late final Event start;

  _Poll({PollKind kind = PollKind.disclosed, int max = 1}) {
    start = Event(
      room: room,
      senderId: '@alice:example.org',
      eventId: r'$poll',
      originServerTs: DateTime.utc(2026),
      type: PollEventContent.startType,
      content: {
        'm.poll': PollStartContent(
          kind: kind,
          maxSelections: max,
          question: const PollQuestion(mText: 'Which day works for you?'),
          answers: const [
            PollAnswer(id: 'a', mText: 'Saturday'),
            PollAnswer(id: 'b', mText: 'Sunday'),
          ],
        ).toJson(),
      },
    );
    timeline.aggregatedEvents[start.eventId] = {
      RelationshipTypes.reference: events,
    };
  }

  Event respond(String user, List<String> answers, {bool end = false}) {
    final event = Event(
      room: room,
      senderId: '@$user:example.org',
      eventId: '\$event${events.length}',
      originServerTs: DateTime.utc(2026, 1, 1, 0, events.length + 1),
      type: end ? PollEventContent.endType : PollEventContent.responseType,
      content: {
        'm.relates_to': {
          'event_id': start.eventId,
          'rel_type': RelationshipTypes.reference,
        },
        if (!end) 'm.selections': answers,
      },
    );
    events.add(event);
    return event;
  }

  Widget build() => MaterialApp(
    localizationsDelegates: L10n.localizationsDelegates,
    home: Scaffold(
      body: PollWidget(
        start,
        color: Colors.black,
        linkColor: Colors.blue,
        fontSize: 16,
        timeline: timeline,
      ),
    ),
  );
}

void main() {
  testWidgets(
    'counts valid voters, expands public results and refreshes re-votes',
    (tester) async {
      final poll = _Poll()
        ..respond('alice', ['a'])
        ..respond('bob', ['b'])
        ..respond('carol', ['unknown'])
        ..respond('dan', ['a', 'b'])
        ..respond('eve', ['a'])
        ..respond('eve', []);
      await tester.pumpWidget(poll.build());
      await tester.pumpAndSettle();
      expect(find.text('1 · 50%'), findsNWidgets(2));
      expect(find.textContaining('@alice'), findsNothing);
      await tester.tap(find.text('2 votes'));
      await tester.pumpAndSettle();
      expect(find.textContaining('@alice:example.org'), findsOneWidget);
      expect(find.textContaining('@bob:example.org'), findsOneWidget);
      expect(find.textContaining('@eve'), findsNothing);
      poll.room.client.onTimelineEvent.add(poll.respond('bob', ['a']));
      await tester.pumpAndSettle();
      expect(find.text('2 · 100%'), findsOneWidget);
      expect(find.text('0 · 0%'), findsOneWidget);
    },
  );

  testWidgets('undisclosed polls reveal only aggregate results after closing', (
    tester,
  ) async {
    final poll = _Poll(kind: PollKind.undisclosed, max: 2)
      ..respond('alice', ['a', 'b'])
      ..respond('bob', ['b']);
    await tester.pumpWidget(poll.build());
    await tester.pumpAndSettle();
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('2 votes'), findsNothing);
    poll.room.client.onTimelineEvent.add(poll.respond('alice', [], end: true));
    await tester.pumpAndSettle();
    expect(find.text('2 votes'), findsOneWidget);
    expect(find.text('1 · 50%'), findsOneWidget);
    expect(find.text('2 · 100%'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    expect(find.textContaining('@alice'), findsNothing);
  });
}
