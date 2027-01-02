import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/bridge_call.dart';

class _Room extends Fake implements Room {
  @override
  final states = <String, Map<String, StrippedStateEvent>>{};

  _Room(String protocol, String id, {String type = 'm.bridge'}) {
    states[type] = {
      protocol: StrippedStateEvent(
        type: type,
        senderId: const UserId('@bridge:example.org'),
        content: {
          'protocol': {'id': protocol, 'displayname': 'WhatsApp'},
          'channel': {
            'id': id,
            'receiver': '491111111111',
            'external_url': 'https://example.org/untrusted',
          },
        },
      ),
    };
  }
}

void main() {
  test('native and unrelated rooms keep the Matrix call path', () {
    final room = _Room('telegram', '491234567890@s.whatsapp.net');
    expect(BridgeCall.forRoom(room), isNull);
    room.states.clear();
    expect(BridgeCall.forRoom(room), isNull);
  });

  test('WhatsApp uses the peer JID, never the logged-in number', () {
    final call = BridgeCall.forRoom(
      _Room('whatsapp', '491234567890@s.whatsapp.net'),
    )!;
    expect(call.app, CallApp.whatsapp);
    expect(call.link.toString(), 'whatsapp://send?phone=491234567890');
  });

  test('groups, hidden IDs and malformed addresses have no contact link', () {
    for (final id in [
      '491234567890@g.us',
      '491234567890@lid',
      '491234567890&text=x@s.whatsapp.net',
      '491234567890@s.whatsapp.net/extra',
      '',
    ]) {
      final call = BridgeCall.forRoom(_Room('whatsapp', id))!;
      expect(call.link, isNull);
    }
  });

  test('Signal only links explicit E.164 numbers, never UUIDs', () {
    final room = _Room('signal', '+491234567890', type: 'uk.half-shot.bridge');
    final call = BridgeCall.forRoom(room)!;
    expect(call.app, CallApp.signal);
    expect(call.link.toString(), 'sgnl://signal.me/#p/+491234567890');
    expect(
      BridgeCall.forRoom(
        _Room('signal', 'eab3091b-1636-49e1-9e97-978bdf8ccfcb'),
      )!.link,
      isNull,
    );
  });

  Future<void> tapCall(WidgetTester tester, BridgeCall call) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => call.open(context),
              child: const Text('Call'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
  }

  testWidgets('desktop fallback directs the user to the phone', (tester) async {
    await tapCall(tester, const BridgeCall(CallApp.signal, null));
    expect(find.textContaining('Open Signal on your phone'), findsOneWidget);
  });

  testWidgets('a contact link requires confirmation and can be cancelled', (
    tester,
  ) async {
    await tapCall(tester, const BridgeCall(CallApp.whatsapp, '491234567890'));
    expect(find.text('Open WhatsApp'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Open WhatsApp'), findsNothing);
  });
}
