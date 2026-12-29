import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart' show getSaveLocation;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:share_plus/share_plus.dart';
import 'package:universal_html/html.dart' as html;

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/attachment_filename.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/utils/size_string.dart';

extension MatrixFileExtension on MatrixFile {
  void save(BuildContext context) async {
    if (PlatformInfos.isWeb) {
      _webDownload();
      return;
    }

    final l10n = L10n.of(context);
    try {
      final path = PlatformInfos.isLinux
          ? await _saveOnLinux(l10n.saveFile)
          : (await FilePicker.saveFile(
              dialogTitle: l10n.saveFile,
              fileName: name,
              bytes: bytes,
            ))?.toString();
      if (path == null || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.fileHasBeenSavedAt(path)),
          showCloseIcon: true,
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.downloadFailed), showCloseIcon: true),
      );
    }
  }

  Future<String?> _saveOnLinux(String confirmLabel) async {
    final location = await getSaveLocation(
      suggestedName: safeAttachmentName(name),
      confirmButtonText: confirmLabel,
    );
    if (location == null) return null;
    await File(location.path).writeAsBytes(bytes);
    return location.path;
  }

  void _webDownload() {
    html.AnchorElement(
        href: html.Url.createObjectUrlFromBlob(html.Blob([bytes], mimeType)),
      )
      ..download = name
      ..click();
  }

  void share(BuildContext context) async {
    // Workaround for iPad from
    // https://github.com/fluttercommunity/plus_plugins/tree/main/packages/share_plus/share_plus#ipad
    final box = context.findRenderObject() as RenderBox?;

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: name, mimeType: mimeType)],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
    return;
  }

  MatrixFile get detectFileType {
    if (msgType == MessageTypes.Image) {
      return MatrixImageFile(bytes: bytes, name: name, mimeType: mimeType);
    }
    if (msgType == MessageTypes.Video) {
      return MatrixVideoFile(bytes: bytes, name: name, mimeType: mimeType);
    }
    if (msgType == MessageTypes.Audio) {
      return MatrixAudioFile(bytes: bytes, name: name, mimeType: mimeType);
    }
    return this;
  }

  String get sizeString => size.sizeString;
}
