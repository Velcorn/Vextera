import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/routes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/settings/search/settings_search.dart';
import 'package:extera_next/pages/settings/search/settings_search_registry.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/theme_builder.dart';

class _Client extends Fake implements Client {
  @override
  UserId get userID => UserId('@ana:example.org');
}

class _Matrix extends Fake implements MatrixState {
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'test';
  @override
  final client = _Client();
  @override
  bool isMultiAccount = false;
}

class _Theme extends Fake implements ThemeController {
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'test';
  @override
  ThemeMode themeMode = ThemeMode.dark;
}

Future<GoRouter> _search(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await AppSettings.init(loadWebConfigFile: false);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(
          body: SingleChildScrollView(child: SettingsSearch()),
        ),
      ),
      GoRoute(
        path: '/rooms/settings/:page',
        builder: (_, _) => const Scaffold(
          body: SingleChildScrollView(child: SettingsSearch()),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    Provider<ThemeController>.value(
      value: _Theme(),
      child: Provider<MatrixState>.value(
        value: _Matrix(),
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

// Check also the platform-specific anchors which cannot mount on Linux.
Set<String> _anchors(String route) {
  final page = switch (route) {
    'security/activity' => 'activity_privacy',
    'devices' => 'device_settings',
    _ => 'settings_$route',
  };
  final source = File('lib/pages/$page/${page}_view.dart').readAsStringSync();
  return RegExp(
    r"(?:withSettingsSearchAnchor\(\s*'|id:\s*'|setting:\s*AppSettings\.)(\w+)",
  ).allMatches(source).map((m) => m[1]!).toSet();
}

void main() {
  testWidgets('every search entry identifies a unique routable settings row', (
    tester,
  ) async {
    await _search(tester);
    final context = tester.element(find.byType(SettingsSearch));
    final router = GoRouter(routes: AppRoutes.routes);
    addTearDown(router.dispose);
    final ids = <String>{};
    final pages = <String, Set<String>>{};
    for (final entry in settingsSearchEntries(context)) {
      expect(entry.title.trim(), isNotEmpty, reason: entry.anchor);
      expect(ids.add(entry.anchor), isTrue, reason: entry.anchor);
      expect(
        router.configuration.findMatch(entry.location).error,
        isNull,
        reason: entry.route,
      );
      expect(entry.location.queryParameters['setting'], entry.anchor);
      final anchors = pages[entry.route] ??= _anchors(entry.route);
      expect(anchors, contains(entry.anchor), reason: entry.route);
    }
  });

  testWidgets('search respects desktop, account, theme and layout visibility', (
    tester,
  ) async {
    await _search(tester);
    final context = tester.element(find.byType(SettingsSearch));
    final entries = {
      for (final e in settingsSearchEntries(context)) e.anchor: e,
    };
    for (final id in [
      'systemFont',
      'songColors',
      'showCameraButton',
      'autoplayImages',
      'enableVideoNotes',
      'displayNavigationRail',
      'incomingCallsOnLockScreen',
      'appLock',
      'systemRingtone',
      'unifiedChatList',
    ]) {
      expect(entries[id]!.matches(context, []), isFalse, reason: id);
    }
    (Matrix.of(context) as _Matrix).isMultiAccount = true;
    expect(entries['unifiedChatList']!.matches(context, []), isTrue);
    expect(entries['dracula']!.matches(context, []), isTrue);
    (ThemeController.of(context) as _Theme).themeMode = ThemeMode.light;
    expect(entries['dracula']!.matches(context, []), isTrue);
    await AppSettings.messageStyle.setItem('modern');
    expect(entries['bubbleSide']!.matches(context, []), isFalse);
    await AppSettings.bottomNavigationActions.setItem(true);
    expect(entries['useLegacyChatListAppBar']!.matches(context, []), isFalse);
  });

  testWidgets(
    'search combines words, clears results and opens first match on submit',
    (tester) async {
      final router = await _search(tester);
      final field = find.byType(TextField);
      final context = tester.element(field);
      final l10n = L10n.of(context);
      await tester.enterText(field, '   ');
      await tester.pump();
      expect(find.byType(ListTile), findsNothing);
      await tester.enterText(field, '  DRAC   nonexistent ');
      await tester.pump();
      expect(find.text(l10n.noSettingsFound), findsOneWidget);
      await tester.enterText(field, '  DRAC   ula ');
      await tester.pump();
      expect(find.text(l10n.draculaTheme), findsOneWidget);
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pump();
      expect(find.byType(ListTile), findsNothing);
      await tester.enterText(field, l10n.changeTheme);
      await tester.pump();
      expect(find.byType(ListTile), findsWidgets);
      expect(
        tester.widget<ListTile>(find.byType(ListTile).first).title,
        isA<Text>().having((t) => t.data, 'first', l10n.pureBlackToggle),
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/rooms/settings/style?setting=pureBlack',
      );
      await tester.enterText(field, l10n.pureBlackToggle);
      await tester.pump();
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.queryParameters['refocus'],
        '1',
      );
      expect(find.byType(ListTile), findsNothing);
    },
  );
}
