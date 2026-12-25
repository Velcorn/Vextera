import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/chat.dart';
import 'package:extera_next/pages/chat/chat_input_row.dart';
import 'package:extera_next/pages/chat/recording_input_row.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/widgets/matrix.dart';

class _UnusedRoom extends Fake implements Room {}

class _ChatController extends ChatController {
  _ChatController() {
    inputFocus = FocusNode();
  }

  @override
  final Room room = _UnusedRoom();
}

class _MatrixState extends MatrixState {
  @override
  bool get isMultiAccount => false;
}

Future<L10n> _pumpRow(WidgetTester tester) async {
  final controller = _ChatController();
  addTearDown(controller.sendController.dispose);
  addTearDown(controller.inputFocus.dispose);
  addTearDown(controller.suggestionsVisible.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        bottomNavigationBar: Provider<MatrixState>.value(
          value: _MatrixState(),
          child: ChatInputRow(controller),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();

  return L10n.of(tester.element(find.byType(ChatInputRow)));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.clear();
  });

  testWidgets('attachment menu defaults to media and file', (tester) async {
    final l10n = await _pumpRow(tester);
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pumpAndSettle();
    expect(find.text(l10n.sendMedia), findsOneWidget);
    expect(find.text(l10n.sendFile), findsOneWidget);
    expect(find.text(l10n.shareLocation), findsNothing);
    expect(find.text(l10n.createPoll), findsNothing);
  });

  testWidgets('attachment menu can include polls', (tester) async {
    await AppSettings.attachMenuPoll.setItem(true);
    final l10n = await _pumpRow(tester);
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pumpAndSettle();
    expect(find.text(l10n.createPoll), findsOneWidget);
  });

  testWidgets('empty attachment menu hides the add button', (tester) async {
    await AppSettings.attachMenuMedia.setItem(false);
    await AppSettings.attachMenuFile.setItem(false);
    await _pumpRow(tester);
    expect(find.byIcon(Icons.add_circle_outline), findsNothing);
  });

  testWidgets('desktop mic click requests permission and handles denial', (
    tester,
  ) async {
    const channel = MethodChannel('com.llfbandit.record/messages');
    const hotkeyEvents = MethodChannel(
      'dev.leanflutter.plugins/hotkey_manager_event',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'hasPermission' ? false : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(hotkeyEvents, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(hotkeyEvents, null));

    final l10n = await _pumpRow(tester);
    await tester.tap(find.byTooltip(l10n.voiceMessage));
    await tester.pumpAndSettle();

    expect(find.text(l10n.noPermission, findRichText: true), findsOneWidget);
    expect(find.byType(RecordingInputRow), findsNothing);
    expect(calls, ['create', 'hasPermission', 'dispose']);
  }, skip: !PlatformInfos.isDesktop);
}
