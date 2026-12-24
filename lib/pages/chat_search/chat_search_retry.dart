import 'package:material_ui/material_ui.dart';

import 'package:extera_next/generated/l10n/l10n.dart';

class SearchRetry extends StatelessWidget {
  final VoidCallback onRetry;
  const SearchRetry({required this.onRetry, super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.error_outline),
        label: Text(
          '${L10n.of(context).oopsSomethingWentWrong} · ${L10n.of(context).retry}',
        ),
      ),
    );
  }
}
