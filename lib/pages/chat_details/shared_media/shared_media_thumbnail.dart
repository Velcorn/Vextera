import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/pages/chat_details/shared_media/shared_media_history.dart';
import 'package:extera_next/widgets/mxc_image.dart';

class SharedMediaThumbnail extends StatelessWidget {
  final Event event;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final int extraCount;

  const SharedMediaThumbnail({
    required this.event,
    this.onTap,
    this.onLongPress,
    this.extraCount = 0,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final video = event.messageType == MessageTypes.Video;
    final duration = video ? sharedMediaDuration(event) : null;
    final colors = Theme.of(context).colorScheme;
    final warned = event.content.containsKey(
      'town.robin.msc3725.content_warning',
    );
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: Icon(
          warned
              ? Icons.visibility_off_outlined
              : video
              ? Icons.videocam_outlined
              : Icons.image_outlined,
          color: colors.onSurfaceVariant,
        ),
      ),
    );

    return Material(
      clipBehavior: Clip.hardEdge,
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!warned &&
              (event.hasThumbnail || (!video && event.hasAttachment)))
            MxcImage(
              event: event,
              width: 128,
              height: 128,
              fit: BoxFit.cover,
              isThumbnail: true,
              placeholder: (_) => placeholder,
            )
          else
            placeholder,
          if (video && !warned && extraCount == 0) ...[
            const Center(
              child: CircleAvatar(
                radius: 13,
                backgroundColor: Colors.black54,
                child: Icon(Icons.play_arrow, size: 18, color: Colors.white),
              ),
            ),
            if (duration != null)
              Positioned(
                right: 3,
                bottom: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Text(
                      duration,
                      style: const TextStyle(fontSize: 10, color: Colors.white),
                    ),
                  ),
                ),
              ),
          ],
          if (extraCount > 0)
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Text(
                  '+$extraCount',
                  style: Theme.of(
                    context,
                  ).textTheme.labelLarge?.copyWith(color: Colors.white),
                ),
              ),
            ),
          if (onTap != null || onLongPress != null)
            Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, onLongPress: onLongPress),
            ),
        ],
      ),
    );
  }
}
