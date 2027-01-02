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
  final sentExtraContent = <Map<String, dynamic>?>[];
  final sentMessageTypes = <String>[];
  final sentMimeTypes = <String?>[];
  Object? Function()? onSendFileEvent;

  @override
  Future<EventId?> sendFileEvent(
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
    sentExtraContent.add(extraContent);
    sentMessageTypes.add(file.msgType);
    sentMimeTypes.add(file.mimeType);
    final error = onSendFileEvent?.call();
    if (error != null) throw error;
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

List<int> _opusHead({int channels = 1}) => [
  ...'OpusHead'.codeUnits,
  1, // version
  channels,
  56, 1, // pre-skip
  128, 187, 0, 0, // 48 kHz input sample rate
  0, 0, // output gain
  0, // channel mapping family
];

Uint8List _oggPage(int flags, List<int> body) => Uint8List.fromList([
  ...'OggS'.codeUnits,
  0,
  flags,
  ...List.filled(20, 0),
  1,
  body.length,
  ...body,
]);

Uint8List _oggOpusRecording({int channels = 1}) => Uint8List.fromList([
  ..._oggPage(2, _opusHead(channels: channels)),
  ..._oggPage(0, [...'OpusTags'.codeUnits, ...List.filled(8, 0)]),
  ..._oggPage(4, [0xf8, ...List.filled(40, 0)]),
]);

XFile _audio(String name, Uint8List bytes) =>
    XFile.fromData(bytes, path: name, name: name);

final _mp3 = Uint8List.fromList([0xff, 0xfb, ...List.filled(400, 0)]);

const _voiceContent = <String, dynamic>{'org.matrix.msc3245.voice': {}};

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

  for (final (
        name: name,
        files: files,
        toggle: toggle,
        msgTypes: msgTypes,
        mimeTypes: mimeTypes,
        extraContent: extraContent,
      )
      in [
        (
          name: 'ogg opus recordings default the voice toggle on',
          files: [_audio('voice.ogg', _oggOpusRecording())],
          toggle: true,
          msgTypes: ['m.audio'],
          mimeTypes: ['audio/ogg'],
          extraContent: [_voiceContent],
        ),
        (
          name: 'opus files without a platform mime type still send as voice',
          files: [_audio('note.opus', _oggOpusRecording())],
          toggle: true,
          msgTypes: ['m.audio'],
          mimeTypes: ['audio/ogg'],
          extraContent: [_voiceContent],
        ),
        (
          name: 'stereo Ogg Opus recordings default the voice toggle on',
          files: [_audio('stereo.ogg', _oggOpusRecording(channels: 2))],
          toggle: true,
          msgTypes: ['m.audio'],
          mimeTypes: ['audio/ogg'],
          extraContent: [_voiceContent],
        ),
        (
          name: 'other audio defaults the toggle off and sends plain audio',
          files: [_audio('music.mp3', _mp3)],
          toggle: false,
          msgTypes: ['m.audio'],
          mimeTypes: ['audio/mpeg'],
          extraContent: [<String, dynamic>{}],
        ),
        (
          name: 'mixed audio attachments default the toggle off',
          files: [
            _audio('voice.ogg', _oggOpusRecording()),
            _audio('music.mp3', _mp3),
          ],
          toggle: false,
          msgTypes: ['m.audio', 'm.audio'],
          mimeTypes: ['audio/ogg', 'audio/mpeg'],
          extraContent: [<String, dynamic>{}, <String, dynamic>{}],
        ),
        (
          name: 'all-Ogg-Opus selections default the toggle on',
          files: [
            _audio('voice.ogg', _oggOpusRecording()),
            _audio('voice2.ogg', _oggOpusRecording()),
          ],
          toggle: true,
          msgTypes: ['m.audio', 'm.audio'],
          mimeTypes: ['audio/ogg', 'audio/ogg'],
          extraContent: [_voiceContent, _voiceContent],
        ),
        (
          name: 'the voice flag applies to audio attachments only',
          files: [_audio('voice.ogg', _oggOpusRecording()), _file('doc.pdf')],
          toggle: true,
          msgTypes: ['m.audio', 'm.file'],
          mimeTypes: ['audio/ogg', 'application/pdf'],
          extraContent: [_voiceContent, <String, dynamic>{}],
        ),
      ]) {
    testWidgets(name, (tester) async {
      final room = _Room();
      await _open(tester, files, room: room);
      room.client.config.complete(MediaConfig());
      expect(tester.widget<Switch>(find.byType(Switch)).value, toggle);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(room.sentMessageTypes, msgTypes);
      expect(room.sentMimeTypes, mimeTypes);
      expect(room.sentExtraContent, extraContent);
    });
  }

  testWidgets('non-audio attachments show no toggle and send normally', (
    tester,
  ) async {
    final room = _Room();
    await _open(tester, [_file('doc.pdf')], room: room);
    room.client.config.complete(MediaConfig());
    expect(find.byType(Switch), findsNothing);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(room.sentMessageTypes, ['m.file']);
    expect(room.sentMimeTypes, ['application/pdf']);
    expect(room.sentExtraContent.single, isEmpty);
  });

  testWidgets('opting out sends a recording without the voice flag', (
    tester,
  ) async {
    final room = _Room();
    await _open(tester, [_audio('voice.ogg', _oggOpusRecording())], room: room);
    room.client.config.complete(MediaConfig());
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(room.sentMessageTypes, ['m.audio']);
    expect(room.sentExtraContent.single, isEmpty);
  });

  testWidgets('opting in sends other audio as a voice message', (tester) async {
    final room = _Room();
    await _open(tester, [_audio('music.mp3', _mp3)], room: room);
    room.client.config.complete(MediaConfig());
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(room.sentExtraContent.single, _voiceContent);
  });

  testWidgets('gallery sends hide the voice toggle', (tester) async {
    await _open(tester, [
      _audio('voice.ogg', _oggOpusRecording()),
      _audio('voice2.ogg', _oggOpusRecording()),
    ], galleries: true);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('rate limited sends retry with the same voice content', (
    tester,
  ) async {
    final room = _Room();
    var calls = 0;
    room.onSendFileEvent = () => calls++ == 0
        ? MatrixException.fromJson({
            'errcode': 'M_LIMIT_EXCEEDED',
            'retry_after_ms': 0,
          })
        : null;
    await _open(tester, [_audio('voice.ogg', _oggOpusRecording())], room: room);
    room.client.config.complete(MediaConfig());
    await tester.tap(find.text('Send'));
    await tester.pump();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(room.sent, hasLength(2));
    expect(room.sentMessageTypes, everyElement('m.audio'));
    expect(room.sentExtraContent, everyElement(_voiceContent));
  });
}
