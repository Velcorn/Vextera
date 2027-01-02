import 'package:flutter/widgets.dart';

import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/bridged_sender.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/utils/message_read_evidence.dart';
import 'package:extera_next/utils/room_bridge.dart';
import '../config/app_config.dart';

extension RoomStatusExtension on Room {
  String getLocalizedTypingText(BuildContext context) {
    var typingText = '';
    final typingUsers = this.typingUsers;
    typingUsers.removeWhere((User u) => u.id == client.userID);
    typingUsers.removeWhere((User u) => client.ignoredUsers.contains(u.id));
    typingUsers.removeWhere(
      (User u) => client.shouldHideSoftIgnoredUser(u.id),
    );

    if (AppConfig.hideTypingUsernames) {
      typingText = L10n.of(context).isTyping;
      if (typingUsers.first.id != directChatMatrixID) {
        typingText = L10n.of(context).numUsersTyping(typingUsers.length);
      }
    } else if (typingUsers.length == 1) {
      typingText = L10n.of(context).isTyping;
      if (typingUsers.first.id != directChatMatrixID) {
        typingText = L10n.of(
          context,
        ).userIsTyping(typingUsers.first.calcDisplayname());
      }
    } else if (typingUsers.length == 2) {
      typingText = L10n.of(context).userAndUserAreTyping(
        typingUsers.first.calcDisplayname(),
        typingUsers[1].calcDisplayname(),
      );
    } else if (typingUsers.length > 2) {
      typingText = L10n.of(context).userAndOthersAreTyping(
        typingUsers.first.calcDisplayname(),
        (typingUsers.length - 1),
      );
    }
    return typingText;
  }

  /// The newest event that should be previewed in the chat list.
  ///
  /// The SDK does not expose a synchronous room timeline, so only the last
  /// event is considered; a soft ignored sender yields no preview.
  Event? get previewLastEvent {
    final lastEvent = this.lastEvent;
    if (lastEvent == null ||
        !client.shouldHideSoftIgnoredUser(lastEvent.senderId)) {
      return lastEvent;
    }
    return null;
  }

  List<Receipt> getReceipts(Timeline timeline, {String? eventId}) {
    if (timeline.events.isEmpty) return [];
    eventId ??= timeline.events.first.eventId;
    // print(eventId);

    final lastReceipts = <Receipt>{};
    // now we iterate the timeline events until we hit the first rendered event
    for (final event in timeline.events) {
      lastReceipts.addAll(event.receipts);
      if (event.eventId == eventId) {
        break;
      }
    }
    lastReceipts.removeWhere(
      (receipt) =>
          receipt.user.id == client.userID ||
          receipt.user.id == timeline.events.first.senderId ||
          client.ignoredUsers.contains(receipt.user.id) ||
          client.shouldHideSoftIgnoredUser(receipt.user.id),
    );
    return lastReceipts.toList();
  }

  bool hasBeenReadBySomeone(Timeline timeline, String eventId) {
    if (timeline.events.isEmpty) return false;
    for (final event in timeline.events) {
      if (event.receipts
          .where(
            (receipt) =>
                receipt.user.id != client.userID! &&
                !client.shouldHideSoftIgnoredUser(receipt.user.id),
          )
          .isNotEmpty) {
        return true;
      }
      if (event.eventId == eventId) {
        break;
      }
    }
    return true;
  }

  Set<String> get readReceiptEventIds {
    final sender = client.userID;
    if (sender == null) return const {};
    final peer = directChatMatrixID;
    final bots = bridgeBots;
    return {
      for (final scope in [receiptState.global, receiptState.mainThread])
        if (scope != null)
          for (final receipt in scope.otherUsers.entries)
            if (receipt.key != sender &&
                !bots.contains(receipt.key) &&
                !isKnownBridgeBot(receipt.key) &&
                !client.shouldHideSoftIgnoredUser(receipt.key) &&
                (peer == null || receipt.key == peer))
              receipt.value.eventId,
    };
  }

  String? get readActivityPeer {
    final peer = directChatMatrixID;
    return peer != null && !bridgeBots.contains(peer) && !isKnownBridgeBot(peer)
        ? peer
        : null;
  }

  /// Bridges may deliver a message before they refresh the sender's presence.
  /// Keep an absent timestamp private and never change the SDK presence cache.
  DateTime? dmLastActive(CachedPresence? presence, Iterable<Event> events) {
    final reported = presence?.lastActiveTimestamp;
    if (reported == null) return null;
    final peer = readActivityPeer;
    if (peer == null || peer == client.userID || peer != presence?.userid) {
      return reported;
    }

    final now = DateTime.now();
    var latest = reported;
    // The room preview can be newer than the loaded timeline during a jump.
    final preview = lastEvent;
    if (preview != null &&
        _isPeerMessage(preview, peer, now) &&
        preview.originServerTs.isAfter(latest)) {
      latest = preview.originServerTs;
    }
    // The SDK exposes the timeline newest first, including our own replies.
    for (final event in events) {
      if (!_isPeerMessage(event, peer, now)) continue;
      if (event.originServerTs.isAfter(latest)) latest = event.originServerTs;
      break;
    }
    return latest;
  }

  bool _isPeerMessage(Event event, String peer, DateTime now) =>
      event.senderId == peer &&
      event.status == EventStatus.synced &&
      event.stateKey == null &&
      !event.redacted &&
      event.rendersAsMessage &&
      !event.originServerTs.isAfter(now);

  Future<bool> hasLaterReceipt(String eventId, Set<String> receipts) async {
    // The SDK stores synced IDs newest first. Both positions must be known.
    final ids = await client.database.getEventIdList(this);
    final index = ids.indexOf(eventId);
    if (index <= 0) return false;
    if (ids.take(index).any(receipts.contains)) return true;
    final peer = readActivityPeer;
    final sender = client.userID;
    if (peer == null || sender == null) return false;
    final count = index.clamp(0, 30);
    // Per-ID reads see cached sync events before the transaction commits.
    final events = await Future.wait([
      for (final id in ids.getRange(index - count, index + 1))
        client.database.getEventById(id, this),
    ]);
    return readMessageIds(
      events.whereType<Event>(),
      senderId: sender,
      receiptEventIds: receipts,
      peerId: peer,
    ).contains(eventId);
  }

  Set<String> readMessages(Timeline timeline) {
    final sender = client.userID;
    if (sender == null) return const {};
    return readMessageIds(
      timeline.events,
      senderId: sender,
      receiptEventIds: readReceiptEventIds,
      peerId: readActivityPeer,
    );
  }
}
