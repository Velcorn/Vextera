import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:matrix/matrix.dart';

class PinnedEventsNotifier extends ChangeNotifier {
  final List<String> Function() getIds;
  final Future<Event?> Function(String) loadEvent;
  final _cache = <String, Event?>{};
  StreamSubscription<void>? _subscription;
  int _generation = 0;
  bool _disposed = false;
  List<Event> _events = const [];
  List<Event> get events => _events;

  PinnedEventsNotifier({
    required this.getIds,
    required this.loadEvent,
    Stream<void>? changes,
  }) {
    _subscription = changes?.listen((_) => refresh());
  }

  // A sync redaction may update a different instance than the cached event.
  void markRedacted(String id) {
    if (_cache.containsKey(id) || getIds().contains(id)) _cache[id] = null;
  }

  Future<Event?> _load(String id, int generation) async {
    if (_cache.containsKey(id)) return _cache[id];
    try {
      final event = await loadEvent(id);
      if (_cache.containsKey(id)) return _cache[id];
      if (generation == _generation && event?.type != EventTypes.Encrypted) {
        _cache[id] = event;
      }
      return event;
    } catch (error, stack) {
      Logs().w('Unable to load pinned event $id', error, stack);
      return null;
    }
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final generation = ++_generation;
    final ids = getIds().toSet();
    final loaded = await Future.wait(ids.map((id) => _load(id, generation)));
    if (generation != _generation) return;
    final live = loaded.whereType<Event>().where((event) => !event.redacted);
    final next = List<Event>.unmodifiable(live);
    if (listEquals(_events, next)) return;
    _events = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _subscription?.cancel();
    super.dispose();
  }
}
