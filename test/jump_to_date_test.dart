import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/jump_to_date.dart';
import 'package:extera_next/widgets/chat_settings_popup_menu.dart';
import 'package:extera_next/widgets/matrix.dart';

class _Database extends Fake implements DatabaseApi {}

class _Matrix extends MatrixState {
  _Matrix(this.client);

  @override
  final Client client;
}

typedef _Json = Map<String, Object?>;

final _date = DateTime.utc(2025, 1, 2, 3, 4, 5, 678);
const _hit = {'event_id': 'hit', 'origin_server_ts': 123};
const _missing = {'errcode': 'M_NOT_FOUND', 'error': 'missing'};

_Json _event(
  String id, {
  String type = 'm.room.message',
  bool thread = false,
}) => {
  'event_id': id,
  'type': type,
  'sender': '@bob:example.org',
  'origin_server_ts': 123,
  if (type == 'm.room.create') 'state_key': '',
  'content': {
    if (type == 'm.room.message') ...{'msgtype': 'm.text', 'body': id},
    if (thread) 'm.relates_to': {'rel_type': 'm.thread', 'event_id': 'root'},
  },
};

final _state = _event('hit', type: 'm.room.create');
final _message = _event('message');

_Json _page(List<_Json> events, [String? end]) => {
  'start': 'start',
  'chunk': events,
  'end': ?end,
};

class _Server {
  final requests = <Uri>[];
  final responses = <_Json>[];
  late final client =
      Client(
          'jump-test',
          database: _Database(),
          httpClient: MockClient(_respond),
        )
        ..homeserver = Uri.parse('https://example.org')
        ..accessToken = 'mock';
  late final room = Room(id: const RoomId('!chat:example.org'), client: client);

  Future<http.Response> _respond(http.Request request) async {
    requests.add(request.url);
    final body = responses.removeAt(0);
    return http.Response(
      jsonEncode(body),
      body.containsKey('errcode') ? 404 : 200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  late _Server server;
  setUp(() => server = _Server());

  test('exact hit uses epoch milliseconds and forward direction', () async {
    server.responses.addAll([
      _hit,
      {'event': _event('hit')},
    ]);
    expect(await findEventIdAtTimestamp(server.room, _date), 'hit');
    expect(server.requests.first.path, endsWith('/timestamp_to_event'));
    expect(server.requests.first.queryParameters, {
      'ts': _date.millisecondsSinceEpoch.toString(),
      'dir': 'f',
    });
    expect(server.requests.last.path, endsWith('/context/hit'));
    expect(server.requests.last.queryParameters['limit'], '1');
  });

  for (final (label, event) in [
    ('reaction', _event('hit', type: 'm.reaction')),
    ('state', _state),
    ('thread reply', _event('hit', thread: true)),
  ]) {
    test('skips $label for next message', () async {
      server.responses.addAll([
        _hit,
        {
          'event': event,
          'events_after': [_message],
        },
      ]);
      expect(await findEventIdAtTimestamp(server.room, _date), 'message');
    });
  }

  for (final empty in [true, false]) {
    test('reaches second page with empty first page = $empty', () async {
      server.responses.addAll([
        _hit,
        {'event': _state, 'end': 'a'},
        _page([if (!empty) _state], 'b'),
        _page([_message]),
      ]);
      expect(await findEventIdAtTimestamp(server.room, _date), 'message');
      expect(server.requests[2].queryParameters['from'], 'a');
      expect(server.requests.last.queryParameters['from'], 'b');
      expect(server.requests.last.queryParameters['dir'], 'f');
    });
  }

  test('missing forward hit falls back to preceding message', () async {
    server.responses.addAll([
      _missing,
      _hit,
      {
        'event': _state,
        'events_before': [_message],
      },
    ]);
    expect(await findEventIdAtTimestamp(server.room, _date), 'message');
    expect(server.requests[1].queryParameters['dir'], 'b');
  });

  test('state-only forward walk falls back to backward pagination', () async {
    server.responses.addAll([
      _hit,
      {'event': _state, 'end': 'a'},
      _page([_state]),
      _hit,
      {'event': _state, 'start': 'b'},
      _page([_message]),
    ]);
    expect(await findEventIdAtTimestamp(server.room, _date), 'message');
    expect(server.requests.last.queryParameters['dir'], 'b');
    expect(server.requests.last.queryParameters['from'], 'b');
  });

  test('missing in both directions returns null', () async {
    server.responses.addAll([_missing, _missing]);
    expect(await findEventIdAtTimestamp(server.room, _date), isNull);
    expect(server.requests.last.queryParameters['dir'], 'b');
  });

  test('M_UNRECOGNIZED propagates', () async {
    server.responses.add({'errcode': 'M_UNRECOGNIZED', 'error': 'unsupported'});
    await expectLater(
      findEventIdAtTimestamp(server.room, _date),
      throwsA(isA<MatrixException>()),
    );
  });

  test('beginning skips creation and omits from', () async {
    server.responses.add(_page([_state, _message]));
    expect(await findFirstEventId(server.room), 'message');
    expect(server.requests.single.path, endsWith('/messages'));
    expect(server.requests.single.queryParameters, {
      'dir': 'f',
      'limit': '100',
    });
  });

  test('repeated end stops pagination', () async {
    server.responses.addAll([_page([], 'a'), _page([], 'a')]);
    expect(await findFirstEventId(server.room), isNull);
    expect(server.requests, hasLength(2));
  });

  test('pagination stops at twenty pages', () async {
    server.responses.addAll(List.generate(20, (i) => _page([], 'p$i')));
    expect(await findFirstEventId(server.room), isNull);
    expect(server.requests, hasLength(20));
  });

  for (final enabled in [true, false]) {
    testWidgets('jump menu with callback = $enabled', (tester) async {
      var called = false;
      await tester.pumpWidget(
        Provider<MatrixState>.value(
          value: _Matrix(server.client),
          child: MaterialApp(
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: Scaffold(
              body: ChatSettingsPopupMenu(
                server.room,
                true,
                onJumpToDate: enabled ? () => called = true : null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<ChatPopupMenuActions>));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.search_outlined), findsOneWidget);
      final item = find.text('Jump to date');
      expect(item, enabled ? findsOneWidget : findsNothing);
      if (enabled) {
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(called, isTrue);
      }
    });
  }
}
