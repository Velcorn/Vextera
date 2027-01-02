import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/utils/date_time_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/local_room_name_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/room_verified_extension.dart';
import 'package:extera_next/utils/room_status_extension.dart';
import 'package:extera_next/utils/stream_extension.dart';
import 'package:extera_next/utils/sync_status_localization.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/overflow_marquee.dart';
import 'package:extera_next/widgets/presence_builder.dart';

const _maxTopicPreviewCharacters = 65;

Widget _subtitleMarquee(String text, TextStyle style) => OverflowMarquee(
  text: text,
  style: style,
  velocity: 20.0,
  height: (style.fontSize ?? 12) + 2,
);

String _roomTopicPreview(String topic) {
  final firstLine = topic.split('\n').first.trim();
  final characters = firstLine.characters;
  if (characters.length <= _maxTopicPreviewCharacters) return firstLine;
  return '${characters.take(_maxTopicPreviewCharacters)}…';
}

String _roomSubtitle(BuildContext context, Room room) {
  final participantCount = room.summary.mJoinedMemberCount;
  final topic = _roomTopicPreview(room.topic);
  return [
    if (participantCount != null)
      L10n.of(context).countParticipants(participantCount),
    if (topic.isNotEmpty) topic,
  ].join(' | ');
}

Widget _presenceSubtitle(
  BuildContext context,
  ChatController controller,
  CachedPresence? presence,
  TextStyle style,
) {
  final statusMessage = presence?.statusMsg;
  final statusSuffix = statusMessage != null ? " | $statusMessage" : "";
  if (presence?.currentlyActive == true) {
    return _subtitleMarquee(
      "${L10n.of(context).currentlyActive}$statusSuffix",
      style,
    );
  }
  final lastActiveTimestamp = controller.room.dmLastActive(
    presence,
    controller.timeline?.events ?? const [],
  );
  if (lastActiveTimestamp != null) {
    final lastActive = L10n.of(
      context,
    ).lastActiveAgo(lastActiveTimestamp.localizedTimeShort(context));
    return _subtitleMarquee("$lastActive$statusSuffix", style);
  }
  return const SizedBox.shrink();
}

Widget _roomSubtitleWidget(
  BuildContext context,
  ChatController controller,
  TextStyle style,
) {
  final room = controller.room;
  final peer = room.directChatMatrixID;
  if (peer == null) {
    return _subtitleMarquee(_roomSubtitle(context, room), style);
  }
  return PresenceBuilder(
    key: ValueKey((room.client, peer)),
    client: room.client,
    userId: peer,
    builder: (context, presence) =>
        _presenceSubtitle(context, controller, presence, style),
  );
}

