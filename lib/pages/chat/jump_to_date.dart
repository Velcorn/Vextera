import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:extera_next/widgets/future_loading_dialog.dart';

String? _firstTarget(Room room, Iterable<MatrixEvent> events) {
  for (final raw in events) {
    final event = Event.fromMatrixEvent(raw, room);
    if (!event.isState &&
        event.relationshipType != RelationshipTypes.thread &&
        event.isVisibleInGui) {
      return event.eventId;
    }
  }
  return null;
}

Future<String?> _walk(Room room, Direction direction, {String? from}) async {
  for (var page = 0; page < 20; page++) {
    final response = await room.client.getRoomEvents(
      room.id,
      direction,
      from: from,
      limit: 100,
    );
    final id = _firstTarget(room, response.chunk);
    if (id != null) return id;
    if (response.end == null || response.end == from) break;
    from = response.end;
  }
  return null;
}

Future<String?> findFirstEventId(Room room) => _walk(room, Direction.f);

Future<String?> findEventIdAtTimestamp(Room room, DateTime timestamp) async {
  for (final direction in [Direction.f, Direction.b]) {
    final String eventId;
    try {
      final hit = await room.client.getEventByTimestamp(
        room.id,
        timestamp.millisecondsSinceEpoch,
        direction,
      );
      eventId = hit.eventId;
    } on MatrixException catch (error) {
      if (error.errcode == 'M_NOT_FOUND') continue;
      rethrow;
    }

    final context = await room.client.getEventContext(
      room.id,
      EventId(eventId),
      limit: 1,
    );
    final forward = direction == Direction.f;
    final id = _firstTarget(room, [
      ?context.event,
      if (forward) ...?context.eventsAfter else ...?context.eventsBefore,
    ]);
    if (id != null) return id;

    final from = forward ? context.end : context.start;
    if (from == null) continue;
    final target = await _walk(room, direction, from: from);
    if (target != null) return target;
  }
  return null;
}

enum _JumpAction { beginning, pick }

Future<void> showJumpToDate(
  BuildContext context,
  ChatController controller,
) async {
  if (controller.timeline == null) return;
  final room = controller.room;
  final l10n = L10n.of(context);
  final action = await showModalActionPopup<_JumpAction>(
    context: context,
    title: l10n.jumpToDate,
    actions: [
      AdaptiveModalAction(
        label: l10n.beginningOfChat,
        value: _JumpAction.beginning,
      ),
      AdaptiveModalAction(label: l10n.pickADate, value: _JumpAction.pick),
    ],
  );
  if (!context.mounted ||
      !controller.mounted ||
      controller.timeline == null ||
      action == null) {
    return;
  }

  final DateTime? timestamp;
  if (action == _JumpAction.pick) {
    final today = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      initialDate: today,
      lastDate: today,
    );
    if (!context.mounted ||
        !controller.mounted ||
        controller.timeline == null ||
        date == null) {
      return;
    }
    final time = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 0, minute: 0),
    );
    if (!context.mounted ||
        !controller.mounted ||
        controller.timeline == null ||
        time == null) {
      return;
    }
    timestamp = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
  } else {
    timestamp = null;
  }

  var message = l10n.nothingFound;
  final result = await showFutureLoadingDialog<String?>(
    context: context,
    future: () async {
      try {
        return timestamp == null
            ? await findFirstEventId(room)
            : await findEventIdAtTimestamp(room, timestamp);
      } on MatrixException catch (error) {
        if (error.errcode != 'M_UNRECOGNIZED') rethrow;
        message = l10n.jumpToDateNotSupported;
        return null;
      }
    },
  );
  if (!context.mounted ||
      !controller.mounted ||
      controller.timeline == null ||
      result.isError) {
    return;
  }
  final id = result.asValue?.value;
  if (id == null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  await controller.scrollToEventId(id, null);
}
