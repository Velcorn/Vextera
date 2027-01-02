import 'package:flutter/services.dart';

import 'package:collection/collection.dart';
import 'package:emojis/emoji.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/pages/download_manager/download_manager.dart';
import 'package:extera_next/utils/adaptive_bottom_sheet.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/poll_events.dart';
import 'package:extera_next/utils/room_status_extension.dart';
import 'package:extera_next/utils/url_launcher.dart';
import 'package:extera_next/widgets/emoji_picker.dart';
import 'package:extera_next/widgets/list_divider.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/mxc_image.dart';

class MessageContextMenu extends StatefulWidget {
  final ChatController controller;
  final Event event;

  const MessageContextMenu({
    required this.controller,
    required this.event,
    super.key,
  });

  @override
  State<MessageContextMenu> createState() => _MessageContextMenuState();
}

class _MessageContextMenuState extends State<MessageContextMenu> {
  ChatController get controller => widget.controller;
  Event get event => widget.event;
  Room get room => controller.room;
  Timeline? get timeline => controller.timeline;

  Widget _buildMenuItem({
    required Event event,
    required String label,
    required IconData icon,
    Color? color,
    required void Function() onPressed,
  }) {
    return ListTile(
      onTap: onPressed,
      visualDensity: .compact,
      iconColor: color,
      leading: Icon(icon),
      title: Text(label),
    );
    // return InkWell(
    //   onTap: onPressed,
    //   child: Padding(
    //     padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    //     child: Row(
    //       children: [
    //         Icon(icon, size: 20, color: color),
    //         const SizedBox(width: 12),
    //         Expanded(child: Text(label)),
    //       ],
    //     ),
    //   ),
    // );
  }

  bool isDownloading = false;
  bool downloadSuccess = false;
  bool downloadError = false;
  double downloadProgress = 0.0;

  DownloadEventSubscription? _downloadSubscription;

