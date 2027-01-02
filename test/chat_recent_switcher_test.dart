import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/cached_stream_controller.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/quick_switcher.dart';
import 'package:extera_next/pages/chat_list/unread_bubble.dart';
import 'package:extera_next/utils/own_room_activity.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';

const _capture = bool.fromEnvironment('VEXTERA_CAPTURE_SCREENSHOTS');
const _screenshotKey = ValueKey('recent-switcher-screenshot');

class _Client extends Fake implements Client {
  @override
  final rooms = <Room>[];

  @override
  Map<String, BasicEvent> get accountData => const {};

  @override
  UserId get userID => UserId('@tester:example.org');

  @override
  bool isLogged() => true;

  @override
  final onSync = CachedStreamController<SyncUpdate>();

  @override
  Room? getRoomById(String roomId) =>
      rooms.where((room) => room.id == roomId).firstOrNull;
}

class _Room extends Fake implements Room {
  @override
  Map<String, BasicEvent> get roomAccountData => const {};

  _Room(
    this.client,
    this.name,
    int hour, {
    this.isDirectChat = true,
    this.isSpace = false,
    this.isLowPriority = false,
    this.membership = Membership.join,
    this.notificationCount = 0,
    this.hasNewMessages = false,
    this.pushRuleState = PushRuleState.notify,
  }) : latestEventReceivedTime = DateTime.utc(2026, 12, 12, hour) {
    client.rooms.add(this);
  }

  @override
  final _Client client;
  @override
  final String name;

  @override
  final DateTime latestEventReceivedTime;
  @override
  final bool isDirectChat, isSpace, isLowPriority, hasNewMessages;
  @override
  final Membership membership;
  @override
  final int notificationCount;
  @override
  PushRuleState pushRuleState;

  @override
  RoomId get id =>
      RoomId('!${name.split(' ').first.toLowerCase()}:example.org');

  @override
  UserId? get directChatMatrixID =>
      isDirectChat ? UserId('@${id.substring(1)}') : null;

  @override
  bool get isUnread => notificationCount > 0;

  @override
  int get highlightCount => 0;

  @override
  Uri? get avatar => null;

  @override
  Event? get lastEvent => null;

  @override
  List<User> get typingUsers => const [];

  @override
  String getLocalizedDisplayname([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) => name;
}

class _Matrix extends Fake implements MatrixState {
  _Matrix(this.client, this.chatListClients);

  @override
  Client client;

  @override
  final List<Client> chatListClients;

  @override
  late final ownRoomActivity = OwnRoomActivity(AppSettings.store);

