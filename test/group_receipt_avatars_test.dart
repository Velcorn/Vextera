import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/events/read_receipt_avatars.dart';
import 'package:extera_next/pages/chat/events/read_receipt_style.dart';
import 'package:extera_next/pages/settings_style/group_receipt_tile.dart';
import 'package:extera_next/widgets/avatar.dart';

class _Database extends Fake implements DatabaseApi {}

class _Room extends Room {
  _Room()
    : super(
        id: const RoomId('!room:example.org'),
        client: Client('test', database: _Database()),
      );

  @override
  bool isDirectChat = false;
}

class _Timeline extends Fake implements Timeline {
  @override
  bool canRequestFuture = false;
}

class _Event extends Event {
  _Event(Room room, String id, {super.type = EventTypes.Message})
    : super(
        room: room,
        eventId: EventId(id),
        senderId: const UserId('@sender:example.org'),
        content: {'msgtype': 'm.text'},
        originServerTs: DateTime.utc(2027),
      );

  int reads = 0;
  @override
  List<Receipt> get receipts {
    reads++;
    return [
      for (final name in ['sender', 'Alex', 'Sam', 'Jo', 'Mia', 'Lee'])
        Receipt(
          User(
            UserId('@${name.toLowerCase()}:example.org'),
            room: room,
            displayName: name,
          ),
          DateTime.utc(2027),
        ),
    ];
  }
}

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: L10n.localizationsDelegates,
  home: Scaffold(body: child),
);

void main() {
  late _Room room;
  late _Timeline timeline;
  late _Event old;
  late _Event latest;
  late List<Event> events;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
  });

  setUp(() async {
    await AppSettings.store.clear();
    await AppSettings.messageStyle.setItem('modern');
    room = _Room();
    timeline = _Timeline();
    old = _Event(room, r'$old');
    latest = _Event(room, r'$latest');
    events = [_Event(room, r'$join', type: EventTypes.RoomMember), latest, old];
  });

  testWidgets('only the newest message gets three avatars and overflow', (
    tester,
  ) async {
    expect(groupReceiptAvatars, GroupReceiptAvatars.latest);
    expect(ReadReceiptAvatars.forEvent(old, timeline, events), isNull);
    expect(old.reads, 0);
    final avatars = ReadReceiptAvatars.forEvent(latest, timeline, events)!;
    await tester.pumpWidget(_app(avatars));
    await tester.pumpAndSettle();
    expect(find.byType(Avatar), findsNWidgets(3));
    expect(find.text('+2'), findsOneWidget);
    events.insert(0, _Event(room, r'$new'));
    expect(ReadReceiptAvatars.forEvent(latest, timeline, events), isNull);
    timeline.canRequestFuture = true;
    expect(ReadReceiptAvatars.forEvent(events.first, timeline, events), isNull);
  });

  test(
    'all and hidden apply to groups only and respect bubble checkmarks',
    () async {
      await AppSettings.messageStyle.setItem('bubbles');
      await AppSettings.groupReceiptAvatars.setItem('all');
      expect(ReadReceiptAvatars.forEvent(old, timeline, events), isNull);
      await AppSettings.readReceiptsStyle.setItem('avatars');
      expect(ReadReceiptAvatars.forEvent(old, timeline, events), isNotNull);
      await AppSettings.groupReceiptAvatars.setItem('hidden');
      expect(ReadReceiptAvatars.forEvent(latest, timeline, events), isNull);
      room.isDirectChat = true;
      for (final mode in GroupReceiptAvatars.values) {
        await AppSettings.groupReceiptAvatars.setItem(mode.name);
        expect(
          ReadReceiptAvatars.forEvent(old, timeline, events)?.maxAvatars,
          5,
        );
      }
    },
  );

  testWidgets('style picker shows the default and saves the chosen mode', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        GroupReceiptTile(
          selected: groupReceiptAvatars,
          onChanged: (value) =>
              AppSettings.groupReceiptAvatars.setItem(value.name),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latest message only'));
    await tester.pumpAndSettle();
    expect(find.text('All positions'), findsOneWidget);
    await tester.tap(find.text('Hidden'));
    await tester.pumpAndSettle();
    expect(groupReceiptAvatars, GroupReceiptAvatars.hidden);
  });
}
