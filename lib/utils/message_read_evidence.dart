import 'package:matrix/matrix.dart';

/// Projects receipt positions and DM peer activity from a newest-first
/// timeline onto the sender's messages.
Set<String> readMessageIds(
  Iterable<Event> timeline, {
  required String senderId,
  required Set<String> receiptEventIds,
  String? peerId,
}) {
  final readMessages = <String>{};
  var covered = false;
  for (final event in timeline) {
    if (receiptEventIds.contains(event.eventId)) covered = true;
    if (event.status != EventStatus.synced) continue;
    if (event.senderId == senderId) {
      if (covered) readMessages.add(event.eventId);
    } else if (event.senderId == peerId &&
        event.stateKey == null &&
        !event.redacted &&
        const {
          EventTypes.Message,
          EventTypes.Sticker,
          EventTypes.Encrypted,
          EventTypes.Reaction,
        }.contains(event.type)) {
      covered = true;
    }
  }
  return readMessages;
}
