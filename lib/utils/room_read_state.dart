import 'package:matrix/matrix.dart';

import 'package:extera_next/utils/privacy_options.dart';

extension RoomReadState on Room {
  bool get showsAsUnread => isUnread || hasNewMessages;

  Future<void> markAsRead() async {
    var eventId = lastEvent?.eventId;
    if (notificationCount > 0) {
      // Reactions and other events can be newer than the room preview.
      try {
        final events = await client.getRoomEvents(id, Direction.b, limit: 1);
        eventId = events.chunk.firstOrNull?.eventId ?? eventId;
      } catch (error, stackTrace) {
        Logs().w('Failed to fetch the latest room event', error, stackTrace);
      }
    }
    if (eventId != null && eventId.isValidMatrixIdStrict()) {
      await setReadMarker(
        eventId,
        mRead: eventId,
        public: shouldSendPublicReadReceipts(client, id),
      );
    }
    if (markedUnread) await markUnread(false);
  }
}
