import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/pages/chat/jump_to_date.dart';
import 'package:extera_next/widgets/chat_settings_popup_menu.dart';
import 'package:extera_next/widgets/matrix.dart';

const _capture = bool.fromEnvironment('VEXTERA_CAPTURE_SCREENSHOTS');
const _screenshotKey = ValueKey('jump-screenshot');

class _Database extends Fake implements DatabaseApi {}

class _Timeline extends Fake implements Timeline {}

class _Matrix extends MatrixState {
  _Matrix(this.client);

  @override
  final Client client;
}

class _ChatController extends ChatController {
  _ChatController(this.room) {
    timeline = _Timeline();
  }

  final jumps = <String>[];

  @override
  final Room room;

  @override
  bool get mounted => true;

  @override
  Future<void> scrollToEventId(
    String eventId,
    String? scrolledFromEventId, {
    bool highlightEvent = true,
    bool isRetry = false,
    Duration? duration,
  }) async => jumps.add(eventId);
}

class _Harness {
  final requests = <Uri>[];
  bool supported = true;
  bool empty = false;

  late final client =
      Client(
          'jump-flow',
          database: _Database(),
          httpClient: MockClient(_respond),
        )
        ..homeserver = Uri.parse('https://example.org')
        ..accessToken = 'mock';
  late final controller = _ChatController(
    Room(id: const RoomId('!chat:example.org'), client: client),
  );

  Future<http.Response> _respond(http.Request request) async {
    requests.add(request.url);
    final path = request.url.path;
    if (path.endsWith('/timestamp_to_event')) {
      return supported
          ? _json({'event_id': 'dated', 'origin_server_ts': 1})
          : _json({'errcode': 'M_UNRECOGNIZED', 'error': 'unknown'}, 404);
    }
    if (path.endsWith('/context/dated')) {
      return _json({'event': _message('dated')});
    }
    return _json({
      'start': 's',
      'chunk': [if (!empty) _message('oldest')],
    });
  }

  http.Response _json(Map<String, Object?> body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  Map<String, Object?> _message(String id) => {
    'event_id': id,
    'type': 'm.room.message',
    'sender': '@alex:example.org',
    'origin_server_ts': 1,
    'content': {'msgtype': 'm.text', 'body': id},
  };
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (!_capture) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_screenshotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    final output = File('.screens/jump_$name.png');
    await output.parent.create(recursive: true);
    await output.writeAsBytes(data.buffer.asUint8List());
  });
}

Future<void> _openJump(WidgetTester tester, _Harness harness) async {
  tester.view.physicalSize = const Size(400, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _screenshotKey,
      child: Provider<MatrixState>.value(
        value: _Matrix(harness.client),
        child: Builder(
          builder: (context) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: FluffyThemes.buildTheme(context, Brightness.dark),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                appBar: AppBar(
                  title: const Text('Alex'),
                  actions: [
                    ChatSettingsPopupMenu(
                      harness.controller.room,
                      true,
                      onJumpToDate: () =>
                          showJumpToDate(context, harness.controller),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byType(PopupMenuButton<ChatPopupMenuActions>));
  await tester.pumpAndSettle();
  await _shot(tester, 'menu');
  await tester.tap(find.text('Jump to date'));
  await tester.pumpAndSettle();
}

// The mock HTTP response needs real async to complete under the test clock.
Future<void> _finishLookup(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    if (!_capture) return;
    for (final (family, asset) in [
      ('Roboto', 'assets/font/RobotoVariable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  testWidgets('beginning jumps to the oldest message', (tester) async {
    final harness = _Harness();
    await _openJump(tester, harness);
    await _shot(tester, 'choice');
    await tester.tap(find.text('Beginning of chat'));
    await _finishLookup(tester);
    expect(harness.controller.jumps, ['oldest']);
  });

  testWidgets('picked date is looked up at local midnight', (tester) async {
    final harness = _Harness();
    await _openJump(tester, harness);
    await tester.tap(find.text('Pick a date...'));
    await tester.pumpAndSettle();
    await _shot(tester, 'date');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await _shot(tester, 'time');
    await tester.tap(find.text('OK'));
    await _finishLookup(tester);
    final now = DateTime.now();
    expect(
      harness.requests.first.queryParameters['ts'],
      '${DateTime(now.year, now.month, now.day).millisecondsSinceEpoch}',
    );
    expect(harness.controller.jumps, ['dated']);
  });

  testWidgets('cancelling a picker does nothing', (tester) async {
    final harness = _Harness();
    await _openJump(tester, harness);
    await tester.tap(find.text('Pick a date...'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(harness.requests, isEmpty);
    expect(harness.controller.jumps, isEmpty);
  });

  testWidgets('unsupported server shows an error and stays', (tester) async {
    final harness = _Harness()..supported = false;
    await _openJump(tester, harness);
    await tester.tap(find.text('Pick a date...'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await _finishLookup(tester);
    expect(
      find.text("Your server doesn't support jumping to a date."),
      findsOneWidget,
    );
    await _shot(tester, 'unsupported');
    expect(harness.controller.jumps, isEmpty);
  });

  testWidgets('empty history shows a message and stays', (tester) async {
    final harness = _Harness()..empty = true;
    await _openJump(tester, harness);
    await tester.tap(find.text('Beginning of chat'));
    await _finishLookup(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(harness.controller.jumps, isEmpty);
  });
}
