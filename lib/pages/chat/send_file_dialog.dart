import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/markdown.dart';
import 'package:mime/mime.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/send_file_tiles.dart';
import 'package:extera_next/utils/clean_exif.dart';
import 'package:extera_next/utils/file_selector.dart';
import 'package:extera_next/utils/foreground_task_manager.dart';
import 'package:extera_next/utils/gallery_picker.dart';
import 'package:extera_next/utils/loading_snackbar_extension.dart';
import 'package:extera_next/utils/localized_exception_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:extera_next/utils/ogg_opus_voice.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/size_string.dart';
import 'package:extera_next/widgets/adaptive_dialogs/dialog_text_field.dart';
import 'package:extera_next/widgets/adaptive_dialogs/image_editor_dialog.dart';
import 'package:extera_next/widgets/matrix.dart';
import '../../utils/resize_video.dart';

// ignore: implementation_imports
// ignore: depend_on_referenced_packages

class SendFileDialog extends StatefulWidget {
  final Room room;
  final Thread? thread;
  final List<XFile> files;
  final bool addMoreMedia;
  final BuildContext outerContext;
  final Event? replyEvent;
  final void Function()? onClearReply;

  const SendFileDialog({
    required this.room,
    required this.thread,
    required this.files,
    required this.outerContext,
    this.addMoreMedia = false,
    this.onClearReply,
    this.replyEvent,
    super.key,
  });

  @override
  SendFileDialogState createState() => SendFileDialogState();
}

class SendFileDialogState extends State<SendFileDialog> {
  late final _files = List<XFile>.of(widget.files);
  late Future<String> _combinedSize = _calcCombinedFileSize();
  bool get _showMessage =>
      _files.length == 1 || AppSettings.useExperimentalGalleries.value;

  Future<List<XFile>> pickFiles() =>
      widget.addMoreMedia ? selectMedia(context) : selectFiles(context);

  Future<void> _addMore() async {
    final added = await pickFiles();
    if (!mounted || isSending || added.isEmpty) return;
    setState(() {
      _files.addAll(added);
      _combinedSize = _calcCombinedFileSize();
      voiceDefault = _calcVoiceDefault();
    });
  }