class ChatAppBarTitle extends StatelessWidget {
  final ChatController controller;
  const ChatAppBarTitle(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final room = controller.room;
    if (controller.selectedEvents.isNotEmpty) {
      return Text(
        controller.selectedEvents.length.toString(),
        style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
      );
    }
    final centerTitle = AppSettings.enableAppBarCenterTitle.value;

    return InkWell(
      hoverColor: Colors.transparent,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      onTap: () {
        if (controller.thread != null) {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/rooms/${room.id}');
          }
          return;
        }
        if (!controller.isArchived) {
          if (FluffyThemes.isThreeColumnMode(context)) {
            controller.toggleDisplayChatDetailsColumn();
          } else {
            context.go('/rooms/${room.id}/details');
          }
        }
      },
      child: centerTitle
          ? Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Hero(
                      tag: 'content_banner',
                      child: controller.thread == null
                          ? Avatar(
                              mxContent: room.avatar,
                              name: room.vexteraDisplayname(
                                MatrixLocals(L10n.of(context)),
                              ),
                              size: 28,
                            )
                          : Icon(
                              Icons.chat_bubble_outline,
                              color: Colors.grey[200],
                              size: 18,
                            ),
                    ),
                    const SizedBox(width: 8),
                    if (room.allUsersVerified) ...[
                      Icon(
                        Icons.shield,
                        color: theme.colorScheme.primary,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        controller.thread == null
                            ? room.vexteraDisplayname(
                                MatrixLocals(L10n.of(context)),
                              )
                            : '${controller.thread!.rootEvent.senderFromMemoryOrFallback.displayName ?? controller.thread!.rootEvent.senderId}: ${controller.thread!.rootEvent.text}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
                StreamBuilder(
                  stream: room.client.onSyncStatus.stream.rateLimit(
                    const Duration(seconds: 1),
                  ),
                  builder: (context, snapshot) {
                    final status =
                        room.client.onSyncStatus.value ??
                        const SyncStatusUpdate(SyncStatus.waitingForResponse);
                    final hide =
                        FluffyThemes.isColumnMode(context) ||
                        (room.client.onSync.value != null &&
                            status.status != SyncStatus.error &&
                            room.client.prevBatch != null);
                    return AnimatedSize(
                      duration: FluffyThemes.animationDuration,
                      child: hide
                          ? _roomSubtitleWidget(
                              context,
                              controller,
                              Theme.of(
                                context,
                              ).textTheme.bodySmall!.copyWith(fontSize: 11),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox.square(
                                  dimension: 10,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 1,
                                    value: status.progress,
                                    valueColor: status.error != null
                                        ? AlwaysStoppedAnimation<Color>(
                                            Theme.of(context).colorScheme.error,
                                          )
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    status.calcLocalizedString(context),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: status.error != null
                                          ? Theme.of(context).colorScheme.error
                                          : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    );
                  },
                ),
              ],
            )
          : Row(
              children: [
                Hero(
                  tag: 'content_banner',
                  child: controller.thread == null
                      ? Avatar(
                          mxContent: room.avatar,
                          name: room.vexteraDisplayname(
                            MatrixLocals(L10n.of(context)),
                          ),
                          size: 32,
                        )
                      : Icon(
                          Icons.chat_bubble_outline,
                          color: Colors.grey[200],
                          size: 20,
                        ),
                ),
                const SizedBox(width: 12),
                if (room.allUsersVerified) ...[
                  Icon(
                    Icons.shield,
                    color: theme.colorScheme.primary,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        controller.thread == null
                            ? room.vexteraDisplayname(
                                MatrixLocals(L10n.of(context)),
                              )
                            : '${controller.thread!.rootEvent.senderFromMemoryOrFallback.displayName ?? controller.thread!.rootEvent.senderId}: ${controller.thread!.rootEvent.text}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16),
                      ),
                      StreamBuilder(
                        stream: room.client.onSyncStatus.stream,
                        builder: (context, snapshot) {
                          final status =
                              room.client.onSyncStatus.value ??
                              const SyncStatusUpdate(
                                SyncStatus.waitingForResponse,
                              );
                          final hide =
                              FluffyThemes.isColumnMode(context) ||
                              (room.client.onSync.value != null &&
                                  status.status != SyncStatus.error &&
                                  room.client.prevBatch != null);
                          final style = Theme.of(context).textTheme.bodySmall!;
                          return AnimatedSize(
                            duration: FluffyThemes.animationDuration,
                            child: hide
                                ? _roomSubtitleWidget(
                                    context,
                                    controller,
                                    style,
                                  )
                                : Row(
                                    children: [
                                      SizedBox.square(
                                        dimension: 10,
                                        child:
                                            CircularProgressIndicator.adaptive(
                                              strokeWidth: 1,
                                              value: status.progress,
                                              valueColor: status.error != null
                                                  ? AlwaysStoppedAnimation<
                                                      Color
                                                    >(
                                                      Theme.of(
                                                        context,
                                                      ).colorScheme.error,
                                                    )
                                                  : null,
                                            ),
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          status.calcLocalizedString(context),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: status.error != null
                                                ? Theme.of(
                                                    context,
                                                  ).colorScheme.error
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
