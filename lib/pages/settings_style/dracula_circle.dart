import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/dracula_theme.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/widgets/theme_builder.dart';

import 'color_label.dart';

class DraculaCircle extends StatelessWidget {
  const DraculaCircle({required this.selected, super.key});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = draculaColorScheme(brightness: theme.brightness);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: ColorLabel(
        message: L10n.of(context).draculaTheme,
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            type: MaterialType.transparency,
            shape: CircleBorder(
              side: BorderSide(
                color: theme.colorScheme.onSurfaceVariant,
                width: 1.5,
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => ThemeController.of(context).setDracula(true),
              child: Padding(
                padding: const EdgeInsets.all(3.5),
                child: Ink(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: SweepGradient(
                      colors: [
                        scheme.primary,
                        scheme.primary,
                        scheme.secondary,
                        scheme.secondary,
                        scheme.tertiary,
                        scheme.tertiary,
                      ],
                      stops: const [0, 1 / 3, 1 / 3, 2 / 3, 2 / 3, 1],
                    ),
                  ),
                  child: selected
                      ? Center(
                          child: Icon(
                            Icons.check,
                            size: 16,
                            color: scheme.onPrimary,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
