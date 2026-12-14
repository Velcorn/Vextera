import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

class MessageGestures extends StatelessWidget {
  final bool enableSelection;
  final bool selectionMode;
  final ValueChanged<Offset> onSelect;
  final VoidCallback onTap;
  final Widget child;

  const MessageGestures({
    super.key,
    required this.enableSelection,
    required this.selectionMode,
    required this.onSelect,
    required this.onTap,
    required this.child,
  });

  void _select(Offset position) {
    HapticFeedback.heavyImpact();
    onSelect(position);
  }

  @override
  Widget build(BuildContext context) {
    final gestures = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: selectionMode ? null : onTap,
      onTapUp: selectionMode
          ? (details) => _select(details.globalPosition)
          : null,
      onSecondaryTapUp: (details) => onSelect(details.globalPosition),
      onLongPressStart: selectionMode || enableSelection
          ? null
          : (details) => _select(details.globalPosition),
      child: child,
    );

    // Keep the tap recognizer inside the selection area so it wins clicks
    // while mouse drags still reach Flutter's text selection recognizer.
    return enableSelection ? SelectionArea(child: gestures) : gestures;
  }
}
