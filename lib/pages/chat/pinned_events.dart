import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat_app_bar_list_tile.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/widgets/adaptive_dialogs/show_modal_action_popup.dart';

class PinnedEvents extends StatelessWidget {
  final List<Event> events;
  final ValueChanged<String> onScroll;
  final ValueChanged<String>? onUnpin;

  const PinnedEvents({
    required this.events,
    required this.onScroll,
    this.onUnpin,
    super.key,
  });

  String _label(BuildContext context, Event event) =>
      event.calcLocalizedBodyFallback(
        MatrixLocals(L10n.of(context)),
        withSenderNamePrefix: true,
        hideReply: true,
      );

  Future<void> _displayPinnedEventsDialog(BuildContext context) async {
    final eventId = events.length == 1
        ? events.single.eventId
        : await showModalActionPopup<String>(
            context: context,
            title: L10n.of(context).pin,
            cancelLabel: L10n.of(context).cancel,
            actions: events
                .map(
                  (event) => AdaptiveModalAction(
                    value: event.eventId,
                    icon: const Icon(Icons.push_pin_outlined),
                    label: _label(context, event),
                  ),
                )
                .toList(),
          );

    if (context.mounted && eventId != null) onScroll(eventId);
  }

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) return const SizedBox.shrink();
    final event = events.last;
    final unpin = onUnpin;
    return ChatAppBarListTile(
      title: _label(context, event),
      leading: IconButton(
        splashRadius: 18,
        iconSize: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        icon: const Icon(Icons.push_pin),
        tooltip: L10n.of(context).unpin,
        onPressed: unpin == null ? null : () => unpin(event.eventId),
      ),
      onTap: () => _displayPinnedEventsDialog(context),
    );
  }
}
