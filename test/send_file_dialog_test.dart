import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cross_file/cross_file.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/send_file_dialog.dart';
import 'package:extera_next/widgets/adaptive_dialogs/dialog_text_field.dart';
import 'package:extera_next/widgets/matrix.dart';

class _Client extends Fake implements Client {
  final config = Completer<MediaConfig>();

  @override
  bool get convertLinebreaksInFormatting => false;

  @override
  Future<MediaConfig> getConfig({
    Duration cacheLifetime = const Duration(days: 3),
    bool throwOnUpdateFailure = false,
  }) => config.future;
}

class _Matrix extends Fake implements MatrixState {
  _Matrix(this.client);

  @override
  final Client client;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_Matrix';
}

class _Room extends Fake implements Room {
  @override
  final _Client client = _Client();
  final sent = <String>[];

  @override
  Future<String?> sendFileEvent(
    MatrixFile file, {
    String? txid,
    Event? inReplyTo,
    String? editEventId,
    int? shrinkImageMaxDimension,
    MatrixImageFile? thumbnail,
    Map<String, dynamic>? extraContent,
    String? threadRootEventId,
    String? threadLastEventId,
    bool displayPendingEvent = true,
  }) async {
    sent.add(file.name);
    return null;
  }
}

class _Dialog extends SendFileDialog {
  const _Dialog(BuildContext context, List<XFile> files, Room room)
    : super(room: room, thread: null, files: files, outerContext: context);

  @override
  SendFileDialogState createState() => _State();
}

class _State extends SendFileDialogState {
  List<XFile> selection = [];

  @override
  Future<List<XFile>> pickFiles() async => selection;
}

XFile _file(String name) =>
    XFile.fromData(Uint8List(123), path: name, name: name);

Future<void> _open(
  WidgetTester tester,
  List<XFile> files, {
  double width = 360,
  bool galleries = false,
  _Room? room,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init();
  await AppSettings.useExperimentalGalleries.setItem(galleries);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      builder: (_, child) => Provider<MatrixState>.value(
        value: _Matrix(room?.client ?? _Client()),
        child: child,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => _Dialog(context, files, room ?? _Room()),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('dismissing during getConfig still sends and keeps the page', (
    tester,
  ) async {
    final room = _Room();
    await _open(tester, [_file('doc.pdf')], room: room);
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(room.sent, isEmpty);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(_Dialog), findsNothing);

    room.client.config.complete(MediaConfig());
    await tester.pumpAndSettle();
    expect(room.sent, ['doc.pdf']);
    expect(find.text('Open'), findsOneWidget);
  });

  for (final width in [360.0, 1280.0]) {
    testWidgets('mixed files at $width with galleries', (tester) async {
      await _open(
        tester,
        [
          _file('one.jpg'),
          _file('clip.mp4'),
          _file('music.mp3'),
          _file('doc.pdf'),
        ],
        width: width,
        galleries: true,
      );
      expect(find.text('Send 4 files'), findsOneWidget);
      expect(find.byTooltip('Remove'), findsNWidgets(4));
      expect(find.byTooltip('Edit'), findsOneWidget);
      expect(find.text('doc.pdf'), findsOneWidget);
      expect(find.text('clip.mp4'), findsOneWidget);
      expect(find.text('music.mp3'), findsOneWidget);
      expect(find.text('Compress'), findsOneWidget);
      expect(find.byType(DialogTextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'long selection scrolls to add more and keeps actions reachable',
    (tester) async {
      await _open(tester, List.generate(40, (i) => _file('file-$i.pdf')));
      await tester.drag(find.byType(GridView), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text('Add more').hitTestable(), findsOneWidget);
      expect(find.text('Send').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('desktop video compression is disabled', (tester) async {
    await _open(tester, [_file('movie.mp4')], width: 1280);
    expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
  });

  testWidgets('remove updates count, preserves caller and closes on last', (
    tester,
  ) async {
    final files = List<XFile>.unmodifiable([
      _file('one.jpg'),
      _file('two.pdf'),
      _file('three.jpg'),
    ]);
    await _open(tester, files);
    expect(find.byType(DialogTextField), findsNothing);
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(find.text('Send 2 files'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    expect(find.byType(DialogTextField), findsOneWidget);
    expect(find.text('Compress'), findsOneWidget);
    expect(find.text('Add more'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.byType(_Dialog), findsNothing);
    expect(files, hasLength(3));
  });

  testWidgets('cancel keeps document, add appends and hides caption', (
    tester,
  ) async {
    await _open(tester, [_file('doc.pdf')]);
    expect(find.text('Compress'), findsNothing);
    await tester.enterText(find.byType(EditableText), 'private caption');
    await tester.tap(find.text('Add more'));
    await tester.pumpAndSettle();
    expect(find.text('private caption'), findsOneWidget);
    tester.state<_State>(find.byType(_Dialog)).selection = [_file('photo.jpg')];
    await tester.tap(find.text('Add more'));
    await tester.pumpAndSettle();
    expect(find.text('doc.pdf'), findsOneWidget);
    expect(find.byType(DialogTextField), findsNothing);
    expect(find.text('Compress'), findsOneWidget);
    expect(find.byTooltip('Remove'), findsNWidgets(2));
  });
}
