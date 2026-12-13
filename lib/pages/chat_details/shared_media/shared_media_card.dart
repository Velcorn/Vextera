import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_history.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_thumbnail.dart';

class SharedMediaCard extends StatefulWidget {
  final Room room;

  const SharedMediaCard({required this.room, super.key});

  @override
  State<SharedMediaCard> createState() => _SharedMediaCardState();
}

class _SharedMediaCardState extends State<SharedMediaCard> {
  late Future<SharedMediaResults> _results;

  @override
  void initState() {
    super.initState();
    _results = _scan();
  }

  @override
  void didUpdateWidget(covariant SharedMediaCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.room, oldWidget.room)) _results = _scan();
  }

  Future<SharedMediaResults> _scan() async {
    final room = widget.room;
    try {
      // startSearch walks the entire local database before applying its limit.
      final events = await room.client.database.getEventList(
        room,
        limit: sharedMediaPageSize,
      );
      return SharedMediaResults(events.take(sharedMediaPageSize));
    } catch (error, stack) {
      Logs().w('Unable to scan recent shared media', error, stack);
      return SharedMediaResults(const []);
    }
  }

  void _open() => context.push('/rooms/${widget.room.id}/details/media');

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final l10n = L10n.of(context);
    return FutureBuilder(
      key: ObjectKey(_results),
      future: _results,
      builder: (context, snapshot) {
        final results = snapshot.data;
        final media = results?.media ?? const <Event>[];
        final counts = [
          if (media.isNotEmpty) l10n.sharedMediaCount(media.length),
          if (results != null && results.files.isNotEmpty)
            l10n.sharedFileCount(results.files.length),
          if (results != null && results.links.isNotEmpty)
            l10n.sharedLinkCount(results.links.length),
        ];
        final thumbnails = media.take(5).toList();
        return Material(
          clipBehavior: Clip.hardEdge,
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(AppConfig.borderRadius),
          child: Column(
            children: [
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: colors.tertiary,
                  foregroundColor: colors.onTertiary,
                  child: const Icon(Icons.perm_media_outlined),
                ),
                title: Text(l10n.sharedMediaTitle),
                subtitle: counts.isEmpty ? null : Text(counts.join(' · ')),
                trailing: const Icon(Icons.chevron_right_outlined),
                onTap: _open,
              ),
              if (thumbnails.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    children: [
                      for (var index = 0; index < 5; index++) ...[
                        if (index > 0) const SizedBox(width: 6),
                        Expanded(
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: index >= thumbnails.length
                                ? const SizedBox.shrink()
                                : SharedMediaThumbnail(
                                    key: ValueKey(thumbnails[index].eventId),
                                    event: thumbnails[index],
                                    extraCount: index == 4
                                        ? media.length - 5
                                        : 0,
                                    onTap: _open,
                                  ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
