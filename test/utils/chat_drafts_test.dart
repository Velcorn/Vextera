import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/utils/chat_drafts.dart';

void main() {
  const firstUser = '@ana:example.org';
  const secondUser = '@bea:example.org';
  const room = '!room:example.org';

  testWidgets('legacy drafts migrate to one account only', (tester) async {
    SharedPreferences.setMockInitialValues({'draft_$room': 'Saved text'});
    final preferences = await SharedPreferences.getInstance();
    final drafts = ChatDrafts(preferences);
    addTearDown(drafts.dispose);

    expect(drafts.textFor(firstUser, room), 'Saved text');
    expect(drafts.hasDraft(secondUser, room), isFalse);
    await tester.pump();
    await preferences.reload();
    expect(preferences.containsKey('draft_$room'), isFalse);
    expect(drafts.textFor(firstUser, room), 'Saved text');
    expect(drafts.hasDraft(secondUser, room), isFalse);

    drafts.update(firstUser, room, '');
    await tester.pump(const Duration(milliseconds: 500));
    expect(drafts.hasDraft(firstUser, room), isFalse);
  });

  testWidgets('drafts stay independent in the same room', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final drafts = ChatDrafts(preferences);
    addTearDown(drafts.dispose);

    expect(drafts.hasDraft(firstUser, room), isFalse);
    var changes = 0;
    drafts.addListener(() => changes++);

    drafts.update(firstUser, room, 'New draft');
    expect(drafts.hasDraft(firstUser, room), isTrue);
    expect(drafts.hasDraft(secondUser, room), isFalse);
    expect(changes, 1);
    drafts.update(secondUser, room, 'Another draft');
    await tester.pump(const Duration(milliseconds: 500));
    await preferences.reload();
    expect(drafts.textFor(firstUser, room), 'New draft');
    expect(drafts.textFor(secondUser, room), 'Another draft');

    drafts.update(firstUser, room, '');
    expect(drafts.hasDraft(firstUser, room), isFalse);
    expect(changes, 3);
    await tester.pump(const Duration(milliseconds: 500));
    await preferences.reload();
    expect(drafts.textFor(firstUser, room), isNull);
    expect(drafts.textFor(secondUser, room), 'Another draft');
  });

  test(
    'thread drafts persist separately and do not set the room badge',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      final drafts = ChatDrafts(store);
      drafts.update('user', 'room', 'first', threadRootEventId: 'a');
      drafts.update('user', 'room', 'second', threadRootEventId: 'b');
      expect(drafts.hasDraft('user', 'room'), isFalse);
      drafts.update('user', 'room', 'main');
      drafts.dispose();

      final restored = ChatDrafts(store);
      expect(store.getString('draft_by_account_user/room'), 'main');
      expect(restored.textFor('user', 'room', threadRootEventId: 'a'), 'first');
      expect(
        restored.textFor('user', 'room', threadRootEventId: 'b'),
        'second',
      );
      expect(restored.hasDraft('user', 'room'), isTrue);
      restored.dispose();
    },
  );
}
