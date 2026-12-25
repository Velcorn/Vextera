import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/dracula_theme.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/widgets/theme_builder.dart';

class DraculaCircle extends StatelessWidget {
  const DraculaCircle({required this.selected, super.key});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = draculaColorScheme(brightness: Theme.of(context).brightness);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Tooltip(
        message: L10n.of(context).draculaTheme,
        child: Material(
          color: scheme.primary,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => ThemeController.of(context).setDracula(true),
            child: Icon(
              selected ? Icons.check : Icons.circle,
              size: selected ? 16 : 10,
              color: selected ? scheme.onPrimary : scheme.secondary,
            ),
          ),
        ),
      ),
    );
  }
}
