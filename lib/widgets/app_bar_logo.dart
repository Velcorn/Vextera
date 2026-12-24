import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/app_config.dart';

class AppBarLogo extends StatelessWidget {
  const AppBarLogo({super.key});

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logo.png',
    width: 32,
    height: 32,
    filterQuality: FilterQuality.medium,
    cacheWidth: (32 * MediaQuery.devicePixelRatioOf(context)).round(),
    semanticLabel: AppConfig.applicationName,
  );
}
