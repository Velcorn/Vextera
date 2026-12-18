import 'dart:async';
import 'dart:convert';

import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OwnRoomActivity {
  static const _types = {
    EventTypes.Message,
    EventTypes.Sticker,
    EventTypes.Reaction,
    EventTypes.Encrypted,
  };

  final SharedPreferences _preferences;
  final _activity = <String, Map<String, int>>{};
  final _subscriptions = <String, StreamSubscription<Event>>{};
  final _pending = <String>{};
  Timer? _timer;

  OwnRoomActivity(this._preferences);

  String _key(String userId) =>
      'own_room_activity_${Uri.encodeComponent(userId)}';

  Map<String, int> _rooms(String userId) => _activity[userId] ??= _load(userId);

  Map<String, int> _load(String userId) {
    final raw = _preferences.getString(_key(userId));
    if (raw == null) return {};
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic>) {
        return {
          for (final entry in data.entries)
            if (entry.value case final int ms) entry.key: ms,
        };
      }
    } on FormatException {
      return {};
    }
    return {};
  }

  void register(Client client, String name) {
    _subscriptions[name] ??= client.onTimelineEvent.stream.listen(
      (event) => _record(client, event),
    );
  }

  void _record(Client client, Event event) {
    final userId = client.userID;
    if (userId == null ||
        event.senderId != userId ||
        !_types.contains(event.type)) {
      return;
    }
    final rooms = _rooms(userId);
    final roomId = event.room.id;
    final ms = event.originServerTs.millisecondsSinceEpoch;
    final previous = rooms[roomId];
    if (previous != null && previous >= ms) return;

    rooms[roomId] = ms;
    _pending.add(userId);
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), _flush);
  }

  void _flush() {
    for (final userId in _pending) {
      unawaited(
        _preferences.setString(_key(userId), jsonEncode(_activity[userId])),
      );
    }
    _pending.clear();
  }

  DateTime? lastActivity(Room room) {
    final userId = room.client.userID;
    if (userId == null) return null;
    final ms = _rooms(userId)[room.id];
    final stored = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    final event = room.lastEvent;
    if (event != null &&
        event.senderId == userId &&
        _types.contains(event.type) &&
        (stored == null || event.originServerTs.isAfter(stored))) {
      return event.originServerTs;
    }
    return stored;
  }

  void cancel(String name) {
    unawaited(_subscriptions.remove(name)?.cancel());
  }

  void dispose() {
    for (final subscription in _subscriptions.values) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _timer?.cancel();
    _flush();
  }
}
