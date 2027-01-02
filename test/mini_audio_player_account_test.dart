import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';

import 'package:extera_next/widgets/background_audio_player.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/mini_audio_player.dart';

class _Database extends Fake implements DatabaseApi {}

class _Matrix extends MatrixState {
  @override
  Client client = Client('active', database: _Database());

  @override
  void setActiveClient(Client? selected) => client = selected!;
}

class _Player extends BackgroundAudioPlayerState {
  @override
  final Event playingEvent;

  _Player(this.playingEvent) {
    trackNotifier.value = AudioTrackInfo(
      id: playingEvent.eventId,
      title: 'Voice message',
    );
    statusNotifier.value = BackgroundAudioStatus.playing;
  }
}

class _Router extends Fake implements GoRouter {
  final _Matrix matrix;
  _Router(this.matrix);

  final calls = <(String, String)>[];

  @override
  void go(String location, {Object? extra}) =>
      calls.add((matrix.client.clientName, location));
}

void main() {
  for (final threaded in [false, true]) {
    testWidgets(
      'selects the voice message account before opening ${threaded ? 'a thread' : 'a room'}',
      (tester) async {
        final matrix = _Matrix();
        final router = _Router(matrix);
        final source = Client('source', database: _Database());
        final room = Room(
          id: const RoomId('!voice:example.org'),
          client: source,
        );
        final event = Event(
          room: room,
          type: EventTypes.Message,
          senderId: const UserId('@alice:example.org'),
          eventId: const EventId(r'$voice'),
          originServerTs: DateTime.utc(2027),
          content: {
            'msgtype': 'm.audio',
            if (threaded)
              'm.relates_to': {
                'rel_type': RelationshipTypes.thread,
                'event_id': r'$root',
              },
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            home: InheritedGoRouter(
              goRouter: router,
              child: MultiProvider(
                providers: [
                  Provider<MatrixState>.value(value: matrix),
                  Provider<BackgroundAudioPlayerState>.value(
                    value: _Player(event),
                  ),
                ],
                child: const Scaffold(body: MiniAudioPlayer()),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Voice message'));
        final path = threaded ? r'/threads/$root' : '';
        expect(router.calls, [
          (source.clientName, '/rooms/${room.id}$path?event=${event.eventId}'),
        ]);
      },
    );
  }
}
