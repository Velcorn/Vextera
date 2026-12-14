import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/pages/chat/events/room_creation_state_event.dart';
import 'package:extera_next/pages/chat/events/thread_preview.dart';
import 'package:extera_next/pages/chat/swipe_to_reply.dart';
import 'package:extera_next/utils/date_time_extension.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/poll_events.dart';
import 'package:extera_next/utils/privacy_options.dart';
import 'package:extera_next/utils/string_color.dart';
import 'package:extera_next/utils/url_launcher.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/member_actions_popup_menu_button.dart';
import '../../../config/app_config.dart';
import '../../../utils/matrix_sdk_extensions/event_forwarded.dart';
import 'message_content.dart';
import 'message_gestures.dart';
import 'message_reactions.dart';
import 'read_receipt_avatars.dart';
import 'read_receipt_style.dart';
import 'reply_content.dart';
import 'state_message.dart';

// import 'package:extera_next/pages/chat/events/file_sending_indicator.dart';

class MessageModern extends StatefulWidget {
  final Event event;
  final Event? nextEvent;
  final Event? previousEvent;
  final bool displayReadMarker;
  final void Function(Event, Offset?) onSelect;
  final void Function(Event) onInfoTab;
  final void Function(String, String?) scrollToEventId;
  final void Function(Event) onSwipe;
  final void Function() onMention;
  final bool longPressSelect;
  final bool selected;
  final Timeline timeline;
  final bool highlightMarker;
  final bool animateIn;
  final bool wallpaperMode;
  final ScrollController? scrollController;
  final ChatController? chatController;
  final List<Color> colors;
  final bool gradient;
  final bool singleSelected;
  final bool selectable;
  final Thread? thread;
  final bool hasBeenRead;
  final bool? exampleMessage;

  const MessageModern(
    this.event, {
    this.nextEvent,
    this.previousEvent,
    this.displayReadMarker = false,
    this.longPressSelect = false,
    this.gradient = false,
    this.singleSelected = false,
    this.hasBeenRead = false,
    this.exampleMessage = false,
    this.selectable = true,
    this.thread,
    required this.onSelect,
    required this.onInfoTab,
    required this.scrollToEventId,
    required this.onSwipe,
    this.selected = false,
    required this.timeline,
    this.highlightMarker = false,
    this.animateIn = false,
    this.wallpaperMode = false,
    required this.onMention,
    this.scrollController,
    this.chatController,
    required this.colors,
    super.key,
  });

  @override
  State<MessageModern> createState() => _MessageModernState();
}

class _MessageModernState extends State<MessageModern> {
  static const _groupableEventTypes = {
    EventTypes.Message,
    EventTypes.Sticker,
    EventTypes.Encrypted,
    PollEvents.pollStart,
    PollEvents.pollStartUnstable,
  };

  static const _renderableEventTypes = {
    EventTypes.Message,
    EventTypes.Sticker,
    EventTypes.Encrypted,
    EventTypes.CallInvite,
    PollEvents.pollStart,
    PollEvents.pollStartUnstable,
  };

  // static const double _statusRowReservedWidth = 68.0;

  Offset _tapPosition = Offset.zero;

  DateTime? _lastTapTime;

  late Future<User?> _senderUserFuture;
  Future<Event?>? _replyEventFuture;

  Event? _placeholderReplyEvent;

  bool loadMedia = false;
  bool showHiddenMedia = false;

  String? get contentWarning {
    final contentWarning = widget.event.content.tryGet<Map<String, dynamic>>(
      'town.robin.msc3725.content_warning',
    );
    if (contentWarning == null) return null;
    return contentWarning.tryGet<String>('type');
  }

  @override
  void initState() {
    super.initState();
    loadMedia = shouldAutoLoadMedia(
      widget.event.room.client,
      widget.event.room.id,
    );
    _initFutures();
  }

