import 'dart:async';
import 'dart:convert';

import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:extera_next/pages/chat_details/shared_media/shared_media_history.dart';

const _eventsTable = 'vextera_shared_media';
const _stateTable = 'vextera_shared_media_state';

typedef _Progress = ({String? nextBatch, bool reachedStart, int? newestTs});

class SharedMediaIndex {
  static final _inMemoryRooms = Expando<SharedMediaIndex>();
  static final _persistedRooms = Expando<WeakReference<SharedMediaIndex>>();
  static final _storage = Expando<_SharedMediaStorage>();

  final Room _room;
  final _SharedMediaStorage? _store;
  final int? _generation;
  final _events = <String, Event>{};
  final _redacted = <String>{};
  _Progress? _progress;
  bool _loaded = false;
  Future<void> _pending = Future.value();

  factory SharedMediaIndex(Room room) {
    final database = room.client.database;
    final db = database is MatrixSdkDatabase ? database.database : null;
    if (db == null) {
      return _inMemoryRooms[room] ??= SharedMediaIndex._(room, null);
    }
    final store = _storage[db] ??= _SharedMediaStorage(db);
    final existing = _persistedRooms[room]?.target;
    if (existing != null &&
        identical(existing._store, store) &&
        existing._generation == store.generation) {
      return existing;
    }
    final index = SharedMediaIndex._(room, store);
    _persistedRooms[room] = WeakReference(index);
    return index;
  }

  SharedMediaIndex._(this._room, this._store)
    : _generation = _store?.generation;

  static Future<void> clearDatabase(Database db) =>
      (_storage[db] ??= _SharedMediaStorage(db)).clear();

  Iterable<Event> get events => _events.values;
  bool get reachedStart => _progress?.reachedStart ?? false;

  Future<void> load() => _run(_load);
  Future<void> catchUp() => _run(_catchUp);
  Future<void> loadOlder() => _run(_loadOlder);

  Future<void> _run(Future<void> Function() action) async {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    await previous;
    try {
      await action();
    } finally {
      done.complete();
    }
  }

  Future<void> _load() async {
    if (_loaded) return;
    final store = _store;
    if (store != null) {
      await store.prepare();
      final rows = await store.db.query(
        _eventsTable,
        where: 'room_id = ?',
        whereArgs: [_room.id],
      );
      final states = await store.db.query(
        _stateTable,
        where: 'room_id = ?',
        whereArgs: [_room.id],
      );
      _events.clear();
      _redacted.clear();
      for (final row in rows) {
        final id = row['event_id'] as String;
        final json = row['json'] as String?;
        if (json == null) {
          _redacted.add(id);
        } else {
          _events[id] = Event.fromJson(jsonDecode(json), _room);
        }
      }
      final state = states.singleOrNull;
      if (state != null) {
        _progress = (
          nextBatch: state['next_batch'] as String?,
          reachedStart: state['reached_start'] == 1,
          newestTs: state['newest_ts'] as int?,
        );
      }
    }
    _loaded = true;
  }

  Future<void> _catchUp() async {
    final saved = _progress;
    final cutoff = saved?.newestTs;
    var newestTs = cutoff;
    String? batch;
    do {
      final page = await _search(batch);
      for (final event in page.events) {
        final ts = event.originServerTs.millisecondsSinceEpoch;
        if (newestTs == null || ts > newestTs) newestTs = ts;
      }
      final searchedUntil = page.searchedUntil?.millisecondsSinceEpoch;
      final complete =
          page.nextBatch == null ||
          page.nextBatch == saved?.nextBatch ||
          (cutoff != null && searchedUntil != null && searchedUntil <= cutoff);
      // Advance the catch-up watermark only after reaching the previous one.
      final progress = saved == null
          ? (
              nextBatch: page.nextBatch,
              reachedStart: page.nextBatch == null,
              newestTs: newestTs ?? searchedUntil,
            )
          : complete
          ? (
              nextBatch: saved.nextBatch,
              reachedStart: saved.reachedStart,
              newestTs: newestTs ?? searchedUntil,
            )
          : null;
      await _apply(page.events, progress);
      batch = page.nextBatch;
      if (saved == null || complete) return;
    } while (batch != null);
  }

