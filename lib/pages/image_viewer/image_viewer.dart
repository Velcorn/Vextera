import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/themes.dart';
import 'package:extera_next/pages/image_viewer/image_viewer_view.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/show_scaffold_dialog.dart';
import 'package:extera_next/widgets/share_scaffold_dialog.dart';
import '../../utils/matrix_sdk_extensions/event_extension.dart';

/// Returns true if the given msgtype can be rendered by the image viewer.
bool _isViewerMediaType(String msgType) =>
    msgType == MessageTypes.Image ||
    msgType == MessageTypes.Sticker ||
    (msgType == MessageTypes.Video && PlatformInfos.supportsVideoPlayer);

class ImageViewer extends StatefulWidget {
  final Event event;
  final Timeline? timeline;
  final List<Event>? mediaEvents;
  final BuildContext outerContext;

  const ImageViewer(
    this.event, {
    required this.outerContext,
    this.timeline,
    this.mediaEvents,
    super.key,
  });

  @override
  ImageViewerController createState() => ImageViewerController();
}

class ImageViewerController extends State<ImageViewer> {
  final FocusNode focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    final events = widget.mediaEvents ?? widget.timeline?.events;
    allEvents = events == null
        ? [widget.event]
        : <Event>[
            for (final event in events.where(
              (event) =>
                  event.eventId == widget.event.eventId ||
                  !event.content.containsKey(
                    'town.robin.msc3725.content_warning',
                  ),
            ))
              if (event.eventId == widget.event.eventId)
                widget.event
              else if (event.messageType == MessageTypes.Gallery) ...[
                for (final item in galleryItems(
                  event,
                ).asMap().entries.toList().reversed)
                  if (_isViewerMediaType(
                    galleryItemtypeToMsgtype(
                      item.value.tryGet<String>('itemtype') ?? 'm.file',
                    ),
                  ))
                    galleryItemEvent(event, item.value, item.key),
              ] else if (_isViewerMediaType(event.messageType))
                event,
          ].reversed.toList();
    _index = allEvents.indexWhere(
      (event) => event.eventId == widget.event.eventId,
    );
    if (_index < 0) {
      allEvents.insert(0, widget.event);
      _index = 0;
    }
    pageController = PageController(initialPage: _index);
  }

  late final PageController pageController;

  late final List<Event> allEvents;

  void onKeyEvent(KeyEvent event) {
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        if (canGoBack) prevImage();
        break;
      case LogicalKeyboardKey.arrowDown:
        if (canGoNext) nextImage();
        break;
    }
  }

  void prevImage() {
    pageController.previousPage(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
    );
  }

  void nextImage() {
    pageController.nextPage(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
    );
  }

  late int _index;

  void onPageChanged(int index) => setState(() => _index = index);

  Event get currentEvent => allEvents[_index];

  bool get canGoNext => _index < allEvents.length - 1;

  bool get canGoBack => _index > 0;

  /// Forward this image to another room.
  void forwardAction() => showScaffoldDialog(
    context: context,
    builder: (context) =>
        ShareScaffoldDialog(items: [ContentShareItem(currentEvent.content)]),
  );

  /// Save this file with a system call.
  void saveFileAction(BuildContext context) => currentEvent.saveFile(context);

  /// Save this file with a system call.
  void shareFileAction(BuildContext context) => currentEvent.shareFile(context);

  static const maxScaleFactor = 1.5;

  /// Go back if user swiped it away
  void onInteractionEnds(ScaleEndDetails endDetails) {
    if (PlatformInfos.usesTouchscreen == false) {
      if (endDetails.velocity.pixelsPerSecond.dy >
          MediaQuery.sizeOf(context).height * maxScaleFactor) {
        Navigator.of(context, rootNavigator: false).pop();
      }
    }
  }

  @override
  void dispose() {
    focusNode.dispose();
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ImageViewerView(this);
}