  @override
  void setActiveClient(Client? selected) => client = selected!;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_Matrix';
}

Future<_Matrix> _pumpChat(
  WidgetTester tester, {
  TargetPlatform platform = TargetPlatform.android,
  double width = 400,
  int extraRooms = 5,
}) async {
  final textController = TextEditingController();
  addTearDown(textController.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  tester.view.padding = const FakeViewPadding(bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(bottom: 24);
  tester.view.systemGestureInsets = const FakeViewPadding(bottom: 24);
  addTearDown(tester.view.reset);

  final client = _Client();
  final other = _Client();
  final matrix = _Matrix(client, [client, other]);
  final current = _Room(client, 'Maya Chen', 12);
  _Room(client, 'Bob', 8);
  _Room(client, 'Design Studio', 10, isDirectChat: false, notificationCount: 3);
  const extraNames = [
    'Dr. Maximilian Mustermann',
    'Luis',
    'Eva',
    'Sam',
    'Nora',
  ];
  for (var i = 0; i < extraRooms; i++) {
    _Room(client, extraNames[i], 7 - i);
  }
  _Room(client, 'Space', 15, isSpace: true);
  _Room(client, 'Invite', 16, membership: Membership.invite);
  _Room(client, 'Archived', 17, membership: Membership.leave);
  _Room(client, 'Low Priority', 18, isLowPriority: true);
  _Room(other, 'Sofia Klein', 11, notificationCount: 2);
  _Room(
    other,
    'Family Group Chat Weekend',
    9,
    isDirectChat: false,
    hasNewMessages: true,
  );

  final router = GoRouter(
    initialLocation: '/rooms/${Uri.encodeComponent(current.id)}',
    routes: [
      GoRoute(
        path: '/rooms/:roomid',
        builder: (context, state) {
          final room = matrix.client.getRoomById(
            RoomId(state.pathParameters['roomid']!),
          )!;
          final name = room.getLocalizedDisplayname();
          final input = Material(
            borderRadius: const BorderRadius.all(Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: TextField(
              controller: textController,
              maxLines: 8,
              minLines: 1,
              decoration: const InputDecoration(
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(horizontal: 20),
                hintText: 'Message',
              ),
            ),
          );
          return Scaffold(
            appBar: AppBar(leading: const BackButton(), title: Text(name)),
            body: SafeArea(
              minimum: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Chip(label: Text('See you tomorrow!')),
                  QuickSwitcherSwipe.isAvailable(context)
                      ? QuickSwitcherSwipe(room: room, child: input)
                      : input,
                ],
              ),
            ),
          );
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    Provider<MatrixState>.value(
      value: matrix,
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        builder: (context, child) => Theme(
          data: FluffyThemes.buildTheme(
            context,
            Brightness.dark,
          ).copyWith(platform: platform),
          child: RepaintBoundary(key: _screenshotKey, child: child!),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return matrix;
}

Future<void> _openSwitcher(WidgetTester tester) async {
  await tester.drag(find.byType(TextField), const Offset(0, -65));
  await tester.pumpAndSettle();
}

// the marquee of an overlong chat name leaves its pause timer behind
Future<void> _flushMarquee(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

Future<void> _saveScreenshot(WidgetTester tester, String filename) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_screenshotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('/tmp/$filename').writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({
      AppSettings.quickSwitcherOwnActivityOnly.key: false,
    });
    await AppSettings.init(loadWebConfigFile: false);
    if (_capture) {
      for (final (family, asset) in [
        ('Roboto', 'assets/font/RobotoVariable.ttf'),
        ('Roboto Mono', 'assets/font/RobotoMonoVariable.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    }
  });

  testWidgets('scrollable draft claims input swipes at both ends', (
    tester,
  ) async {
    await _pumpChat(tester);
    await tester.enterText(
      find.byType(TextField),
      List.filled(12, 'Line').join('\n'),
    );
    await tester.pumpAndSettle();

    final field = find.byType(EditableText);
    final editable = tester.widget<EditableText>(field);
    final scrollable = find.descendant(
      of: field,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));

    for (final offset in [position.minScrollExtent, position.maxScrollExtent]) {
      position.jumpTo(offset);
      await tester.pumpAndSettle();
      expect(position.pixels, offset);
      await _openSwitcher(tester);
      expect(find.text('Recent'), findsNothing);
      expect(editable.focusNode.hasFocus, isTrue);
    }
  });

  testWidgets('input swipe opens the switcher and keeps a short draft', (
    tester,
  ) async {
    await _pumpChat(tester);
    final input = find.byType(TextField);
    await tester.enterText(input, 'Short draft');
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(input).controller!;

    await _openSwitcher(tester);
    expect(find.text('Recent'), findsOneWidget);
    expect(controller.text, 'Short draft');
    await _flushMarquee(tester);
  });

  testWidgets('input swipe opens four other chats and navigates to a room', (
    tester,
  ) async {
    final matrix = await _pumpChat(tester);
    await _openSwitcher(tester);

    final avatars = tester.widgetList<Avatar>(find.byType(Avatar)).toList();
    expect(avatars.map((avatar) => avatar.name), [
      'Sofia Klein',
      'Design Studio',
      'Family Group Chat Weekend',
      'Bob',
    ]);
    expect(find.text('Family Group Chat Weekend'), findsOneWidget);
    expect(find.text('Maya Chen'), findsOneWidget);
    final colors = Theme.of(tester.element(find.text('Recent'))).colorScheme;
    expect(
      avatars.map((avatar) => avatar.shapeBorder),
      everyElement(isA<CircleBorder>()),
    );
    final badges = tester
        .widgetList<UnreadBubble>(find.byType(UnreadBubble))
        .toList();
    expect(badges[0].backgroundColor, colors.error);
    expect(badges[2].backgroundColor, colors.error);

    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);

    await _openSwitcher(tester);
    await tester.fling(find.byType(BottomSheet), const Offset(0, 130), 900);
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);

    await _openSwitcher(tester);
    await tester.tap(find.text('Sofia Klein'));
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);
    expect(find.text('Sofia Klein'), findsOneWidget);
    expect(matrix.client, same(matrix.chatListClients.last));
    await _flushMarquee(tester);
  });

  final handle = find.byKey(const ValueKey('quick-switcher-handle'));

  testWidgets(
    'dragging the handle up shows eight recent chats in aligned rows',
    (tester) async {
      await _pumpChat(tester);
      await _openSwitcher(tester);
      await tester.drag(handle, const Offset(0, -60));
      await tester.pumpAndSettle();

      final avatars = find.byType(Avatar);
      expect(tester.widgetList<Avatar>(avatars).map((avatar) => avatar.name), [
        'Sofia Klein',
        'Design Studio',
        'Family Group Chat Weekend',
        'Bob',
        'Dr. Maximilian Mustermann',
        'Luis',
        'Eva',
        'Sam',
      ]);
      final first = tester.getCenter(avatars.first);
      final second = tester.getCenter(avatars.at(4));
      expect(second.dy, greaterThan(first.dy));
      for (var i = 0; i < 4; i++) {
        final top = tester.getCenter(avatars.at(i));
        final bottom = tester.getCenter(avatars.at(i + 4));
        expect(top.dy, first.dy);
        expect(bottom, Offset(top.dx, second.dy));
        if (i > 0) {
          expect(top.dx, greaterThan(tester.getCenter(avatars.at(i - 1)).dx));
        }
      }
      await _flushMarquee(tester);
    },
  );

  testWidgets('dragging up on an avatar expands a partial second row', (
    tester,
  ) async {
    await _pumpChat(tester, extraRooms: 2);
    await _openSwitcher(tester);
    final avatars = find.byType(Avatar);
    await tester.drag(avatars.first, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(avatars, findsNWidgets(6));
    expect(
      tester.getCenter(avatars.at(4)).dx,
      tester.getCenter(avatars.first).dx,
    );
    await _flushMarquee(tester);
  });

  testWidgets('tapping the handle toggles expansion', (tester) async {
    await _pumpChat(tester);
    await _openSwitcher(tester);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(find.byType(Avatar), findsNWidgets(8));
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(find.byType(Avatar), findsNWidgets(4));
    await _flushMarquee(tester);
  });

  testWidgets('flinging down closes the expanded sheet', (tester) async {
    await _pumpChat(tester);
    await _openSwitcher(tester);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(find.byType(Avatar), findsNWidgets(8));
    await tester.fling(handle, const Offset(0, 180), 900);
    await tester.pumpAndSettle();
    expect(find.text('Recent'), findsNothing);
    await _flushMarquee(tester);
  });

  testWidgets('four rooms stay in one row on drag or tap', (tester) async {
    await _pumpChat(tester, extraRooms: 0);
    await _openSwitcher(tester);
    final sheet = find.byType(BottomSheet);
    final size = tester.getSize(sheet);
    await tester.drag(handle, const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet), size);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(tester.getSize(sheet), size);
    expect(find.byType(Avatar), findsNWidgets(4));
    await _flushMarquee(tester);
  });

  testWidgets(
    'short and mostly horizontal input drags leave the sheet closed',
    (tester) async {
      await _pumpChat(tester);
      for (final offset in [const Offset(0, -47), const Offset(90, -55)]) {
        await tester.drag(find.byType(TextField), offset);
        await tester.pumpAndSettle();
        expect(find.text('Recent'), findsNothing);
      }
    },
  );

  testWidgets('input swipe is absent off Android and in column mode', (
    tester,
  ) async {
    await _pumpChat(tester, platform: TargetPlatform.iOS);
    expect(find.byType(QuickSwitcherSwipe), findsNothing);

    await _pumpChat(tester, width: 900);
    expect(find.byType(QuickSwitcherSwipe), findsNothing);
  });

  testWidgets(
    'input swipe unfocuses the field and opens with the keyboard up',
    (tester) async {
      await _pumpChat(tester);
      await tester.showKeyboard(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.focusNode.hasFocus, isTrue);
      expect(find.byType(QuickSwitcherSwipe), findsOneWidget);

      await _openSwitcher(tester);
      expect(editable.focusNode.hasFocus, isFalse);
      expect(find.text('Recent'), findsOneWidget);
      await _flushMarquee(tester);
    },
  );

  testWidgets('renders the recent chats sheet in the app dark theme', (
    tester,
  ) async {
    await _pumpChat(tester);
    if (_capture) await _saveScreenshot(tester, 'vextera-input-pill.png');
    await _openSwitcher(tester);
    expect(
      Theme.of(tester.element(find.text('Recent'))).brightness,
      Brightness.dark,
    );
    if (_capture) {
      await _saveScreenshot(tester, 'vextera-input-switcher.png');
      await tester.tap(handle);
      await tester.pumpAndSettle();
      await _saveScreenshot(tester, 'vextera-input-switcher-expanded.png');
    }
    await _flushMarquee(tester);
  });

  testWidgets('recent chats skip muted unread rooms until unmuted', (
    tester,
  ) async {
    final matrix = await _pumpChat(tester);
    final studio =
        matrix.client.rooms.singleWhere((room) => room.name == 'Design Studio')
            as _Room;
    studio.pushRuleState = PushRuleState.mentionsOnly;
    _Room(
      studio.client,
      'Silent',
      15,
      notificationCount: 5,
      pushRuleState: PushRuleState.dontNotify,
    );

    await _openSwitcher(tester);
    expect(find.text('Design Studio'), findsNothing);
    expect(find.text('Silent'), findsNothing);
    expect(tester.widgetList<Avatar>(find.byType(Avatar)).map((a) => a.name), [
      'Sofia Klein',
      'Family Group Chat Weekend',
      'Bob',
      'Dr. Maximilian Mustermann',
    ]);
    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    studio.pushRuleState = PushRuleState.notify;
    await _openSwitcher(tester);
    expect(find.text('Design Studio'), findsOneWidget);
    await _flushMarquee(tester);
  });

  testWidgets(
    'own activity orders the sheet and hides inactive and muted rooms',
    (tester) async {
      await AppSettings.quickSwitcherOwnActivityOnly.setItem(true);
      addTearDown(
        () => AppSettings.quickSwitcherOwnActivityOnly.setItem(false),
      );
      final matrix = await _pumpChat(tester);
      final client = matrix.chatListClients.first as _Client;
      final other = matrix.chatListClients.last as _Client;
      int ms(int hour) =>
          DateTime.utc(2026, 12, 13, hour).millisecondsSinceEpoch;
      final bob = client.rooms.singleWhere((room) => room.name == 'Bob');
      final studio = client.rooms.singleWhere(
        (room) => room.name == 'Design Studio',
      );
      final sofia = other.rooms.singleWhere(
        (room) => room.name == 'Sofia Klein',
      );
      final muted = _Room(
        other,
        'Muted',
        15,
        pushRuleState: PushRuleState.mentionsOnly,
      );
      final silent = _Room(
        client,
        'Silent',
        16,
        pushRuleState: PushRuleState.dontNotify,
      );
      await AppSettings.store.setString(
        'own_room_activity_${Uri.encodeComponent('@tester:example.org')}',
        jsonEncode({
          silent.id: ms(22),
          muted.id: ms(21),
          bob.id: ms(20),
          studio.id: ms(19),
          sofia.id: ms(17),
        }),
      );

      await _openSwitcher(tester);
      expect(
        tester
            .widgetList<Avatar>(find.byType(Avatar))
            .map((avatar) => avatar.name),
        ['Bob', 'Design Studio', 'Sofia Klein'],
      );
      expect(find.text('Luis'), findsNothing);
      expect(find.text('Eva'), findsNothing);
      await _flushMarquee(tester);
    },
  );
}
