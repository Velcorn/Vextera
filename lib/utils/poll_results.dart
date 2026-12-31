import 'package:matrix/matrix.dart';

class PollResults {
  static Stream<Event> changes(Event poll) =>
      poll.room.client.onTimelineEvent.stream.where(
        (event) =>
            event.relationshipEventId == poll.eventId &&
            (PollEventContent.isPollResponseType(event.type) ||
                PollEventContent.isPollEndType(event.type)),
      );

  final Map<String, Set<String>> _responses;
  final _voters = <String, List<String>>{};

  PollResults(Event event, Timeline timeline, PollStartContent poll)
    : _responses = event.getPollResponses(timeline) {
    final ids = poll.answers.map((answer) => answer.id).toSet()..remove('');
    // The SDK keeps the latest ballot, including withdrawals and unreadable votes.
    _responses.removeWhere(
      (_, answers) =>
          answers.isEmpty ||
          answers.length > poll.maxSelections ||
          !ids.containsAll(answers),
    );
    for (final response in _responses.entries) {
      for (final id in response.value) {
        (_voters[id] ??= []).add(response.key);
      }
    }
  }

  int get total => _responses.length;
  Set<String>? selections(String? userId) => _responses[userId];
  List<String> voters(String id) => _voters[id] ?? const [];
  int count(String id) => voters(id).length;
  double fraction(String id) => total == 0 ? 0 : count(id) / total;
  String percentage(String id) => '${(fraction(id) * 100).round()}%';
}
