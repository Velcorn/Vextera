import 'package:material_ui/material_ui.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/events/read_receipt_style.dart';

class GroupReceiptTile extends StatelessWidget {
  final GroupReceiptAvatars selected;
  final ValueChanged<GroupReceiptAvatars> onChanged;

  const GroupReceiptTile({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final labels = {
      GroupReceiptAvatars.all: l10n.groupReceiptAll,
      GroupReceiptAvatars.latest: l10n.groupReceiptLatest,
      GroupReceiptAvatars.hidden: l10n.groupReceiptHidden,
    };
    return ListTile(
      title: Text(l10n.groupReceiptAvatars),
      subtitle: Text(labels[selected]!),
      onTap: () async {
        final choice = await showDialog<GroupReceiptAvatars>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(l10n.groupReceiptAvatars),
            children: [
              for (final entry in labels.entries)
                ListTile(
                  title: Text(entry.value),
                  selected: selected == entry.key,
                  trailing: selected == entry.key
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(context, entry.key),
                ),
            ],
          ),
        );
        if (context.mounted && choice != null && choice != selected) {
          onChanged(choice);
        }
      },
    );
  }
}
