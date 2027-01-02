import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:extera_next/utils/room_status_extension.dart';

const _own = '@own:example.org';
const _peer = '@peer:example.org';
const _roomId = '!room:example.org';
const _ownId = r'$own';
const _reactionId = r'$reaction';

class _Client extends Client {
  _Client(DatabaseApi database) : super('test', database: database);

  @override
  UserId get userID => UserId(_own);
}

class _Room extends Room {
  _Room(Client client) : super(id: RoomId(_roomId), client: client);

  @override
  UserId get directChatMatrixID => UserId(_peer);
}

Future<MatrixSdkDatabase> _open(Directory directory) async =>
    MatrixSdkDatabase.init(
      'test',
      database: await databaseFactoryFfi.openDatabase(
        '${directory.path}/test.db',
        options: OpenDatabaseOptions(singleInstance: false),
      ),
      sqfliteFactory: databaseFactoryFfi,
      fileStorageLocation: directory.uri,
    );

void main() {
  test(
    'peer reaction marks an uncached message read before sync commits',
    () async {
      final directory = await Directory.systemTemp.createTemp('later_receipt');
      addTearDown(() => directory.delete(recursive: true));
      final initial = await _open(directory);
      try {
        await initial.transaction(
          () => initial.storeEventUpdate(
            RoomId(_roomId),
            MatrixEvent.fromJson({
              'event_id': _ownId,
              'sender': _own,
              'origin_server_ts': 1,
              'type': EventTypes.Message,
              'content': {'msgtype': 'm.text', 'body': 'Hi'},
            }),
            EventUpdateType.timeline,
            _Client(initial),
          ),
        );
      } finally {
        await initial.close();
      }

      final database = await _open(directory);
      addTearDown(database.close);
      final client = _Client(database);
      final room = _Room(client);
      await database.transaction(() async {
        await database.storeEventUpdate(
          room.id,
          MatrixEvent.fromJson({
            'event_id': _reactionId,
            'sender': _peer,
            'origin_server_ts': 2,
            'type': EventTypes.Reaction,
            'content': {
              'm.relates_to': {
                'rel_type': 'm.annotation',
                'event_id': _ownId,
                'key': '👍',
              },
            },
          }),
          EventUpdateType.timeline,
          client,
        );
        expect(await database.getEventIdList(room), [_reactionId, _ownId]);
        expect(await room.hasLaterReceipt(_ownId, {}), isTrue);
      });
    },
  );
}