  void subscribe() {
    final dlm = DownloadManager.of(context);

    _downloadSubscription = dlm.onEventFor(
      widget.event.attachmentMxcUrl.toString(),
      (event) {
        if (!mounted) return;

        switch (event) {
          case DownloadStartEvent():
            setState(() {
              downloadProgress = 0.0;
              downloadError = false;
              downloadSuccess = false;
              isDownloading = true;
            });
          case DownloadProgressEvent(:final progress):
            setState(() {
              isDownloading = true;
              downloadProgress = progress;
            });
          case DownloadEndEvent(:final success, :final error):
            setState(() {
              isDownloading = false;
              downloadError = !success && error != null;
              downloadSuccess = success;
            });
        }
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _loadAllEmojis();
    subscribe();
  }

  late List<Emoji> allEmojis;

  void _loadAllEmojis() {
    allEmojis = Emoji.all();
  }

  @override
  void dispose() {
    super.dispose();
    _downloadSubscription?.cancel();
    _downloadSubscription = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_emojisLoaded) {
      _loadEmojis();
      _emojisLoaded = true;
    }
  }

  bool _emojisLoaded = false;

  void _loadEmojis() {
    final client = Matrix.of(context).client;

    imagePacks = controller.room.getImagePacks(ImagePackUsage.emoticon);
    recentEmojisAll = client.recentEmojis.entries
        .sortedByCompare((element) => element.value, (a, b) => b - a)
        .map((entry) => entry.key)
        .toList();
    recentEmojis = recentEmojisAll.take(5).toList();
  }

  Map<String, ImagePackContent> imagePacks = {};
  List<String> recentEmojisAll = [];
  List<String> recentEmojis = [];

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final clients = Matrix.of(context).currentBundle;
    final theme = Theme.of(context);
    final borderRadius = BorderRadius.circular(AppConfig.borderRadius);

    final receipts = room
        .getReceipts(timeline!, eventId: event.eventId)
        .where((receipt) => receipt.user.id != client.userID!);

    final sentReactions = <String>{};
    sentReactions.addAll(
      event
          .aggregatedEvents(timeline!, RelationshipTypes.reaction)
          .where(
            (event) =>
                event.senderId == event.room.client.userID &&
                event.type == 'm.reaction',
          )
          .map(
            (event) => event.content
                .tryGetMap<String, Object?>('m.relates_to')
                ?.tryGet<String>('key'),
          )
          .whereType<String>(),
    );

    final content = event.content;

    return Material(
      elevation: 8.0,
      borderRadius: BorderRadius.circular(12),
      color: PlatformInfos.isMobile ? null : Colors.transparent,
      clipBehavior: Clip.antiAlias, // Ensures ink splashes don't bleed
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: 200,
          maxWidth: PlatformInfos.isMobile ? double.infinity : 280,
          maxHeight: PlatformInfos.isMobile ? 580 : double.infinity,
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (event.status == EventStatus.error)
                    RepaintBoundary(
                      child: Material(
                        color: theme.colorScheme.surfaceContainerHigh,
                        clipBehavior: Clip.hardEdge,
                        borderRadius: borderRadius,
                        child: Column(
                          children: [
                            _buildMenuItem(
                              event: event,
                              icon: Icons.send_outlined,
                              label: L10n.of(context).tryToSendAgain,
                              onPressed: () {
                                if (!PlatformInfos.isMobile) {
                                  controller.closeMessageMenu();
                                }
                                controller.sendAgainAction(event: event);
                              },
                            ),
                            _buildMenuItem(
                              event: event,
                              icon: Icons.cancel_outlined,
                              label: L10n.of(context).cancel,
                              color: Colors.red,
                              onPressed: () {
                                if (!PlatformInfos.isMobile) {
                                  controller.closeMessageMenu();
                                }
                                event.cancelSend();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (event.status == EventStatus.sent ||
                      event.status == EventStatus.synced) ...[
                    if (room.canSendEvent(EventTypes.Reaction) &&
                        !event.redacted)
                      Padding(
                        padding: const EdgeInsets.only(top: 4.0),
                        child: RepaintBoundary(
                          child: Material(
                            color: theme.colorScheme.surfaceContainerHigh,
                            clipBehavior: Clip.hardEdge,
                            borderRadius: borderRadius,
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                ...recentEmojis.map(
                                  (emoji) => IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: Center(
                                      child: Opacity(
                                        opacity: sentReactions.contains(emoji)
                                            ? 0.33
                                            : 1,
                                        child: emoji.startsWith("mxc://")
                                            ? MxcImage(
                                                uri: Uri.parse(emoji),
                                                width: 32,
                                                height: 32,
                                              )
                                            : Text(
                                                emoji,
                                                style: const TextStyle(
                                                  fontSize: 20,
                                                ),
                                                textAlign: TextAlign.center,
                                              ),
                                      ),
                                    ),
                                    onPressed: sentReactions.contains(emoji)
                                        ? null
                                        : () {
                                            controller.closeMessageMenu();
                                            event.room.sendReaction(
                                              event.eventId,
                                              emoji,
                                            );
                                          },
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_reaction_outlined),
                                  tooltip: L10n.of(context).customReaction,
                                  onPressed: () async {
                                    if (!PlatformInfos.isMobile) {
                                      controller.closeMessageMenu();
                                    }
                                    final emoji = await showAdaptiveBottomSheet<String>(
                                      context: context,
                                      builder: (context) => Scaffold(
                                        appBar: AppBar(
                                          title: Text(
                                            L10n.of(context).customReaction,
                                          ),
                                          leading: CloseButton(
                                            onPressed: () =>
                                                Navigator.of(context).pop(null),
                                          ),
                                        ),
                                        body: SizedBox(
                                          height: double.infinity,
                                          child: MatrixEmojiPicker(
                                            onEmojiSelected: (_, emoji) =>
                                                Navigator.of(context).pop(
                                                  emoji.customData ??
                                                      emoji.standardEmoji!.char,
                                                ),
                                            onBackspacePressed: () {},
                                            recentEmojis: recentEmojisAll.map((
                                              recent,
                                            ) {
                                              // MXC custom emoji
                                              if (recent.startsWith('mxc://')) {
                                                for (final entry
                                                    in imagePacks.entries) {
                                                  for (final imgEntry
                                                      in entry
                                                          .value
                                                          .images
                                                          .entries) {
                                                    final url = imgEntry
                                                        .value
                                                        .url
                                                        .toString();
                                                    if (url == recent) {
                                                      return PickerEmoji.custom(
                                                        name: imgEntry.key,
                                                        customData: url,
                                                        categoryId: entry.key,
                                                      );
                                                    }
                                                  }
                                                }

                                                // fallback: keep the MXC url as custom data
                                                return PickerEmoji.custom(
                                                  name: recent,
                                                  customData: recent,
                                                  categoryId: null,
                                                );
                                              }

                                              // Try to find a matching standard Emoji by char, name or shortName
                                              Emoji? found;
                                              try {
                                                found = allEmojis.firstWhere(
                                                  (e) =>
                                                      e.char == recent ||
                                                      e.name == recent ||
                                                      e.shortName == recent,
                                                );
                                              } catch (_) {
                                                found = null;
                                              }

                                              if (found != null) {
                                                return PickerEmoji.standard(
                                                  found,
                                                );
                                              }

                                              // fallback: treat as custom string
                                              return PickerEmoji.custom(
                                                name: recent,
                                                customData: recent,
                                                categoryId: null,
                                              );
                                            }).toList(),
                                            customCategories: imagePacks.entries
                                                .map(
                                                  (entry) => CustomCategory(
                                                    id: entry.key,
                                                    name: entry
                                                        .value
                                                        .pack
                                                        .displayName!,
                                                    icon: MxcImage(
                                                      uri: entry
                                                          .value
                                                          .images
                                                          .values
                                                          .first
                                                          .url,
                                                      width: 32,
                                                      height: 32,
                                                    ),
                                                    emojis: entry.value.images
                                                        .map((name, content) {
                                                          return MapEntry(
                                                            name,
                                                            content.url
                                                                .toString(),
                                                          );
                                                        }),
                                                  ),
                                                )
                                                .toList(),
                                            customEmojiBuilder:
                                                (context, name, size) {
                                                  return MxcImage(
                                                    uri: Uri.parse(name),
                                                    width: 32,
                                                    height: 32,
                                                  );
                                                },
                                          ),
                                        ),
                                      ),
                                    );
                                    if (emoji == null) {
                                      return;
                                    }
                                    if (sentReactions.contains(emoji)) {
                                      return;
                                    }
                                    controller.closeMessageMenu();
                                    room.client.addRecentEmoji(emoji);
                                    await event.room.sendReaction(
                                      event.eventId,
                                      emoji,
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    RepaintBoundary(
                      child: Material(
                        color: theme.colorScheme.surfaceContainerHigh,
                        clipBehavior: Clip.hardEdge,
                        borderRadius: borderRadius,
                        child: Column(
                          children: [
                            if (receipts.isNotEmpty) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.done_all,
                                label: L10n.of(context).nViews(receipts.length),
                                onPressed: () {
                                  if (!PlatformInfos.isMobile) {
                                    controller.closeMessageMenu();
                                  }
                                  controller.showReadReceipts(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (event.hasAggregatedEvents(
                              controller.timeline!,
                              RelationshipTypes.edit,
                            )) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.edit_outlined,
                                label: L10n.of(context).nEdits(
                                  event
                                      .aggregatedEvents(
                                        controller.timeline!,
                                        RelationshipTypes.edit,
                                      )
                                      .length,
                                ),
                                onPressed: () {
                                  if (!PlatformInfos.isMobile) {
                                    controller.closeMessageMenu();
                                  }
                                  controller.showEdits(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (room.canSendDefaultMessages &&
                                !event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.reply_outlined,
                                label: L10n.of(context).reply,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.replyAction(event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (room.canSendDefaultMessages &&
                                !event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.chat_bubble_outline,
                                label: L10n.of(context).discuss,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.discussAction(
                                    threadRootEvent: event,
                                  );
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (content.containsKey('external_url') &&
                                !event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.open_in_new,
                                label: L10n.of(context).openMessageSource,
                                onPressed: () {
                                  UrlLauncher(
                                    context,
                                    content.tryGet<String>('external_url'),
                                  ).launchUrl();
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (room.canSendDefaultMessages &&
                                event.senderId == client.userID! &&
                                event.type == EventTypes.Message &&
                                !event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.edit_outlined,
                                label: L10n.of(context).edit,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.editSelectedEventAction(
                                    event: event,
                                  );
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (PollEvents.isPollStart(event.type)) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.info_outline,
                                label: L10n.of(context).pollResults,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.showPollResults(event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (PollEvents.isPollStart(event.type) &&
                                event.senderId ==
                                    Matrix.of(context).client.userID)
                              _buildMenuItem(
                                event: event,
                                icon: Icons.check,
                                label: L10n.of(context).endPoll,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.endPollAction(event: event);
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    RepaintBoundary(
                      child: Material(
                        color: theme.colorScheme.surfaceContainerHigh,
                        clipBehavior: Clip.hardEdge,
                        borderRadius: borderRadius,
                        child: Column(
                          children: [
                            if ([
                              MessageTypes.File,
                              MessageTypes.Audio,
                              MessageTypes.Image,
                              MessageTypes.Video,
                            ].contains(event.messageType)) ...[
                              _DownloadProgressTile(
                                event: event,
                                onDownloadPressed: () {
                                  controller.closeMessageMenu();
                                  if (event.canDownloadInBackground) {
                                    event.downloadInBackground(context);
                                  } else {
                                    event.saveFile(context);
                                  }
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (!event.redacted &&
                                event.type == EventTypes.Message) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.forward_outlined,
                                label: L10n.of(context).forward,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.forwardEventsAction(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (!event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.copy_outlined,
                                label: L10n.of(context).copy,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  Clipboard.setData(
                                    ClipboardData(
                                      text: event
                                          .getDisplayEvent(timeline!)
                                          .calcLocalizedBody(
                                            MatrixLocals(L10n.of(context)),
                                          ),
                                    ),
                                  );
                                },
                              ),
                              const ListDivider(),
                            ],
                            _buildMenuItem(
                              event: event,
                              icon: Icons.link,
                              label: L10n.of(context).copyLink,
                              onPressed: () {
                                controller.closeMessageMenu();
                                controller.copyLinkAction(event: event);
                              },
                            ),
                            const ListDivider(),
                            if (!event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.check_circle_outline,
                                label: L10n.of(context).select,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.onMultiSelect(event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (!room.encrypted &&
                                AppSettings.messageTranslation.value &&
                                !event.redacted &&
                                event.type == EventTypes.Message) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.translate,
                                label: L10n.of(context).translate,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.translateEventAction(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.redo,
                                label: L10n.of(context).recoverMessage,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.recoverEventAction(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            if (room.canChangeStateEvent(
                                  EventTypes.RoomPinnedEvents,
                                ) &&
                                !event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.push_pin_outlined,
                                label:
                                    room.pinnedEventIds.contains(event.eventId)
                                    ? L10n.of(context).unpin
                                    : L10n.of(context).pin,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.pinEvent(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            _buildMenuItem(
                              event: event,
                              icon: Icons.info_outline,
                              label: L10n.of(context).messageInfo,
                              onPressed: () {
                                controller.closeMessageMenu();
                                controller.showEventInfo(event);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    RepaintBoundary(
                      child: Material(
                        color: theme.colorScheme.surfaceContainerHigh,
                        clipBehavior: Clip.hardEdge,
                        borderRadius: borderRadius,
                        child: Column(
                          children: [
                            if ((event.canRedact ||
                                    (clients!.any(
                                      (cl) => event.senderId == cl!.userID,
                                    ))) &&
                                !event.redacted) ...[
                              _buildMenuItem(
                                event: event,
                                icon: Icons.delete_outlined,
                                color: Colors.red,
                                label: L10n.of(context).delete,
                                onPressed: () {
                                  controller.closeMessageMenu();
                                  controller.redactEventsAction(event: event);
                                },
                              ),
                              const ListDivider(),
                            ],
                            _buildMenuItem(
                              event: event,
                              icon: Icons.report_outlined,
                              color: Colors.red,
                              label: L10n.of(context).reportMessage,
                              onPressed: () {
                                controller.closeMessageMenu();
                                controller.reportEventAction(event: event);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadProgressTile extends StatefulWidget {
  final Event event;
  final VoidCallback onDownloadPressed;
  const _DownloadProgressTile({
    required this.event,
    required this.onDownloadPressed,
  });

  @override
  State<_DownloadProgressTile> createState() => _DownloadProgressTileState();
}

class _DownloadProgressTileState extends State<_DownloadProgressTile> {
  bool isDownloading = false;
  bool downloadSuccess = false;
  bool downloadError = false;
  double downloadProgress = 0.0;
  DownloadEventSubscription? _sub;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= DownloadManager.of(context).onEventFor(
      widget.event.attachmentMxcUrl.toString(),
      (event) {
        if (!mounted) return;
        switch (event) {
          case DownloadStartEvent():
            setState(() {
              downloadProgress = 0.0;
              downloadError = false;
              downloadSuccess = false;
              isDownloading = true;
            });
          case DownloadProgressEvent(:final progress):
            setState(() {
              isDownloading = true;
              downloadProgress = progress;
            });
          case DownloadEndEvent(:final success, :final error):
            setState(() {
              isDownloading = false;
              downloadError = !success && error != null;
              downloadSuccess = success;
            });
        }
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (isDownloading) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            downloadSuccess
                ? const Icon(Icons.download_done_outlined, size: 20)
                : downloadError
                ? const Icon(Icons.error_outline, size: 20)
                : CircularProgressIndicator.adaptive(
                    value: downloadProgress / 100,
                  ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                downloadSuccess
                    ? L10n.of(context).downloadSuccess
                    : downloadError
                    ? L10n.of(context).downloadFailed
                    : widget.event.content.tryGet<String>('filename') ??
                          widget.event.body,
              ),
            ),
          ],
        ),
      );
    }
    return ListTile(
      onTap: widget.onDownloadPressed,
      visualDensity: VisualDensity.compact,
      leading: const Icon(Icons.download_outlined),
      title: Text(L10n.of(context).downloadFile),
    );
  }
}