  @override
  void didUpdateWidget(MessageModern oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.event != widget.event) {
      _initFutures();
    }
  }

  void _initFutures() {
    _senderUserFuture = fetchSenderUser();
    _initReplyFuture();
  }

  Future<User?> fetchSenderUser() async {
    final client = widget.event.room.client;
    if (widget.event.senderId != client.userID) {
      return await widget.event.fetchSenderUser();
    }
    final cachedProfile = await client.getUserProfile(client.userID!);
    return User(
      client.userID!,
      room: widget.event.room,
      avatarUrl: cachedProfile.avatarUrl?.toString(),
      displayName: cachedProfile.displayname,
    );
  }

  void _initReplyFuture() {
    final inReplyToEventId = widget.event.inReplyToEventId(
      includingFallback: false,
    );
    if (inReplyToEventId == null) {
      _replyEventFuture = null;
      _placeholderReplyEvent = null;
      return;
    }
    _replyEventFuture = widget.event.getReplyEvent(widget.timeline);
    _placeholderReplyEvent = Event(
      eventId: inReplyToEventId,
      content: {'msgtype': 'm.text', 'body': '...'},
      senderId: widget.event.senderId,
      type: EventTypes.Message,
      room: widget.event.room,
      status: EventStatus.error,
      originServerTs: widget.event.originServerTs,
    );
  }

  void _scrollToEvent(Event event, Event? scrolledFrom) {
    if (event.status == EventStatus.error) return; // didn't load yet
    widget.scrollToEventId(event.eventId, scrolledFrom?.eventId);
  }

  void _handleQuickActionTap() {
    final now = DateTime.now();
    if (_lastTapTime != null &&
        now.difference(_lastTapTime!).inMilliseconds < 400) {
      _lastTapTime = null;
      widget.chatController?.performQuickAction(widget.event);
    } else {
      _lastTapTime = now;
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final timeline = widget.timeline;
    final theme = Theme.of(context);

    if (!_renderableEventTypes.contains(event.type)) {
      if (event.type.startsWith('m.call.')) {
        return const SizedBox.shrink();
      }
      if (event.type == EventTypes.RoomCreate) {
        return RoomCreationStateEvent(event: event);
      }
      return StateMessage(
        event,
        selected: widget.selected,
        controller: widget.chatController,
      );
    }

    if (event.type == EventTypes.Message &&
        event.messageType == EventTypes.KeyVerificationRequest) {
      return StateMessage(
        event,
        selected: widget.selected,
        controller: widget.chatController,
      );
    }

    final client = Matrix.of(context).client;
    final ownMessage = event.senderId == client.userID;
    // final hasBeenRead = widget.hasBeenRead;

    final readReceipts = currentReadReceiptStyle == ReadReceiptStyle.avatars
        ? ReadReceiptAvatars.receiptsFor(event)
        : const <Receipt>[];
    final showReadReceipts = readReceipts.isNotEmpty;

    final displayTime =
        (event.type == EventTypes.RoomCreate ||
            widget.nextEvent == null ||
            !event.originServerTs.sameEnvironment(
              widget.nextEvent!.originServerTs,
            )) &&
        widget.exampleMessage != true;
    final nextEventSameSender =
        widget.nextEvent != null &&
        _groupableEventTypes.contains(widget.nextEvent!.type) &&
        widget.nextEvent!.senderId == event.senderId &&
        !displayTime;

    final previousEventSameSender =
        widget.previousEvent != null &&
        _groupableEventTypes.contains(widget.previousEvent!.type) &&
        widget.previousEvent!.senderId == event.senderId &&
        widget.previousEvent!.originServerTs.sameEnvironment(
          event.originServerTs,
        );

    final displayEvent = event.getDisplayEvent(timeline);

    final forwarded = displayEvent.forwarded;

    final showReactionsRow = event.hasAggregatedEvents(
      timeline,
      RelationshipTypes.reaction,
    );

    // Widget buildStatusRow({required Color color}) => Row(
    //   mainAxisSize: MainAxisSize.min,
    //   crossAxisAlignment: .end,
    //   mainAxisAlignment: .end,
    //   children: [
    //     if (event.hasAggregatedEvents(timeline, RelationshipTypes.edit))
    //       Padding(
    //         padding: const EdgeInsets.only(left: 3.0),
    //         child: Icon(Icons.edit_outlined, color: color, size: 12),
    //       ),
    //     if (ownMessage)
    //       Padding(
    //         padding: const EdgeInsets.only(left: 3.0),
    //         child: event.fileSendingStatus != null
    //             ? FileSendingStatusIndicator(
    //                 event.fileSendingStatus!,
    //                 color: color,
    //                 size: 13,
    //               )
    //             : Icon(
    //                 event.status == EventStatus.sending
    //                     ? Icons.watch_later_outlined
    //                     : event.status == EventStatus.error
    //                     ? Icons.error_outline
    //                     : hasBeenRead
    //                     ? Icons.done_all
    //                     : Icons.check,
    //                 color: color,
    //                 size: 13,
    //               ),
    //       ),
    //     Text(
    //       event.originServerTs.localizedMessageTime(context),
    //       style: TextStyle(color: color, fontSize: 11, height: 1.0),
    //     ),
    //   ],
    // );

    // final statusColor = theme.colorScheme.onSurfaceVariant;
    // final messageStatusRow = buildStatusRow(color: statusColor);

    Widget? forwardedHeader;
    if (forwarded != null) {
      final forwardedSenderId = forwarded.sender;
      final forwardedSenderName = forwardedSenderId == null
          ? null
          : event.room
                    .getState('m.room.member', forwardedSenderId)
                    ?.content
                    .tryGet<String>('displayname') ??
                forwardedSenderId;
      final forwardedLink = forwarded.permalink;
      forwardedHeader = Padding(
        padding: const .only(bottom: 2, left: 0, right: 0),
        child: GestureDetector(
          onTap: forwardedLink == null
              ? null
              : () => UrlLauncher(context, forwardedLink).launchUrl(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.reply_outlined,
                size: 14,
                color: theme.colorScheme.secondary,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  forwardedSenderName == null
                      ? L10n.of(context).forwardedMessage
                      : L10n.of(context).forwardedFrom(forwardedSenderName),
                  style: TextStyle(
                    fontSize: 12 * AppSettings.fontSizeFactor.value,
                    color: theme.colorScheme.secondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final row = FutureBuilder<User?>(
      future: _senderUserFuture,
      builder: (context, snapshot) {
        final user = snapshot.data ?? event.senderFromMemoryOrFallback;
        final displayname = user.calcDisplayname();
        return Stack(
          children: [
            Positioned.fill(
              child: Material(
                color: widget.selected || widget.highlightMarker
                    ? theme.colorScheme.secondaryContainer.withAlpha(128)
                    : Colors.transparent,
                child: InkWell(
                  onTapDown: (details) => _tapPosition = details.globalPosition,
                  onSecondaryTapDown: (details) =>
                      _tapPosition = details.globalPosition,
                  onTap: () => _handleQuickActionTap(),
                  onLongPress: () {
                    if (PlatformInfos.isMobile) {
                      widget.onSelect(event, _tapPosition);
                    }
                  },
                  onSecondaryTap: () => widget.onSelect(event, _tapPosition),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.only(
                top: nextEventSameSender ? 1.0 : 8.0,
                bottom: previousEventSameSender ? 1.0 : 8.0,
                left: 8.0,
                right: 8.0,
              ),
              child: Row(
                crossAxisAlignment: .start,
                mainAxisAlignment: .start,
                children: [
                  if (widget.longPressSelect)
                    SizedBox(
                      height: 36,
                      width: 36,
                      child: Checkbox.adaptive(
                        value: widget.selected,
                        shape: const CircleBorder(),
                        onChanged: (_) => widget.onSelect(event, null),
                      ),
                    )
                  else if (event.status == EventStatus.error ||
                      event.fileSendingStatus != null)
                    SizedBox(
                      width: 36,
                      child: Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: event.status == EventStatus.error
                              ? const Icon(Icons.error, color: Colors.red)
                              : const CircularProgressIndicator.adaptive(
                                  strokeWidth: 1,
                                ),
                        ),
                      ),
                    )
                  else if (nextEventSameSender)
                    const SizedBox(width: 36)
                  else
                    Avatar(
                      mxContent: user.avatarUrl,
                      name: displayname,
                      size: 36,
                      onTap: () {
                        if (widget.exampleMessage != true) {
                          showMemberActionsPopupMenu(
                            context: context,
                            user: user,
                            onMention: widget.onMention,
                          );
                        }
                      },
                      presenceUserId: user.stateKey,
                      presenceBackgroundColor: widget.wallpaperMode
                          ? Colors.transparent
                          : null,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: .start,
                          mainAxisSize: .min,
                          children: [
                            if (!nextEventSameSender) ...[
                              Row(
                                mainAxisSize: .min,
                                spacing: 8,
                                children: [
                                  Text(
                                    displayname,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color:
                                          (theme.brightness == Brightness.light
                                          ? displayname.colorScheme.primary
                                          : displayname
                                                .colorScheme
                                                .primaryContainer),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    event.originServerTs.localizedMessageTime(
                                      context,
                                    ),
                                    style: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontSize: 11,
                                      height: 1.0,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                            ],
                            MessageGestures(
                              enableSelection:
                                  widget.selectable && !PlatformInfos.isMobile,
                              selectionMode: widget.longPressSelect,
                              onSelect: (position) =>
                                  widget.onSelect(event, position),
                              onTap: _handleQuickActionTap,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  if (_replyEventFuture != null)
                                    FutureBuilder<Event?>(
                                      future: _replyEventFuture,
                                      builder:
                                          (BuildContext context, snapshot) {
                                            final replyEvent =
                                                snapshot.data ??
                                                _placeholderReplyEvent!;
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 4,
                                              ),
                                              child: Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        AppConfig.borderRadius -
                                                            10,
                                                      ),
                                                  onTap: () => _scrollToEvent(
                                                    replyEvent,
                                                    event,
                                                  ),
                                                  child: AbsorbPointer(
                                                    child: ReplyContent(
                                                      replyEvent,
                                                      noBubble: true,
                                                      ownMessage: ownMessage,
                                                      timeline: timeline,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                    ),
                                  ?forwardedHeader,
                                  MessageContent(
                                    forwarded == null
                                        ? displayEvent
                                        : displayEvent.forwardedContentEvent,
                                    textColor: theme.colorScheme.onSurface,
                                    linkColor: theme.colorScheme.primary,
                                    onInfoTab: widget.onInfoTab,
                                    timeline: timeline,
                                    loadMedia:
                                        loadMedia &&
                                        (showHiddenMedia ||
                                            contentWarning == null),
                                    showHiddenMedia:
                                        showHiddenMedia ||
                                        contentWarning == null,
                                    onLoadMedia: contentWarning != null
                                        ? () {
                                            setState(() {
                                              if (!showHiddenMedia) {
                                                showHiddenMedia = true;
                                              } else if (!loadMedia) {
                                                loadMedia = true;
                                              }
                                            });
                                          }
                                        : () {
                                            setState(() {
                                              loadMedia = true;
                                            });
                                          },
                                    onRevealHiddenMedia: () {
                                      setState(() {
                                        if (!showHiddenMedia) {
                                          showHiddenMedia = true;
                                        } else if (!loadMedia) {
                                          loadMedia = true;
                                        }
                                      });
                                    },
                                    contentWarning: contentWarning,
                                    layout: .modern,
                                    borderRadius: BorderRadius.zero,
                                    selectable:
                                        widget.selectable &&
                                        PlatformInfos.isMobile,
                                    nextEventSameSender: nextEventSameSender,
                                    previousEventSameSender:
                                        previousEventSameSender,
                                  ),
                                ],
                              ),
                            ),
                            if (widget.thread != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: ThreadPreview(
                                  event: widget.event,
                                  room: widget.event.room,
                                  thread: widget.thread!,
                                ),
                              ),
                          ],
                        ),
                        // Positioned(
                        //   right: 0,
                        //   bottom: 0,
                        //   child: messageStatusRow,
                        // ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );

    Widget container;
    if (showReactionsRow ||
        displayTime ||
        widget.selected ||
        widget.displayReadMarker ||
        showReadReceipts) {
      container = Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        children: <Widget>[
          if (displayTime || widget.selected)
            Padding(
              padding: displayTime
                  ? const EdgeInsets.symmetric(vertical: 8.0)
                  : EdgeInsets.zero,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4.0),
                  child: Material(
                    borderRadius: BorderRadius.circular(
                      AppConfig.borderRadius * 2,
                    ),
                    color: theme.colorScheme.surface.withAlpha(128),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8.0,
                        vertical: 2.0,
                      ),
                      child: Text(
                        event.originServerTs.localizedTime(context),
                        style: TextStyle(
                          fontSize: 12 * AppSettings.fontSizeFactor.value,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          row,
          if (showReadReceipts) ReadReceiptAvatars(readReceipts),
          if (showReactionsRow)
            Padding(
              padding: const .only(bottom: 4.0, left: 52.0, right: 12.0),
              child: MessageReactions(
                event,
                timeline,
                chatController: widget.chatController,
              ),
            ),
          if (widget.displayReadMarker)
            Row(
              children: [
                Expanded(
                  child: Divider(
                    color: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 16.0,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      AppConfig.borderRadius / 3,
                    ),
                    color: theme.colorScheme.surface.withAlpha(128),
                  ),
                  child: Text(
                    L10n.of(context).newMessages,
                    style: TextStyle(
                      fontSize: 12 * AppSettings.fontSizeFactor.value,
                    ),
                  ),
                ),
                Expanded(
                  child: Divider(
                    color: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
        ],
      );
    } else {
      container = row;
    }

    return _AnimateIn(
      animateIn: widget.animateIn,
      halfOpacity: event.status == EventStatus.sending ? true : false,
      child: SwipeToReply(
        key: ValueKey(event.eventId),
        rightToLeft: AppSettings.swipeRightToLeftToReply.value,
        onReply: () => widget.onSwipe(event),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(
              maxWidth: FluffyThemes.columnWidth * 2.5,
            ),
            child: container,
          ),
        ),
      ),
    );
  }
}

class _AnimateIn extends StatefulWidget {
  final bool animateIn;
  final bool halfOpacity;
  final Widget child;
  const _AnimateIn({
    required this.animateIn,
    required this.halfOpacity,
    required this.child,
  });

  @override
  State<_AnimateIn> createState() => __AnimateInState();
}

class __AnimateInState extends State<_AnimateIn> {
  bool _animationFinished = false;
  bool _animationScheduled = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.animateIn) {
      return widget.halfOpacity
          ? Opacity(opacity: 0.5, child: widget.child)
          : widget.child;
    }
    if (!_animationFinished && !_animationScheduled) {
      _animationScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _animationFinished = true;
        });
      });
    }
    return AnimatedOpacity(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      opacity: _animationFinished ? (widget.halfOpacity ? 0.5 : 1) : 0,
      child: AnimatedSize(
        duration: FluffyThemes.animationDuration,
        curve: FluffyThemes.animationCurve,
        alignment: Alignment.topCenter,
        child: _animationFinished ? widget.child : const SizedBox.shrink(),
      ),
    );
  }
}
