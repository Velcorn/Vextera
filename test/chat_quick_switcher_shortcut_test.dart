import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/quick_switcher/chat_quick_switcher.dart';
import 'package:extera_next/pages/chat_list/quick_switcher/chat_quick_switcher_shortcut.dart';
import 'package:extera_next/widgets/matrix.dart';

class _Client extends Fake implements Client {
  @override
  final String clientName;

  @override
  final rooms = <Room>[];

  @override
  Map<String, BasicEvent> get accountData => const {};

  @override
  UserId get userID => UserId('@$clientName:example.org');

  _Client(this.clientName);

  @override
  bool isLogged() => true;

  @override
  Room? getRoomById(String roomId) =>
      rooms.where((room) => room.id == roomId).firstOrNull;
}

class _Room extends Fake implements Room {
  @override
  Map<String, BasicEvent> get roomAccountData => const {};

  @override
  final Client client;

  _Room(this.client);

  @override
  RoomId get id => RoomId('!design:example.org');

  @override
  String getLocalizedDisplayname([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) => 'Design studio';

  @override
  bool get isSpace => false;

  @override
  bool get markedUnread => false;

  @override
  int get notificationCount => 2;

  @override
  DateTime get latestEventReceivedTime => DateTime.utc(2026, 12, 11);

  @override
  Membership get membership => Membership.join;

  @override
  UserId? get directChatMatrixID => null;

  @override
  Uri? get avatar => null;

  @override
  Map<String, Map<String, StrippedStateEvent>> get states => const {};
}

class _Matrix extends Fake implements MatrixState {
  @override
  Client client;

  @override
  final List<Client> chatListClients;

  _Matrix(this.client, this.chatListClients);

  @override
  void setActiveClient(Client? selected) => client = selected!;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_Matrix';
}

Future<void> _pressShortcut(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  for (final (platform, modifier) in [
    (TargetPlatform.linux, LogicalKeyboardKey.controlLeft),
    (TargetPlatform.macOS, LogicalKeyboardKey.metaLeft),
  ]) {
    testWidgets('shortcut opens above a focused composer on ${platform.name}', (
      tester,
    ) async {
      final current = _Client('current');
      final other = _Client('other');
      final room = _Room(other);
      other.rooms.add(room);
      final matrix = _Matrix(current, [current, other]);
      final router = GoRouter(
        initialLocation: '/rooms',
        routes: [
          ShellRoute(
            builder: (context, state, child) =>
                ChatQuickSwitcherShortcut(child: child),
            routes: [
              GoRoute(
                path: '/rooms',
                builder: (context, state) =>
                    const Scaffold(body: TextField(autofocus: true)),
                routes: [
                  GoRoute(
                    path: ':roomid',
                    builder: (context, state) =>
                        Scaffold(body: Text(state.pathParameters['roomid']!)),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: matrix,
          child: MaterialApp.router(
            theme: ThemeData(platform: platform),
            locale: const Locale('en'),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Unsent draft');

      await _pressShortcut(tester, modifier);
      expect(find.byType(ChatQuickSwitcher), findsOneWidget);
      expect(find.text('Design studio'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ChatQuickSwitcher), findsNothing);
      expect(find.text('Unsent draft'), findsOneWidget);
      expect(matrix.client, same(current));

      await _pressShortcut(tester, modifier);
      other.rooms.remove(room);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ChatQuickSwitcher), findsNothing);
      expect(find.text('Unsent draft'), findsOneWidget);
      expect(matrix.client, same(current));

      other.rooms.add(room);
      await _pressShortcut(tester, modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ChatQuickSwitcher), findsNothing);
      expect(find.text(room.id), findsOneWidget);
      expect(matrix.client, same(other));
    });
  }
}
