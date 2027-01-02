import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/events/poll_content.dart';
import 'package:extera_next/pages/chat/vote_results_dialog.dart';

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
    id: const RoomId('!test:example.org'),
    client: Client('test', database: _Database()),
  );
  final timeline = _Timeline();
  final events = <Event>{};
  late final Event start;

  _Poll({PollKind kind = PollKind.disclosed, int max = 1}) {
    start = Event(
      room: room,
      senderId: const UserId('@alice:example.org'),
      eventId: const EventId(r'$poll'),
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
      senderId: UserId('@$user:example.org'),
      eventId: EventId('\$event${events.length}'),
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

  Future<void> openResults(WidgetTester tester) async {
    await showPollResultsDialog(
      tester.element(find.byType(PollWidget)),
      start,
      timeline: timeline,
    );
    await tester.pumpAndSettle();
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
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  testWidgets(
    'counts valid voters, hides names in chat and refreshes re-votes',
    (tester) async {
      final poll = _Poll()
        ..respond('alice', ['a'])
        ..respond('bob', ['b'])
        ..respond('carol', ['unknown'])
        ..respond('dan', ['a', 'b'])
        ..respond('eve', ['a'])
        ..respond('eve', []);
      poll.room.setState(
        Event(
          room: poll.room,
          type: EventTypes.RoomMember,
          eventId: const EventId(r'$member'),
          senderId: const UserId('@alice:example.org'),
          stateKey: '@alice:example.org',
          originServerTs: DateTime.utc(2026),
          content: {'membership': 'join', 'displayname': 'Alice Smith'},
        ),
      );
      await tester.pumpWidget(poll.build());
      await tester.pumpAndSettle();
      expect(find.text('1 · 50%'), findsNWidgets(2));
      expect(find.textContaining('@alice'), findsNothing);
      expect(find.textContaining('2 voters'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      poll.room.client.onTimelineEvent.add(poll.respond('bob', ['a']));
      await tester.pumpAndSettle();
      expect(find.text('2 · 100%'), findsOneWidget);
      expect(find.text('0 · 0%'), findsOneWidget);
      await poll.openResults(tester);
      expect(find.text('2 votes'), findsOneWidget);
      expect(find.text('0 votes'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.byType(Chip), findsNWidgets(2));
      expect(find.text('Alice Smith'), findsOneWidget);
      expect(find.text('bob'), findsOneWidget);
      expect(find.textContaining('@'), findsNothing);
      poll.room.client.onTimelineEvent.add(poll.respond('alice', []));
      await tester.pumpAndSettle();
      expect(find.text('1 voter'), findsOneWidget);
      expect(find.text('1 vote'), findsOneWidget);
      expect(find.byType(Chip), findsOneWidget);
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
    expect(find.textContaining('2 voters'), findsNothing);
    poll.room.client.onTimelineEvent.add(poll.respond('alice', [], end: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 voters'), findsOneWidget);
    expect(find.text('1 · 50%'), findsOneWidget);
    expect(find.text('2 · 100%'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    expect(find.textContaining('@alice'), findsNothing);
    await poll.openResults(tester);
    expect(find.text('2 voters'), findsOneWidget);
    expect(find.text('1 vote'), findsOneWidget);
    expect(find.text('2 votes'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.byType(Chip), findsNothing);
  });

  testWidgets('only public results expand additional voters', (tester) async {
    final poll = _Poll();
    for (var i = 0; i < 5; i++) {
      poll.respond('user$i', ['a']);
    }
    await tester.pumpWidget(poll.build());
    await tester.pumpAndSettle();
    expect(find.byType(Chip), findsNothing);
    await poll.openResults(tester);
    expect(find.byType(Chip), findsNWidgets(3));
    await tester.tap(find.text('+2'));
    await tester.pumpAndSettle();
    expect(find.byType(Chip), findsNWidgets(5));
  });
}
