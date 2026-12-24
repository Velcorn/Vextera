import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/utils/launcher_icon.dart';

class AppBarLogo extends StatelessWidget {
  const AppBarLogo({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: LauncherIcon.minimal,
    builder: (context, minimal, _) => Image.asset(
      minimal ? 'assets/logo_transparent.png' : 'assets/logo.png',
      fit: BoxFit.contain,
      color: minimal ? Theme.of(context).colorScheme.onSurface : null,
      width: 32,
      height: 32,
      filterQuality: FilterQuality.medium,
      cacheWidth: (32 * MediaQuery.devicePixelRatioOf(context)).round(),
      semanticLabel: AppConfig.applicationName,
    ),
  );
}
