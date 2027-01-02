import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/bridge_delivery_details.dart';
import 'package:extera_next/pages/chat_list/chat_list.dart';
import 'package:extera_next/pages/chat_list/chat_list_fab.dart';
import 'package:extera_next/utils/bridged_sender.dart';

class _Event extends Fake implements Event {
  _Event(this.senderId, [this.content = const {}]);
  @override
  final UserId senderId;
  @override
  final Map<String, dynamic> content;
}

class _Room extends Fake implements Room {}

class _Chats extends Fake implements ChatListController {
  @override
  bool newChatInAppBar = false;
  @override
  ActiveFilter activeFilter = ActiveFilter.allChats;
  @override
  final List<Room> unreadRooms = [];
  int calls = 0;
  @override
  Future<void> markAllAsRead() async {
    calls++;
  }

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'chats';
}

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: L10n.localizationsDelegates,
  supportedLocales: L10n.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  test(
    'muting distinguishes bridge users, bots and similar localparts',
    () async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      final puppet = _Event(const UserId('@telegram_123:example.org'));
      final bot = _Event(const UserId('@signalbot:example.org'));
      expect(isKnownBridgeBot(bot.senderId), isTrue);
      expect(isKnownBridgeBot(puppet.senderId), isFalse);
      await AppSettings.muteBridgedNotifications.setItem(false);
      expect(puppet.isMutedBridgedNotification, isFalse);
      await AppSettings.muteBridgedNotifications.setItem(true);
      expect(puppet.isMutedBridgedNotification, isTrue);
      expect(bot.isMutedBridgedNotification, isTrue);
      for (final name in ['telegram', 'signalbot2', 'myslack_12']) {
        expect(
          _Event(
            UserId('@$name:telegram_123.example.org'),
          ).isMutedBridgedNotification,
          isFalse,
        );
      }
    },
  );

  testWidgets(
    'bridge delivery distinguishes sent from delivered and includes diagnostics',
    (tester) async {
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpAndSettle();
      final l10n = L10n.of(tester.element(find.byType(Scaffold)));
      const bot = '@signalbot:example.org';
      for (final (status, delivered, label) in [
        ('SUCCESS', false, l10n.bridgeSent),
        ('SUCCESS', true, l10n.bridgeDelivered),
        ('PENDING', false, l10n.bridgePending),
        ('FAIL_RETRIABLE', false, l10n.bridgeRetryableFailure),
        ('FAIL_PERMANENT', false, l10n.messageSendFailed),
        ('UNKNOWN', false, 'UNKNOWN'),
      ]) {
        await tester.pumpWidget(
          _app(
            BridgeDeliveryDetails(
              _Event(UserId(bot), {
                'status': status,
                'delivered_to_users': [if (delivered) '@ana:example.org'],
                'message': '  ',
                'reason': 'detail',
                'network': 'Signal',
              }),
            ),
          ),
        );
        expect(find.text('$label\ndetail\nSignal\n$bot'), findsOneWidget);
      }
    },
  );

  testWidgets(
    'mark all read is offered only for a nonempty unread tab with chat in app bar',
    (tester) async {
      final chats = _Chats();
      await tester.pumpWidget(_app(ChatListFab(chats)));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.edit_square), findsOneWidget);
      chats.newChatInAppBar = true;
      chats.unreadRooms.add(_Room());
      await tester.pumpWidget(_app(ChatListFab(chats)));
      expect(find.byType(FloatingActionButton), findsNothing);
      chats.activeFilter = ActiveFilter.unread;
      await tester.pumpWidget(_app(ChatListFab(chats)));
      await tester.tap(find.byIcon(Icons.done_all));
      expect(chats.calls, 1);
      chats.unreadRooms.clear();
      await tester.pumpWidget(_app(ChatListFab(chats)));
      expect(find.byType(FloatingActionButton), findsNothing);
    },
  );
}
