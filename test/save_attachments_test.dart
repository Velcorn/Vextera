import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/save_attachments.dart';
import 'package:extera_next/widgets/app_lock.dart';

class _Picker extends FileSelectorPlatform {
  String? directory;
  @override
  Future<String?> getDirectoryPathWithOptions(
    FileDialogOptions options,
  ) async => directory;
}

class _FailedDownload extends Fake implements Event {
  int attempts = 0;
  @override
  Map<String, dynamic> get content => {'filename': 'failed.jpg'};
  @override
  Future<MatrixFile> downloadAndDecryptAttachment({
    bool getThumbnail = false,
    Future<Uint8List> Function(Uri)? downloadCallback,
    bool fromLocalStoreOnly = false,
    bool skipScanner = false,
    void Function(int)? onDownloadProgress,
  }) async {
    attempts++;
    throw const FileSystemException();
  }
}

class _BrokenFile extends Fake implements MatrixFile {
  @override
  String get name => 'broken.jpg';
  @override
  Uint8List get bytes => throw StateError('missing bytes');
}

void main() {
  test(
    'saving never overwrites duplicates and removes incomplete files',
    () async {
      final dir = await Directory.systemTemp.createTemp('attachments');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/test.txt').writeAsString('original');
      for (final byte in [2, 3]) {
        await writeAttachment(
          dir.path,
          MatrixFile(name: r'..\test.txt', bytes: Uint8List.fromList([byte])),
        );
        expect(await File('${dir.path}/test ($byte).txt').readAsBytes(), [
          byte,
        ]);
      }
      expect(await File('${dir.path}/test.txt').readAsString(), 'original');
      await expectLater(
        writeAttachment(dir.path, _BrokenFile()),
        throwsStateError,
      );
      expect(await File('${dir.path}/broken.jpg').exists(), isFalse);
    },
  );
  testWidgets(
    'cancelling skips downloads and a failure does not stop the batch',
    (tester) async {
      final old = FileSelectorPlatform.instance;
      addTearDown(() => FileSelectorPlatform.instance = old);
      final picker = _Picker();
      FileSelectorPlatform.instance = picker;
      await tester.pumpWidget(
        Provider<AppLock>.value(
          value: AppLock(),
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(body: Text('save')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.text('save'));
      final event = _FailedDownload();
      await saveAttachments(context, [event]);
      expect(event.attempts, 0);
      picker.directory = 'unused';
      final result = saveAttachments(context, List.filled(4, event));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await result;
      await tester.pumpAndSettle();
      expect(event.attempts, 4);
      expect(
        find.text(
          '${L10n.of(context).downloadFailed}\nfailed.jpg\nfailed.jpg\nfailed.jpg',
        ),
        findsOneWidget,
      );
    },
  );
}
