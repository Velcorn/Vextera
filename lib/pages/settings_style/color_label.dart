import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/color_value.dart';

String colorName(L10n l10n, Color? color) => switch (color) {
  null => l10n.systemTheme,
  AppConfig.chatColor => l10n.colorVextera,
  Colors.red => l10n.colorRed,
  Colors.pink => l10n.colorPink,
  Colors.purple => l10n.colorPurple,
  Colors.deepPurple => l10n.colorDeepPurple,
  Colors.indigo => l10n.colorIndigo,
  Colors.blue => l10n.colorBlue,
  Colors.lightBlue => l10n.colorLightBlue,
  Colors.cyan => l10n.colorCyan,
  Colors.teal => l10n.colorTeal,
  Colors.green => l10n.colorGreen,
  Colors.lightGreen => l10n.colorLightGreen,
  Colors.lime => l10n.colorLime,
  Colors.yellow => l10n.colorYellow,
  Colors.amber => l10n.colorAmber,
  Colors.orange => l10n.colorOrange,
  Colors.deepOrange => l10n.colorDeepOrange,
  Colors.brown => l10n.colorBrown,
  Colors.blueGrey => l10n.colorBlueGrey,
  _ => '#${color.hexValue.toRadixString(16).toUpperCase()}',
};

class ColorLabel extends StatelessWidget {
  const ColorLabel({required this.message, required this.child, super.key});

  final String message;
  final Widget child;

  static Offset _position(TooltipPositionContext context) {
    final size = context.tooltipSize;
    final origin = context.target - size.center(Offset.zero);
    return Offset(
      origin.dx.clamp(0.0, context.overlaySize.width - size.width).toDouble(),
      origin.dy,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: message,
      positionDelegate: _position,
      constraints: const BoxConstraints(),
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: theme.colorScheme.inverseSurface,
      ),
      textStyle: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onInverseSurface,
      ),
      child: child,
    );
  }
}
