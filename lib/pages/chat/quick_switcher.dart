import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/unread_bubble.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/local_room_name_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/utils/room_status_extension.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/overflow_marquee.dart';

const _roomsPerRow = 4;
const _maxRooms = 8;

bool _isRecentRoom(Room room) =>
    room.membership == Membership.join &&
    !room.isSpace &&
    !room.isLowPriority &&
    room.pushRuleState == PushRuleState.notify &&
    filterSoftIgnoredRooms(room);

List<Room> _recentByOwnActivity(MatrixState matrix, List<Room> rooms) {
  final recent = [
    for (final room in rooms)
      if (matrix.ownRoomActivity.lastActivity(room) case final activity?)
        (room: room, activity: activity),
  ]..sort((a, b) => b.activity.compareTo(a.activity));
  return [for (final entry in recent) entry.room];
}

List<Room> _recentByLatestEvent(List<Room> rooms) => rooms
  ..sort(
    (a, b) => b.latestEventReceivedTime.compareTo(a.latestEventReceivedTime),
  );

Future<void> showQuickSwitcher(
  BuildContext context, {
  required Room current,
}) async {
  final matrix = Matrix.of(context);
  final candidates = [
    for (final client in matrix.chatListClients)
      for (final room in client.rooms)
        if ((room.client != current.client || room.id != current.id) &&
            _isRecentRoom(room))
          room,
  ];
  final rooms = AppSettings.quickSwitcherOwnActivityOnly.value
      ? _recentByOwnActivity(matrix, candidates)
      : _recentByLatestEvent(candidates);
  if (rooms.isEmpty) return;

  final selected = await showModalBottomSheet<Room>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: false,
    isScrollControlled: true,
    requestFocus: false,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) =>
        _QuickSwitcherSheet(rooms: rooms.take(_maxRooms).toList()),
  );
  if (!context.mounted || selected == null || !selected.client.isLogged()) {
    return;
  }
  final room = selected.client.getRoomById(selected.id);
  if (room == null || !_isRecentRoom(room)) return;
  if (matrix.client != room.client) matrix.setActiveClient(room.client);
  context.go('/rooms/${Uri.encodeComponent(room.id)}');
}

class QuickSwitcherSwipe extends StatefulWidget {
  const QuickSwitcherSwipe({
    super.key,
    required this.room,
    required this.child,
  });

  final Room room;
  final Widget child;

  static bool isAvailable(BuildContext context) =>
      !kIsWeb &&
      Theme.of(context).platform == TargetPlatform.android &&
      !FluffyThemes.isColumnMode(context);

  @override
  State<QuickSwitcherSwipe> createState() => _QuickSwitcherSwipeState();
}

class _QuickSwitcherSwipeState extends State<QuickSwitcherSwipe> {
  int? _pointer;
  Offset? _start;
  bool _isOpen = false;

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null || _isOpen) return;
    _pointer = event.pointer;
    _start = event.position;
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _start = null;
  }

  Future<void> _onPointerMove(PointerMoveEvent event) async {
    final start = _start;
    if (event.pointer != _pointer || start == null || _isOpen) return;

    final offset = event.position - start;
    final upward = -offset.dy;
    if (upward < 48 || upward <= 1.5 * offset.dx.abs()) return;

    _start = null;
    _isOpen = true;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      HapticFeedback.selectionClick();
      await showQuickSwitcher(context, current: widget.room);
    } finally {
      _isOpen = false;
    }
  }

  bool _onScrollStart(ScrollStartNotification notification) {
    // A scrollable draft claims the drag, even when already at its end.
    if (notification.metrics.axis == Axis.vertical) _start = null;
    return false;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _onPointerDown,
    onPointerMove: _onPointerMove,
    onPointerUp: _onPointerEnd,
    onPointerCancel: _onPointerEnd,
    child: NotificationListener<ScrollStartNotification>(
      onNotification: _onScrollStart,
      child: widget.child,
    ),
  );
}

class _QuickSwitcherSheet extends StatefulWidget {
  const _QuickSwitcherSheet({required this.rooms});

  final List<Room> rooms;

  @override
  State<_QuickSwitcherSheet> createState() => _QuickSwitcherSheetState();
}

class _QuickSwitcherSheetState extends State<_QuickSwitcherSheet> {
  bool _expanded = false;
  int? _pointer;
  Offset? _start;

  bool get _canExpand => widget.rooms.length > _roomsPerRow;