  void _remove(int index) {
    if (_files.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _files.removeAt(index);
      _combinedSize = _calcCombinedFileSize();
      voiceDefault = _calcVoiceDefault();
    });
  }

  bool compress = true;
  bool isSending = false;
  String? contentWarning;
  bool? sendAsVoice;

  /// Per-file Ogg Opus detection, cached for the lifetime of the dialog.
  final _oggOpusCache = Map<XFile, Future<bool>>.identity();

  /// Voice messages default to on when every audio attachment is an actual
  /// Ogg Opus recording, and to off for any other audio.
  late Future<bool> voiceDefault = _calcVoiceDefault();

  Future<bool> _isOggOpus(XFile file) =>
      _oggOpusCache.putIfAbsent(file, () async {
        try {
          // 512 bytes always contain the first page of a conformant Ogg Opus
          // stream; the whole file is not loaded just to detect the format.
          return isOggOpus(await readPrefix(file, 512));
        } catch (e) {
          Logs().w('Unable to inspect audio attachment', e);
          return false;
        }
      });

  Future<bool> _calcVoiceDefault() async {
    final audio = _files.where((file) => fileCategory(file) == 'audio');
    if (audio.isEmpty) return false;
    return (await Future.wait(audio.map(_isOggOpus))).every((value) => value);
  }

  /// Images smaller than 20kb don't need compression.
  static const int minSizeToCompress = 20 * 1000;

  final TextEditingController _labelTextController = TextEditingController();

  /// Images are shrunk after the size checks in this dialog. The SDK checks
  /// the size of the shrunk image again before uploading it.
  bool _willShrinkImage(String? mimeType) =>
      compress && mimeType != null && mimeType.startsWith('image');

  Future<void> _send() async {
    if (isSending) return;
    if (!_showMessage) {
      _labelTextController.clear();
      contentWarning = null;
    }
    final label = _labelTextController.text.trim();
    // The upload outlives the dialog state.
    final widget = this.widget;
    final outerContext = widget.outerContext;
    if (!outerContext.mounted) return;
    var uploadStarted = false;
    final scaffoldMessenger = ScaffoldMessenger.of(outerContext);
    final l10n = L10n.of(context);
    final convertLinebreaks = Matrix.of(
      context,
    ).client.convertLinebreaksInFormatting;

    try {
      setState(() {
        isSending = true;
      });
      final clientConfig = await widget.room.client.getConfig();
      final maxUploadSize = clientConfig.mUploadSize ?? 100 * 1000 * 1000;

      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
      if (outerContext.mounted) {
        uploadStarted = await ForegroundTaskManager.startFileUpload(
          outerContext,
        );
      }

      final useGalleries =
          AppSettings.useExperimentalGalleries.value && _files.length > 1;

      // Resolved once so every audio attachment and the rate limit retry send
      // the same voice message content.
      final voiceEnabled = !useGalleries && (sendAsVoice ?? await voiceDefault);

      if (useGalleries) {
        await _sendGallery(
          widget,
          label,
          scaffoldMessenger,
          l10n,
          maxUploadSize,
          convertLinebreaks,
        );
      } else {
        for (final xfile in _files) {
          final MatrixFile file;
          MatrixImageFile? thumbnail;
          final length = await xfile.length();
          final mimeType =
              xfile.mimeType ??
              lookupMimeType(xfile.path) ??
              fallbackAudioMimeType(xfile);
          final name = xfile.name.isNotEmpty
              ? xfile.name
              : "file.${mimeType!.split('/').last}";

          // If file is a video, shrink it!
          if (PlatformInfos.isMobile &&
              mimeType != null &&
              mimeType.startsWith('video') &&
              length > minSizeToCompress &&
              compress) {
            if (scaffoldMessenger.mounted) {
              scaffoldMessenger.showLoadingSnackBar(l10n.compressVideo);
            }
            file = await xfile.resizeVideo();
          } else if (mimeType != null &&
              mimeType.startsWith('image') &&
              AppSettings.cleanExif.value) {
            if (length > maxUploadSize && !_willShrinkImage(mimeType)) {
              throw FileTooBigMatrixException(length, maxUploadSize);
            }

            // Else we just create a MatrixFile
            file = MatrixFile(
              bytes: Uint8List.fromList(
                ExifCleaner.removeExifData(await xfile.readAsBytes()),
              ),
              name: name,
              mimeType: mimeType,
            ).detectFileType;
          } else {
            if (length > maxUploadSize && !_willShrinkImage(mimeType)) {
              throw FileTooBigMatrixException(length, maxUploadSize);
            }

            // Else we just create a MatrixFile
            file = MatrixFile(
              bytes: await xfile.readAsBytes(),
              name: name,
              mimeType: mimeType,
            ).detectFileType;
          }

          if (file.bytes.length > maxUploadSize &&
              !_willShrinkImage(mimeType)) {
            throw FileTooBigMatrixException(length, maxUploadSize);
          }

          if (PlatformInfos.isMobile &&
              mimeType != null &&
              mimeType.startsWith('video')) {
            try {
              if (scaffoldMessenger.mounted) {
                scaffoldMessenger.showLoadingSnackBar(
                  l10n.generatingVideoThumbnail,
                );
              }
              thumbnail = await xfile.getVideoThumbnail();
            } catch (e) {
              Logs().e("Failed to generate video thumbnail", e);
              if (outerContext.mounted && scaffoldMessenger.mounted) {
                scaffoldMessenger.showLoadingSnackBar(
                  e.toLocalizedString(outerContext),
                );
              }
            }
          }

          if (_files.length > 1) {
            if (scaffoldMessenger.mounted) {
              scaffoldMessenger.showLoadingSnackBar(
                l10n.sendingAttachmentCountOfCount(
                  _files.indexOf(xfile) + 1,
                  _files.length,
                ),
              );
            }
          } else {
            if (scaffoldMessenger.mounted) scaffoldMessenger.clearSnackBars();
          }

          final extraContent = <String, dynamic>{};

          if (contentWarning != null) {
            extraContent['town.robin.msc3725.content_warning'] = {
              'type': contentWarning,
            };
            extraContent['page.codeberg.everypizza.msc4193.spoiler'] = true;
          }

          if (label.isNotEmpty) {
            extraContent['body'] = label;
            final html = markdown(
              label,
              getEmotePacks: () =>
                  widget.room.getImagePacksFlat(ImagePackUsage.emoticon),
              getMention: widget.room.getMention,
              convertLinebreaks: convertLinebreaks,
            );

            // if the decoded html is the same as the body, there is no need in sending a formatted message
            if (HtmlUnescape().convert(
                  html.replaceAll(RegExp(r'<br />\n?'), '\n'),
                ) !=
                label) {
              extraContent['format'] = 'org.matrix.custom.html';
              extraContent['formatted_body'] = html;
            }
          }

          if (widget.replyEvent != null) {
            extraContent['m.relates_to'] = {
              'm.in_reply_to': {'event_id': widget.replyEvent!.eventId},
            };
          }

          if (voiceEnabled && file is MatrixAudioFile) {
            // Duration and waveform are only included when already known;
            // picking a file provides neither.
            extraContent.addAll(
              voiceMessageExtraContent(duration: file.duration),
            );
          }

          if (widget.outerContext.mounted) widget.onClearReply?.call();

          try {
            await widget.room.sendFileEvent(
              file,
              thumbnail: thumbnail,
              shrinkImageMaxDimension: compress ? 1600 : null,
              extraContent: extraContent,
              threadLastEventId:
                  widget.thread?.lastEvent?.eventId ??
                  widget.thread?.rootEvent.eventId,
              threadRootEventId: widget.thread?.rootEvent.eventId,
            );
          } on MatrixException catch (e) {
            final retryAfterMs = e.retryAfterMs;
            if (e.error != MatrixError.M_LIMIT_EXCEEDED ||
                retryAfterMs == null) {
              rethrow;
            }
            final retryAfterDuration = Duration(
              milliseconds: retryAfterMs + 1000,
            );

            if (scaffoldMessenger.mounted) {
              scaffoldMessenger.showSnackBar(
                SnackBar(
                  content: Text(
                    l10n.serverLimitReached(retryAfterDuration.inSeconds),
                  ),
                ),
              );
            }
            await Future.delayed(retryAfterDuration);

            if (scaffoldMessenger.mounted) {
              scaffoldMessenger.showLoadingSnackBar(l10n.sendingAttachment);
            }

            await widget.room.sendFileEvent(
              file,
              thumbnail: thumbnail,
              shrinkImageMaxDimension: compress ? 1600 : null,
              extraContent: extraContent,
              threadLastEventId:
                  widget.thread?.lastEvent?.eventId ??
                  widget.thread?.rootEvent.eventId,
              threadRootEventId: widget.thread?.rootEvent.eventId,
            );
          }
        }
      }
      if (scaffoldMessenger.mounted) scaffoldMessenger.clearSnackBars();
    } catch (e) {
      Logs().e('error on send', e);
      if (scaffoldMessenger.mounted) scaffoldMessenger.clearSnackBars();
      if (!outerContext.mounted || !scaffoldMessenger.mounted) rethrow;
      final theme = Theme.of(outerContext);
      scaffoldMessenger.showSnackBar(
        SnackBar(
          backgroundColor: theme.colorScheme.errorContainer,
          closeIconColor: theme.colorScheme.onErrorContainer,
          content: Text(
            e.toLocalizedString(outerContext),
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          duration: const Duration(seconds: 30),
          showCloseIcon: true,
        ),
      );
      rethrow;
    } finally {
      if (mounted) {
        setState(() {
          isSending = false;
        });
      }
      if (uploadStarted) {
        await ForegroundTaskManager.stopTask(taskType: .fileUpload);
      }
    }
  }

  Future<String> _calcCombinedFileSize() async {
    final lengths = await Future.wait(_files.map((file) => file.length()));
    return lengths.fold<double>(0, (p, length) => p + length).sizeString;
  }

  /// Prepares a single [XFile] exactly like the per-file send path (EXIF
  /// cleaning, video compression, video thumbnails) and uploads it, returning
  /// the MSC4274 item content map. Mirrors the upload/encryption/content
  /// building of [Room.sendFileEvent].
  Future<Map<String, dynamic>> _prepareGalleryItem({
    required SendFileDialog widget,
    required ScaffoldMessengerState scaffoldMessenger,
    required L10n l10n,
    required int maxUploadSize,
    required XFile xfile,
  }) async {
    final outerContext = widget.outerContext;
    final length = await xfile.length();
    final mimeType =
        xfile.mimeType ??
        lookupMimeType(xfile.path) ??
        fallbackAudioMimeType(xfile);
    final name = xfile.name.isNotEmpty
        ? xfile.name
        : "file.${mimeType!.split('/').last}";

    MatrixFile file;
    MatrixImageFile? thumbnail;

    // If file is a video, shrink it!
    if (PlatformInfos.isMobile &&
        mimeType != null &&
        mimeType.startsWith('video') &&
        length > minSizeToCompress &&
        compress) {
      if (scaffoldMessenger.mounted) {
        scaffoldMessenger.showLoadingSnackBar(l10n.compressVideo);
      }
      file = await xfile.resizeVideo();
    } else if (mimeType != null &&
        mimeType.startsWith('image') &&
        AppSettings.cleanExif.value) {
      if (length > maxUploadSize && !_willShrinkImage(mimeType)) {
        throw FileTooBigMatrixException(length, maxUploadSize);
      }

      file = MatrixFile(
        bytes: Uint8List.fromList(
          ExifCleaner.removeExifData(await xfile.readAsBytes()),
        ),
        name: name,
        mimeType: mimeType,
      ).detectFileType;
    } else {
      if (length > maxUploadSize && !_willShrinkImage(mimeType)) {
        throw FileTooBigMatrixException(length, maxUploadSize);
      }

      file = MatrixFile(
        bytes: await xfile.readAsBytes(),
        name: name,
        mimeType: mimeType,
      ).detectFileType;
    }

    if (file.bytes.length > maxUploadSize && !_willShrinkImage(mimeType)) {
      throw FileTooBigMatrixException(length, maxUploadSize);
    }

    if (PlatformInfos.isMobile &&
        mimeType != null &&
        mimeType.startsWith('video')) {
      try {
        if (scaffoldMessenger.mounted) {
          scaffoldMessenger.showLoadingSnackBar(l10n.generatingVideoThumbnail);
        }
        thumbnail = await xfile.getVideoThumbnail();
      } catch (e) {
        Logs().e("Failed to generate video thumbnail", e);
        if (outerContext.mounted && scaffoldMessenger.mounted) {
          scaffoldMessenger.showLoadingSnackBar(
            e.toLocalizedString(outerContext),
          );
        }
      }
    }

    if (scaffoldMessenger.mounted) {
      scaffoldMessenger.showLoadingSnackBar(
        l10n.sendingAttachmentCountOfCount(
          _files.indexOf(xfile) + 1,
          _files.length,
        ),
      );
    }

    final client = widget.room.client;

    // Shrink images and/or generate an image thumbnail like
    // Room.sendFileEvent does.
    if (file is MatrixImageFile && (thumbnail == null || compress)) {
      try {
        thumbnail ??= await file.generateThumbnail(
          nativeImplementations: client.nativeImplementations,
          customImageResizer: client.customImageResizer,
        );
        if (compress) {
          file = await MatrixImageFile.shrink(
            bytes: file.bytes,
            name: file.name,
            maxDimension: 1600,
            customImageResizer: client.customImageResizer,
            nativeImplementations: client.nativeImplementations,
          );
        }
        if (thumbnail != null && file.size < thumbnail.size) {
          thumbnail = null;
        }
      } catch (e, s) {
        Logs().e('Unable to shrink image before sending!', e, s);
      }
    }

    // Encrypt file and thumbnail when in an encrypted room, like
    // Room.sendFileEvent does.
    MatrixFile? uploadFile;
    MatrixFile? uploadThumbnail = thumbnail;
    EncryptedFile? encryptedFile;
    EncryptedFile? encryptedThumbnail;
    if (widget.room.encrypted && client.fileEncryptionEnabled) {
      encryptedFile = await file.encrypt();
      uploadFile = encryptedFile.toMatrixFile();
      if (thumbnail != null) {
        encryptedThumbnail = await thumbnail.encrypt();
        uploadThumbnail = encryptedThumbnail.toMatrixFile();
      }
    }

    final uploadResp = await client.uploadContent(
      (uploadFile ?? file).bytes,
      filename: (uploadFile ?? file).name,
      contentType: (uploadFile ?? file).mimeType,
    );
    final thumbnailUploadResp = uploadThumbnail != null
        ? await client.uploadContent(
            uploadThumbnail.bytes,
            filename: uploadThumbnail.name,
            contentType: uploadThumbnail.mimeType,
          )
        : null;

    final itemtype = MatrixFile.msgTypeFromMime(file.mimeType);

    return {
      'itemtype': itemtype,
      'body': file.name,
      'filename': file.name,
      if (encryptedFile == null) 'url': uploadResp.toString(),
      if (encryptedFile != null)
        'file': {
          'url': uploadResp.toString(),
          'mimetype': file.mimeType,
          'v': 'v2',
          'key': {
            'alg': 'A256CTR',
            'ext': true,
            'k': encryptedFile.k,
            'key_ops': ['encrypt', 'decrypt'],
            'kty': 'oct',
          },
          'iv': encryptedFile.iv,
          'hashes': {'sha256': encryptedFile.sha256},
        },
      'info': {
        ...file.info,
        if (thumbnail != null && encryptedThumbnail == null)
          'thumbnail_url': thumbnailUploadResp.toString(),
        if (thumbnail != null && encryptedThumbnail != null)
          'thumbnail_file': {
            'url': thumbnailUploadResp.toString(),
            'mimetype': thumbnail.mimeType,
            'v': 'v2',
            'key': {
              'alg': 'A256CTR',
              'ext': true,
              'k': encryptedThumbnail.k,
              'key_ops': ['encrypt', 'decrypt'],
              'kty': 'oct',
            },
            'iv': encryptedThumbnail.iv,
            'hashes': {'sha256': encryptedThumbnail.sha256},
          },
        if (thumbnail != null) 'thumbnail_info': thumbnail.info,
        if (thumbnail?.blurhash != null &&
            ((file is MatrixImageFile && file.blurhash == null) ||
                file is MatrixVideoFile))
          'xyz.amorgan.blurhash': thumbnail!.blurhash,
      },
    };
  }

  /// Sends all files as a single MSC4274 gallery event.
  Future<void> _sendGallery(
    SendFileDialog widget,
    String label,
    ScaffoldMessengerState scaffoldMessenger,
    L10n l10n,
    int maxUploadSize,
    bool convertLinebreaks,
  ) async {
    final items = <Map<String, dynamic>>[];
    for (final xfile in _files) {
      items.add(
        await _prepareGalleryItem(
          widget: widget,
          scaffoldMessenger: scaffoldMessenger,
          l10n: l10n,
          maxUploadSize: maxUploadSize,
          xfile: xfile,
        ),
      );
    }

    final content = <String, dynamic>{
      'msgtype': MessageTypes.Gallery,
      'body': label,
      'itemtypes': items,
      ...extraGalleryContent(widget, label, convertLinebreaks),
    };

    if (widget.outerContext.mounted) widget.onClearReply?.call();

    final txid = widget.room.client.generateUniqueTransactionId();
    try {
      await widget.room.sendEvent(
        content,
        txid: txid,
        threadRootEventId: widget.thread?.rootEvent.eventId,
        threadLastEventId:
            widget.thread?.lastEvent?.eventId ??
            widget.thread?.rootEvent.eventId,
      );
    } on MatrixException catch (e) {
      final retryAfterMs = e.retryAfterMs;
      if (e.error != MatrixError.M_LIMIT_EXCEEDED || retryAfterMs == null) {
        rethrow;
      }
      final retryAfterDuration = Duration(milliseconds: retryAfterMs + 1000);

      if (scaffoldMessenger.mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text(
              l10n.serverLimitReached(retryAfterDuration.inSeconds),
            ),
          ),
        );
      }
      await Future.delayed(retryAfterDuration);

      if (scaffoldMessenger.mounted) {
        scaffoldMessenger.showLoadingSnackBar(l10n.sendingAttachment);
      }

      await widget.room.sendEvent(
        content,
        txid: txid,
        threadRootEventId: widget.thread?.rootEvent.eventId,
        threadLastEventId:
            widget.thread?.lastEvent?.eventId ??
            widget.thread?.rootEvent.eventId,
      );
    }
  }

  /// Builds the caption/format/content-warning/reply keys for the gallery
  /// event content, mirroring the per-file extraContent logic.
  Map<String, dynamic> extraGalleryContent(
    SendFileDialog widget,
    String label,
    bool convertLinebreaks,
  ) {
    final extraContent = <String, dynamic>{};

    if (contentWarning != null) {
      extraContent['town.robin.msc3725.content_warning'] = {
        'type': contentWarning,
      };
      extraContent['page.codeberg.everypizza.msc4193.spoiler'] = true;
    }

    if (label.isNotEmpty) {
      final html = markdown(
        label,
        getEmotePacks: () =>
            widget.room.getImagePacksFlat(ImagePackUsage.emoticon),
        getMention: widget.room.getMention,
        convertLinebreaks: convertLinebreaks,
      );

      // if the decoded html is the same as the body, there is no need in sending a formatted message
      if (HtmlUnescape().convert(html.replaceAll(RegExp(r'<br />\n?'), '\n')) !=
          label) {
        extraContent['format'] = 'org.matrix.custom.html';
        extraContent['formatted_body'] = html;
      }
    }

    if (widget.replyEvent != null) {
      extraContent['m.relates_to'] = {
        'm.in_reply_to': {'event_id': widget.replyEvent!.eventId},
      };
    }

    return extraContent;
  }

  void editImage(int index) async {
    final file = _files[index];
    final bytes = await file.readAsBytes();
    if (!mounted || isSending || !_files.contains(file)) return;
    final edited = await showImageEditor(context: context, byteArray: bytes);
    final target = _files.indexWhere((item) => identical(item, file));
    if (!mounted || isSending || target < 0) return;
    if (edited == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(L10n.of(context).imageEditFailed)));
      return;
    }
    setState(() {
      _files[target] = XFile.fromData(
        edited,
        mimeType: file.mimeType,
        name: file.name,
        path: file.path,
      );
      _combinedSize = _calcCombinedFileSize();
    });
  }

  @override
  void dispose() {
    _labelTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final l10n = L10n.of(context);
    final categories = _files.map(fileCategory).toSet();
    final uniqueFileType = categories.singleOrNull;
    var sendStr = _files.length > 1
        ? l10n.sendFilesCount(_files.length)
        : l10n.sendFile;
    if (uniqueFileType == 'image') {
      if (_files.length == 1) {
        sendStr = L10n.of(context).sendImage;
      } else {
        sendStr = L10n.of(context).sendImages(_files.length);
      }
    } else if (uniqueFileType == 'audio') {
      sendStr = L10n.of(context).sendAudio;
    } else if (uniqueFileType == 'video') {
      sendStr = L10n.of(context).sendVideo;
    }

    final compressionSupported =
        categories.contains('image') ||
        (PlatformInfos.isMobile && categories.contains('video'));

    final showVoiceToggle =
        categories.contains('audio') &&
        !(AppSettings.useExperimentalGalleries.value && _files.length > 1);

    return FutureBuilder<String>(
      future: _combinedSize,
      builder: (context, snapshot) {
        final sizeString =
            snapshot.data ?? L10n.of(context).calculatingFileSize;

        return AlertDialog.adaptive(
          constraints: const BoxConstraints(maxWidth: 640),
          title: Row(
            children: [
              Expanded(child: Text(sendStr)),
              const SizedBox(width: 8),
              Text(sizeString, style: theme.textTheme.bodySmall),
            ],
          ),
          content: SizedBox(
            width: 592,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SendFileTiles(
                    files: _files,
                    onAdd: isSending ? null : _addMore,
                    onRemove: isSending ? null : _remove,
                    onEdit: isSending ? null : editImage,
                  ),
                  const SizedBox(height: 12),
                  if (_showMessage)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: DialogTextField(
                        controller: _labelTextController,
                        labelText: L10n.of(context).optionalMessage,
                        keyboardType: .multiline,
                        maxLength: 4096,
                        counterText: '',
                        textInputAction: AppSettings.sendOnEnter.value
                            ? .send
                            : null,
                        onSubmitted: (_) => _send(),
                        suffix: PopupMenuButton<String?>(
                          enabled: !isSending,
                          initialValue: contentWarning,
                          onSelected: (value) {
                            setState(() {
                              contentWarning = value;
                            });
                          },
                          icon: Icon(
                            contentWarning == null
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          tooltip: L10n.of(context).contentWarning,
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: null,
                              child: Text(L10n.of(context).none),
                            ),
                            PopupMenuItem(
                              value: "town.robin.msc3725.spoiler",
                              child: Text(
                                L10n.of(context).contentWarningSpoiler,
                              ),
                            ),
                            PopupMenuItem(
                              value: "town.robin.msc3725.nsfw",
                              child: Text(L10n.of(context).contentWarningNsfw),
                            ),
                            PopupMenuItem(
                              value: "town.robin.msc3725.graphic",
                              child: Text(
                                L10n.of(context).contentWarningGraphic,
                              ),
                            ),
                            PopupMenuItem(
                              value: "town.robin.msc3725.medical",
                              child: Text(
                                L10n.of(context).contentWarningMedical,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Workaround for SwitchListTile.adaptive crashes in CupertinoDialog
                  if (compressionSupported || uniqueFileType == 'video')
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Switch.adaptive(
                          value: compressionSupported && compress,
                          onChanged: compressionSupported && !isSending
                              ? (v) => setState(() => compress = v)
                              : null,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.compress,
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                !compressionSupported
                                    ? l10n.notSupportedOnThisDevice
                                    : PlatformInfos.isMobile
                                    ? l10n.compressMediaHint
                                    : l10n.compressImagesHint,
                                style: theme.textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  if (showVoiceToggle)
                    FutureBuilder<bool>(
                      future: voiceDefault,
                      builder: (context, snapshot) {
                        final value = sendAsVoice ?? snapshot.data ?? false;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Switch.adaptive(
                              value: value,
                              onChanged: isSending
                                  ? null
                                  : (enabled) =>
                                        setState(() => sendAsVoice = enabled),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.sendAsVoiceMessage,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  Text(
                                    l10n.sendAsVoiceMessageHint,
                                    style: theme.textTheme.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            if (!isSending)
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24.0),
                  ),
                ),
                onPressed: () =>
                    Navigator.of(context, rootNavigator: false).pop(),
                child: Text(L10n.of(context).cancel),
              ),
            if (!isSending)
              FilledButton(
                onPressed: _send,
                child: Text(L10n.of(context).send),
              ),
            if (isSending) const CircularProgressIndicator.adaptive(),
          ],
        );
      },
    );
  }
}
