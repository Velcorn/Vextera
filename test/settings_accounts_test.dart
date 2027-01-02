import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/routes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/own_avatar.dart';
import 'package:extera_next/pages/settings/settings.dart';
import 'package:extera_next/pages/settings/settings_accounts_section.dart';
import 'package:extera_next/pages/settings_password/settings_password.dart';
import 'package:extera_next/utils/add_account.dart';
import 'package:extera_next/utils/set_own_status.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';

class _Client extends Fake implements Client {
  @override
  final UserId userID;
  final String displayName;

  _Client(this.userID, this.displayName);

  @override
  PresenceType? syncPresence;

  (String, PresenceType, String?)? update;

  @override
  Future<CachedPresence> fetchCurrentPresence(
    String userId, {
    bool fetchOnlyFromCached = false,
  }) async => CachedPresence.fromJson({
    'user_id': userId,
    'presence': 'online',
    'status_msg': 'here',
  });

  @override
  Future<void> setPresence(
    String userId,
    PresenceType presence, {
    String? statusMsg,
  }) async {
    update = (userId, presence, statusMsg);
  }

  @override
  bool get encryptionEnabled => false;

  @override
  Encryption? get encryption => null;

  @override
  String get fingerprintKey => '';

  @override
  Map<String, DeviceKeysList> get userDeviceKeys => const {};

  @override
  Map<String, BasicEvent> get accountData => const {};

  @override
  List<UserId> get ignoredUsers => const [];

  @override
  ShareKeysWith shareKeysWith = ShareKeysWith.crossVerifiedIfEnabled;

  @override
  Future<Capabilities> getCapabilities() async => Capabilities();

  @override
  bool isLogged() => true;

  @override
  Future<Profile> fetchOwnProfile({
    bool getFromRooms = true,
    bool cache = true,
  }) => SynchronousFuture(
    Profile(userId: UserId(userID), displayName: displayName),
  );

  @override
  Future<Profile> getProfileFromUserId(
    String userId, {
    bool? getFromRooms,
    bool? cache,
    Duration timeout = const Duration(seconds: 30),
    Duration maxCacheAge = const Duration(days: 1),
  }) => fetchOwnProfile();

  @override
  Future<CachedProfileInformation> getUserProfile(
    String userId, {
    Duration timeout = const Duration(seconds: 30),
    Duration maxCacheAge = const Duration(days: 1),
  }) => SynchronousFuture(
    CachedProfileInformation.fromProfile(
      ProfileInformation(displayname: displayName),
      outdated: false,
      updated: DateTime.utc(2026, 12, 13),
    ),
  );

  @override
  Future<Map<String, Object?>> getProfileField(
    String userId,
    String keyName,
  ) async => const {};

  @override
  Future<DiscoveryInformation> getWellknown({
    Duration cacheLifetime = const Duration(days: 3),
    bool throwOnUpdateFailure = false,
  }) async => DiscoveryInformation(
    mHomeserver: HomeserverInformation(
      baseUrl: Uri.parse('https://example.org'),
    ),
  );
}

class _Matrix extends Fake implements MatrixState {
  @override
  final Matrix widget;
  final ValueNotifier<Client> _activeClient;

  _Matrix(List<Client> clients, SharedPreferences store)
    : widget = Matrix(clients: clients, store: store),
      _activeClient = ValueNotifier(clients.first);

  @override
  Client get client => _activeClient.value;

  @override
  Listenable get activeClientChanges => _activeClient;

  @override
  Map<String?, List<Client?>> get accountBundles => const {};

  @override
  List<Client> get currentBundle => widget.clients;

  @override
  List<Room> get rootSpaces => const [];

  @override
  void setActiveClient(Client? client) => _activeClient.value = client!;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_Matrix';
}

Finder _accountRow(String userId) => find.byWidgetPredicate(
  (widget) =>
      widget is ListTile &&
      widget.subtitle is Text &&
      (widget.subtitle! as Text).data == userId,
);

