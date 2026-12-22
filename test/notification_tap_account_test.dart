import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/utils/notification_background_handler.dart';
import 'package:extera_next/utils/push_helper.dart';
import 'package:extera_next/widgets/matrix.dart';

const _roomId = '!design:example.org';

class _Room extends Fake implements Room {
  @override
  final Membership membership;

  _Room(this.membership);
}

class _Client extends Fake implements Client {
  @override
  final String clientName;
  final Room? room;

  _Client(this.clientName, [this.room]);

  @override
  Future<void>? roomsLoading;

  @override
  Future<void>? get accountDataLoading => null;

  @override
  Room? getRoomById(String roomId) => roomId == _roomId ? room : null;
}

class _Router extends Fake implements GoRouter {
  final calls = <Object>[];

  @override
  void go(String location, {Object? extra}) => calls.add(location);
}

class _Matrix extends MatrixState {
  @override
  Client client;

  _Matrix(this.client);

  @override
  void setActiveClient(Client? selected) => client = selected!;
}

void main() {
  for (final membership in [Membership.join, Membership.invite]) {
    test(
      'opens the payload account before navigation for $membership',
      () async {
        final target = _Client('second', _Room(membership));
        final router = _Router();
        await notificationTap(
          NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            payload: NotificationPushPayload(
              target.clientName,
              _roomId,
              null,
            ).toString(),
          ),
          clients: [_Client('first'), target],
          router: router,
          onOpenRoom: (client, id) => router.calls.add((client, id)),
        );

        expect(router.calls, [
          (target, _roomId),
          membership == Membership.invite ? '/rooms' : '/rooms/$_roomId',
        ]);
      },
    );
  }

  test('switches when the active account has only an invite', () {
    final matrix = _Matrix(_Client('first', _Room(Membership.invite)));
    final target = _Client('second');
    matrix.activateClientForRoom(target, _roomId);
    expect(matrix.client, same(target));
  });

  test('keeps the active account for a shared joined room', () {
    final active = _Client('first', _Room(Membership.join));
    final matrix = _Matrix(active);
    matrix.activateClientForRoom(_Client('second'), _roomId);
    expect(matrix.client, same(active));
  });
}
