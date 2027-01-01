import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'read_receipt_style.dart';

class ReadReceiptAvatars extends StatelessWidget {
  final List<Receipt> receipts;
  final int maxAvatars;

  const ReadReceiptAvatars(this.receipts, {super.key, this.maxAvatars = 5});

  static ReadReceiptAvatars? forEvent(
    Event event,
    Timeline timeline,
    List<Event>? filteredEvents,
  ) {
    if (currentReadReceiptStyle != ReadReceiptStyle.avatars) return null;
    final direct = event.room.isDirectChat;
    if (!direct) {
      final mode = groupReceiptAvatars;
      if (mode == GroupReceiptAvatars.hidden) return null;
      if (mode == GroupReceiptAvatars.latest) {
        // A historical timeline can end before the room's latest message.
        if (filteredEvents == null || timeline.canRequestFuture) return null;
        final latest = filteredEvents
            .where((e) => e.rendersAsMessage)
            .firstOrNull;
        if (event.eventId != latest?.eventId) return null;
      }
    }

    final receipts = event.receipts
        .where(
          (receipt) =>
              receipt.user.id != event.room.client.userID &&
              receipt.user.id != event.senderId &&
              !event.room.client.ignoredUsers.contains(receipt.user.id) &&
              !event.room.client.shouldHideSoftIgnoredUser(receipt.user.id),
        )
        .toList();
    if (receipts.isEmpty) return null;
    receipts.sort((a, b) => a.time.compareTo(b.time));
    return ReadReceiptAvatars(receipts, maxAvatars: direct ? 5 : 3);
  }

  @override
  Widget build(BuildContext context) {
    if (receipts.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Padding(
        padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final receipt in receipts.take(maxAvatars))
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Avatar(
                  client: receipt.user.room.client,
                  mxContent: receipt.user.avatarUrl,
                  name: receipt.user.calcDisplayname(),
                  size: 18,
                ),
              ),
            if (receipts.length > maxAvatars)
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  shape: const StadiumBorder(),
                  child: Center(
                    widthFactor: 1.3,
                    heightFactor: 1,
                    child: Text(
                      '+${receipts.length - maxAvatars}',
                      style: const TextStyle(fontSize: 9),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
