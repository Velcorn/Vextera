import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/unread_bubble.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';

bool _isRecentRoom(Room room) =>
    room.membership == Membership.join &&
    !room.isSpace &&
    !room.isLowPriority &&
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
    showDragHandle: true,
    requestFocus: false,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => _QuickSwitcherSheet(rooms: rooms.take(5)),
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

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _onPointerDown,
    onPointerMove: _onPointerMove,
    onPointerUp: _onPointerEnd,
    onPointerCancel: _onPointerEnd,
    child: widget.child,
  );
}

class _QuickSwitcherSheet extends StatelessWidget {
  const _QuickSwitcherSheet({required this.rooms});

  final Iterable<Room> rooms;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final locals = MatrixLocals(l10n);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Text(
              l10n.quickSwitcherRecent,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final room in rooms)
                Expanded(
                  child: _QuickSwitcherItem(
                    room: room,
                    name: room.getLocalizedDisplayname(locals),
                  ),
                ),
            ],
          ),
        ],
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
      if (fits || fontSize <= minimum) {
        painter.dispose();
        return Text(
          label,
          semanticsLabel: name,
          maxLines: fits ? 1 : 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: candidate,
        );
      }
      fontSize = (fontSize - 0.5).clamp(minimum, size);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final avatarRadius = BorderRadius.circular(room.isDirectChat ? 28 : 14);
    final muted = room.pushRuleState != PushRuleState.notify;
    return InkWell(
      onTap: () => Navigator.of(context).pop(room),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Avatar(
                  mxContent: room.avatar,
                  client: room.client,
                  name: name,
                  size: 56,
                  borderRadius: avatarRadius,
                  shapeBorder: room.isDirectChat
                      ? const CircleBorder()
                      : RoundedRectangleBorder(borderRadius: avatarRadius),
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
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(builder: _buildLabel),
          ],
        ),
      ),
    );
  }
}