  void _toggle() => setState(() => _expanded = !_expanded);

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null || _expanded || !_canExpand) return;
    _pointer = event.pointer;
    _start = event.position;
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _start = null;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final start = _start;
    if (event.pointer != _pointer || start == null || _expanded) return;
    final offset = event.position - start;
    final upward = -offset.dy;
    if (upward < 24 || upward <= 1.5 * offset.dx.abs()) return;

    _start = null;
    HapticFeedback.selectionClick();
    _toggle();
  }

  Widget _buildRow(
    MatrixLocals locals,
    Iterable<Room> rooms, {
    bool pad = false,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final room in rooms)
        Expanded(
          child: _QuickSwitcherItem(
            room: room,
            name: room.vexteraDisplayname(locals),
          ),
        ),
      if (pad)
        for (var i = rooms.length; i < _roomsPerRow; i++)
          const Expanded(child: SizedBox.shrink()),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final locals = MatrixLocals(l10n);
    final color = theme.colorScheme.onSurfaceVariant;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: _canExpand ? l10n.quickSwitcherRecent : null,
              expanded: _canExpand ? _expanded : null,
              button: _canExpand,
              child: InkWell(
                key: const ValueKey('quick-switcher-handle'),
                onTap: _canExpand ? _toggle : null,
                child: SizedBox(
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 32,
                      height: 4,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
              child: Text(
                l10n.quickSwitcherRecent,
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
            ),
            AnimatedSize(
              duration: FluffyThemes.animationDuration,
              curve: FluffyThemes.animationCurve,
              alignment: Alignment.topCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildRow(locals, widget.rooms.take(_roomsPerRow)),
                  if (_expanded) ...[
                    const SizedBox(height: 8),
                    _buildRow(
                      locals,
                      widget.rooms.skip(_roomsPerRow),
                      pad: true,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSwitcherItem extends StatelessWidget {
  const _QuickSwitcherItem({required this.room, required this.name});

  final Room room;
  final String name;

  Widget _buildLabel(BuildContext context, BoxConstraints constraints) {
    final label = name.trim();
    final style = Theme.of(context).textTheme.labelMedium!;
    final size = style.fontSize!;
    final minimum = (size * 0.8).clamp(10.0, double.infinity);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
      ellipsis: '…',
    );
    var fontSize = size;
    while (true) {
      final candidate = style.copyWith(fontSize: fontSize);
      painter.text = TextSpan(text: label, style: candidate);
      painter.layout(maxWidth: constraints.maxWidth);
      final fits = !painter.didExceedMaxLines;
      if (fits) {
        painter.dispose();
        return Text(
          label,
          semanticsLabel: name,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: candidate,
        );
      }
      if (fontSize <= minimum) {
        final height = painter.height;
        painter.dispose();
        return Semantics(
          label: name,
          excludeSemantics: true,
          child: OverflowMarquee(
            text: label,
            height: height,
            style: candidate.copyWith(
              fontSize: MediaQuery.textScalerOf(context).scale(fontSize),
            ),
          ),
        );
      }
      fontSize = (fontSize - 0.5).clamp(minimum, size);
    }
  }

  bool _includesRoom(SyncUpdate sync) =>
      sync.rooms?.join?.containsKey(room.id) ?? false;

  Widget _buildAvatar(
    BuildContext context,
    AsyncSnapshot<SyncUpdate> snapshot,
  ) {
    final typingUsers = room.typingUsers.where(
      (user) => user.id != room.client.userID && _isVisible(user),
    );
    final colors = Theme.of(context).colorScheme;
    final muted = room.pushRuleState != PushRuleState.notify;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Avatar(
          mxContent: room.avatar,
          client: room.client,
          name: name,
          size: 56,
          shapeBorder: const CircleBorder(),
        ),
        PositionedDirectional(
          top: -2,
          end: -4,
          child: UnreadBubble(
            room: room,
            backgroundColor: muted ? colors.outline : colors.error,
            foregroundColor: muted ? colors.surface : colors.onError,
          ),
        ),
        if (typingUsers.isNotEmpty)
          Positioned(
            bottom: -6,
            left: 0,
            right: 0,
            child: Center(
              child: Semantics(
                label: room.getLocalizedTypingText(context),
                child: const _QuickSwitcherTypingPill(),
              ),
            ),
          ),
      ],
    );
  }

  bool _isVisible(User user) =>
      !room.client.ignoredUsers.contains(user.id) &&
      !room.client.shouldHideSoftIgnoredUser(user.id);

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).pop(room),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
        child: Column(
          children: [
            StreamBuilder<SyncUpdate>(
              stream: room.client.onSync.stream.where(_includesRoom),
              builder: _buildAvatar,
            ),
            const SizedBox(height: 6),
            LayoutBuilder(builder: _buildLabel),
          ],
        ),
      ),
    );
  }
}

class _QuickSwitcherTypingPill extends StatefulWidget {
  const _QuickSwitcherTypingPill();

  @override
  State<_QuickSwitcherTypingPill> createState() =>
      _QuickSwitcherTypingPillState();
}

class _QuickSwitcherTypingPillState extends State<_QuickSwitcherTypingPill> {
  late final Timer _timer;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 300), _advance);
  }

  void _advance(Timer timer) {
    setState(() => _tick = timer.tick % 4);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.surfaceContainerLow, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          for (var i = 1; i <= 3; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 450),
              curve: FluffyThemes.animationCurve,
              width: 4,
              height: _tick == i ? 8 : 4,
              decoration: BoxDecoration(
                color: colors.secondary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}