  Future<void> _loadOlder() async {
    final saved = _progress;
    if (saved == null || saved.reachedStart) return;
    final page = await _search(saved.nextBatch);
    await _apply(page.events, (
      nextBatch: page.nextBatch,
      reachedStart: page.nextBatch == null,
      newestTs: saved.newestTs,
    ));
  }

  Future<({List<Event> events, String? nextBatch, DateTime? searchedUntil})>
  _search(String? batch) async {
    final page = await _room.searchEvents(
      searchFunc: _matches,
      nextBatch: batch,
      limit: sharedMediaPageSize,
      includeEventTypes: const {
        EventTypes.Message,
        EventTypes.Encrypted,
        EventTypes.Redaction,
      },
    );
    if (batch != null && page.nextBatch == batch) {
      throw StateError('Shared media history cursor did not advance');
    }
    return page;
  }

  static bool _matches(Event event) =>
      event.type == EventTypes.Redaction ||
      event.redacted ||
      isSharedMediaEvent(event);

  Future<void> _apply(List<Event> events, _Progress? progress) async {
    final removed = <String>{};
    final added = <String, Event>{};
    for (final event in events) {
      if (event.type == EventTypes.Redaction) {
        final target = event.redacts ?? event.content.tryGet<String>('redacts');
        if (target != null) removed.add(target);
      } else if (event.redacted) {
        removed.add(event.eventId);
      } else {
        added[event.eventId] = event;
      }
    }
    added.removeWhere(
      (id, _) => removed.contains(id) || _redacted.contains(id),
    );

    final store = _store;
    if (store != null) {
      await store.db.transaction((txn) async {
        if (_generation != store.generation) {
          throw StateError('Shared media session was cleared');
        }
        final batch = txn.batch();
        for (final event in added.values) {
          batch.insert(_eventsTable, {
            'room_id': _room.id,
            'event_id': event.eventId,
            'ts': event.originServerTs.millisecondsSinceEpoch,
            'json': jsonEncode(event.toJson()),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        for (final id in removed) {
          // A tombstone prevents older pages from restoring a redacted event.
          batch.insert(_eventsTable, {
            'room_id': _room.id,
            'event_id': id,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        if (progress != null) {
          batch.insert(_stateTable, {
            'room_id': _room.id,
            'next_batch': progress.nextBatch,
            'reached_start': progress.reachedStart ? 1 : 0,
            'newest_ts': progress.newestTs,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
      });
    }
    _events.addAll(added);
    removed.forEach(_events.remove);
    _redacted.addAll(removed);
    if (progress != null) _progress = progress;
  }
}

class _SharedMediaStorage {
  final Database db;
  Future<void>? _ready;
  int generation = 0;

  _SharedMediaStorage(this.db);

  Future<void> prepare() async {
    final ready = _ready ??= _createTables();
    try {
      await ready;
    } catch (_) {
      if (identical(_ready, ready)) _ready = null;
      rethrow;
    }
  }

  Future<void> _createTables() async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_eventsTable (
        room_id TEXT, event_id TEXT, ts INTEGER, json TEXT,
        PRIMARY KEY (room_id, event_id)
      )
    ''');
    batch.execute('''
      CREATE TABLE IF NOT EXISTS $_stateTable (
        room_id TEXT PRIMARY KEY, next_batch TEXT,
        reached_start INTEGER, newest_ts INTEGER
      )
    ''');
    await batch.commit(noResult: true);
  }

  Future<void> clear() async {
    generation++;
    _ready = null;
    final batch = db.batch();
    batch.execute('DROP TABLE IF EXISTS $_eventsTable');
    batch.execute('DROP TABLE IF EXISTS $_stateTable');
    await batch.commit(noResult: true);
  }
}
