import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/attachment_filename.dart';
import 'package:extera_next/widgets/app_lock.dart';
import 'package:extera_next/widgets/future_loading_dialog.dart';

Future<File> _newAttachmentFile(String directory, String originalName) async {
  final name = safeAttachmentName(originalName);
  final extension = p.extension(name);
  final stem = p.basenameWithoutExtension(name);

  var index = 1;
  while (true) {
    final filename = index == 1 ? name : '$stem ($index)$extension';
    final file = File(p.join(directory, filename));
    try {
      return await file.create(exclusive: true);
    } on PathExistsException {
      index++;
    }
  }
}

@visibleForTesting
Future<void> writeAttachment(String directory, MatrixFile attachment) async {
  final file = await _newAttachmentFile(directory, attachment.name);
  try {
    await file.writeAsBytes(attachment.bytes);
  } catch (_) {
    await file.delete();
    rethrow;
  }
}

Future<void> saveAttachments(BuildContext context, List<Event> events) async {
  final l10n = L10n.of(context);
  final String? directory;
  try {
    directory = await AppLock.of(
      context,
    ).pauseWhile(getDirectoryPath(confirmButtonText: l10n.saveAttachments));
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.downloadFailed), showCloseIcon: true),
    );
    return;
  }
  final destination = directory;
  if (destination == null || !context.mounted) return;

  final result = await showFutureLoadingDialog(
    context: context,
    title: l10n.saveAttachments,
    futureWithProgress: (progress) async {
      final failed = <String>[];
      for (final (index, event) in events.indexed) {
        try {
          final attachment = await event.downloadAndDecryptAttachment();
          await writeAttachment(destination, attachment);
        } catch (_) {
          failed.add(event.content.tryGet<String>('filename') ?? event.body);
        }
        progress((index + 1) / events.length);
      }
      return failed;
    },
  );

  final failed = result.asValue?.value;
  if (!context.mounted || failed == null) return;
  final saved = events.length - failed.length;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        [
          if (saved > 0) l10n.attachmentsSavedAt(destination),
          if (failed.isNotEmpty) l10n.downloadFailed,
          ...failed.take(3),
        ].join('\n'),
      ),
      showCloseIcon: true,
    ),
  );
}
