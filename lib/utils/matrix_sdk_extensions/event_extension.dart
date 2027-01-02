import 'dart:developer';

import 'package:flutter/foundation.dart';

import 'package:async/async.dart' as async;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';

import 'package:extera_next/pages/download_manager/download_manager.dart';
import 'package:extera_next/utils/size_string.dart';
import 'package:extera_next/widgets/future_loading_dialog.dart';
import 'matrix_file_extension.dart';

List<Map<String, dynamic>> galleryItems(Event event) {
  final itemtypes = event.content['itemtypes'];
  if (itemtypes is! List) return const [];
  return itemtypes
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}

String galleryItemtypeToMsgtype(String itemtype) => switch (itemtype) {
  'm.image' => MessageTypes.Image,
  'm.video' => MessageTypes.Video,
  'm.audio' => MessageTypes.Audio,
  'm.file' => MessageTypes.File,
  _ => MessageTypes.File,
};

/// Synthesizes a pseudo [Event] for a single MSC4274 gallery item so that
/// normal media rendering widgets can be reused for gallery items.
Event galleryItemEvent(Event parent, Map<String, dynamic> item, int index) =>
    Event(
      content: {
        ...item,
        'msgtype': galleryItemtypeToMsgtype(
          item.tryGet<String>('itemtype') ?? 'm.file',
        ),
      },
      type: EventTypes.Message,
      eventId: EventId('${parent.eventId}:gallery:$index'),
      senderId: parent.senderId,
      originServerTs: parent.originServerTs,
      room: parent.room,
    );

extension LocalizedBody on Event {
  Future<async.Result<MatrixFile?>> _getFile(BuildContext context) =>
      showFutureLoadingDialog(
        context: context,
        future: downloadAndDecryptAttachment,
      );

  void saveFile(BuildContext context) async {
    final matrixFile = await _getFile(context);

    if (context.mounted) matrixFile.result?.save(context);
  }

  String getLink() {
    return "https://matrix.to/#/${room.canonicalAlias != '' ? room.canonicalAlias : roomId}/$eventId";
  }

  void downloadInBackground(BuildContext context) async {
    if (canDownloadInBackground) {
      final dmc = DownloadManager.of(context);
      final filename = content.tryGet<String>('filename') ?? body;
      final mimeExt = extensionFromMime(attachmentMimetype);
      final ext = content.containsKey('filename') && filename.contains('.')
          ? '.${filename.split('.').last}'
          : mimeExt == null
          ? ''
          : '.$mimeExt';
      final filenameNoExt =
          content.containsKey('filename') && filename.contains('.')
          ? filename.substring(0, filename.lastIndexOf('.'))
          : filename;
      final downloadFileName =
          "${filenameNoExt}_${roomId!.substring(1, 5)}_${eventId.substring(1, 5)}$ext"
              .replaceAll('/', '-')
              .replaceAll('\\', '-');

      dmc.download(context, downloadFileName, attachmentMxcUrl.toString());
    } else {
      throw Exception(
        "Cannot download in background $hasAttachment ${room.encrypted}",
      );
    }
  }

  void shareFile(BuildContext context) async {
    final matrixFile = await _getFile(context);
    inspect(matrixFile);

    matrixFile.result?.share(context);
  }

  bool get canDownloadInBackground => hasAttachment && !room.encrypted;

  bool get isAttachmentSmallEnough =>
      infoMap['size'] is int &&
      infoMap['size'] as int < room.client.database.maxFileSize;

  bool get isThumbnailSmallEnough =>
      thumbnailInfoMap['size'] is int &&
      thumbnailInfoMap['size'] as int < room.client.database.maxFileSize;

  bool get showThumbnail =>
      [
        MessageTypes.Image,
        MessageTypes.Sticker,
        MessageTypes.Video,
      ].contains(messageType) &&
      (kIsWeb ||
          isAttachmentSmallEnough ||
          isThumbnailSmallEnough ||
          (content['url'] is String));

  String? get sizeString => content
      .tryGetMap<String, dynamic>('info')
      ?.tryGet<int>('size')
      ?.sizeString;
}