void main() {
  testWidgets(
    'avatar and status follow the active account and respect cancellation',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      final first = _Client(const UserId('@ana:example.org'), 'Ana');
      final second = _Client(const UserId('@bea:example.org'), 'Bea');
      final matrix = _Matrix([
        first,
        second,
      ], await SharedPreferences.getInstance());
      addTearDown(matrix._activeClient.dispose);
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: matrix,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(body: OwnAvatar()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Avatar>(find.byType(Avatar)).name, 'Ana');
      matrix.setActiveClient(second);
      await tester.pumpAndSettle();
      expect(tester.widget<Avatar>(find.byType(Avatar)).name, 'Bea');
      final context = tester.element(find.byType(OwnAvatar));
      final l10n = L10n.of(context);
      final cancelled = setOwnStatus(context);
      await tester.pumpAndSettle();
      expect(find.text('here'), findsOneWidget);
      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      await cancelled;
      expect(second.update, isNull);
      final saved = setOwnStatus(context);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'away');
      await tester.tap(find.text(l10n.unavailable));
      await tester.tap(find.text(l10n.ok));
      await tester.pumpAndSettle();
      await saved;
      expect(first.update, isNull);
      expect(second.update, (second.userID, PresenceType.unavailable, 'away'));
      expect(second.syncPresence, PresenceType.unavailable);
      expect(AppSettings.presenceStatus.value, 'unavailable');
    },
  );

  testWidgets('adding an account opens sign in only after confirmation', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('start')),
        ),
        GoRoute(
          path: '/addaccount/sign_in',
          builder: (_, _) => const Scaffold(body: Text('sign in')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.text('start'));
    final l10n = L10n.of(context);
    for (final response in [l10n.cancel, l10n.next]) {
      final result = addAccount(context);
      await tester.pumpAndSettle();
      await tester.tap(find.text(response));
      await tester.pumpAndSettle();
      await result;
      expect(
        find.text('sign in'),
        response == l10n.next ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets(
    'switching accounts refreshes settings without leaving the route',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      await AppSettings.displayNavigationRail.setItem(true);
      final first = _Client(const UserId('@ana:example.org'), 'Ana');
      final second = _Client(const UserId('@bea:example.org'), 'Bea');
      final matrix = _Matrix([
        first,
        second,
      ], await SharedPreferences.getInstance());
      final router = GoRouter(
        initialLocation: '/rooms/settings',
        routes: [
          GoRoute(path: '/rooms', builder: (_, _) => const Scaffold()),
          GoRoute(path: '/rooms/settings', builder: (_, _) => const Settings()),
        ],
      );
      addTearDown(router.dispose);
      addTearDown(matrix._activeClient.dispose);
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: matrix,
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(Settings), findsOneWidget);
      expect(find.byType(SettingsAccountsSection), findsOneWidget);
      expect(_accountRow(first.userID), findsOneWidget);
      expect(
        tester.widget<ListTile>(_accountRow(first.userID)).trailing,
        isA<Icon>(),
      );
      expect(find.text('Ana'), findsNWidgets(2));

      await tester.tap(_accountRow(second.userID));
      await tester.pump();
      await tester.pump();

      expect(router.routeInformationProvider.value.uri.path, '/rooms/settings');
      expect(matrix.client, same(second));
      expect(
        tester.widget<ListTile>(_accountRow(first.userID)).trailing,
        isNull,
      );
      expect(
        tester.widget<ListTile>(_accountRow(second.userID)).trailing,
        isA<Icon>(),
      );
      expect(find.text('Bea'), findsNWidgets(2));
      expect(find.text('Ana'), findsOneWidget);
    },
  );

  testWidgets('desktop nested settings are rebuilt on account switch', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final first = _Client(const UserId('@ana:example.org'), 'Ana');
    final second = _Client(const UserId('@bea:example.org'), 'Bea');
    final matrix = _Matrix([
      first,
      second,
    ], await SharedPreferences.getInstance());
    const path = '/rooms/settings/security/password';
    final router = GoRouter(
      initialLocation: path,
      overridePlatformDefaultLocation: true,
      routes: AppRoutes.routes,
    );
    addTearDown(router.dispose);
    addTearDown(matrix._activeClient.dispose);
    await tester.pumpWidget(
      Provider<MatrixState>.value(
        value: matrix,
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(router.routeInformationProvider.value.uri.path, path);
    final page = find.byType(SettingsPassword, skipOffstage: false);
    expect(page, findsOneWidget);
    final previous = tester.state<SettingsPasswordController>(page);

    matrix.setActiveClient(second);
    await tester.pump();

    expect(router.routeInformationProvider.value.uri.path, path);
    expect(
      tester.state<SettingsPasswordController>(page),
      isNot(same(previous)),
    );
  });
}
