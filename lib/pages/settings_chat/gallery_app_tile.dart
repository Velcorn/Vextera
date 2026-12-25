import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/gallery_picker.dart';

class GalleryAppTile extends StatefulWidget {
  const GalleryAppTile({super.key});

  @override
  State<GalleryAppTile> createState() => _GalleryAppTileState();
}

class _GalleryAppTileState extends State<GalleryAppTile> {
  late Future<List<GalleryApp>> _apps = listGalleryApps();

  Future<void> _choose() async {
    final apps = listGalleryApps();
    setState(() {
      _apps = apps;
    });
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => FutureBuilder<List<GalleryApp>>(
        future: apps,
        builder: (context, snapshot) {
          final l10n = L10n.of(context);
          return SimpleDialog(
            title: Text(l10n.galleryApp),
            children: [
              _option(context, 'auto', l10n.galleryAppAuto),
              _option(context, 'system', l10n.galleryAppSystem),
              for (final app in snapshot.data ?? const <GalleryApp>[])
                _option(
                  context,
                  app.package,
                  app.label,
                  icon: Image.memory(app.icon, width: 32, height: 32),
                ),
            ],
          );
        },
      ),
    );
    if (choice == null) return;
    await AppSettings.galleryApp.setItem(choice);
    if (mounted) setState(() {});
  }

  Widget _option(
    BuildContext context,
    String value,
    String label, {
    Widget? icon,
  }) {
    return ListTile(
      leading: icon,
      title: Text(label),
      trailing: AppSettings.galleryApp.value == value
          ? const Icon(Icons.check)
          : null,
      onTap: () => Navigator.of(context).pop(value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final choice = AppSettings.galleryApp.value;
    return FutureBuilder<List<GalleryApp>>(
      future: _apps,
      builder: (context, snapshot) {
        final labels = {
          'auto': l10n.galleryAppAuto,
          'system': l10n.galleryAppSystem,
          for (final app in snapshot.data ?? const <GalleryApp>[])
            app.package: app.label,
        };
        return ListTile(
          title: Text(l10n.galleryApp),
          subtitle: Text(labels[choice] ?? choice),
          onTap: _choose,
        );
      },
    );
  }
}
