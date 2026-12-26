import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ChatDrafts extends ChangeNotifier {
  final SharedPreferences _preferences;
  final _pending = <String, String>{};
  final _timers = <String, Timer>{};
  final _migratingLegacyKeys = <String>{};

  ChatDrafts(this._preferences);

  String _key(String userId, String roomId) =>
      'draft_by_account_${Uri.encodeComponent(userId)}/$roomId';

  String _draftKey(String userId, String roomId, String? threadRootEventId) {
    final key = _key(userId, roomId);
    return threadRootEventId == null
        ? key
        : '$key/thread/${Uri.encodeComponent(threadRootEventId)}';
  }

  String? textFor(String userId, String roomId, {String? threadRootEventId}) {
    final key = _draftKey(userId, roomId, threadRootEventId);
    final text = _pending[key] ?? _preferences.getString(key);
    if (threadRootEventId != null || text != null) return text;

    // Legacy drafts have no owner. The first lookup claims the draft.
    final legacyKey = 'draft_$roomId';
    final legacyText = _preferences.getString(legacyKey);
    if (legacyText == null || !_migratingLegacyKeys.add(legacyKey)) return null;

    unawaited(_migrate(legacyKey, key, legacyText));
    return legacyText;
  }

  Future<void> _migrate(String legacyKey, String key, String text) async {
    try {
      if (await _preferences.setString(key, text)) {
        await _preferences.remove(legacyKey);
      }
    } finally {
      _migratingLegacyKeys.remove(legacyKey);
    }
  }

  bool hasDraft(String userId, String roomId) =>
      textFor(userId, roomId)?.trim().isNotEmpty ?? false;

  void update(
    String userId,
    String roomId,
    String text, {
    String? threadRootEventId,
  }) {
    final hadDraft =
        textFor(
          userId,
          roomId,
          threadRootEventId: threadRootEventId,
        )?.trim().isNotEmpty ??
        false;
    final key = _draftKey(userId, roomId, threadRootEventId);
    _pending[key] = text;
    _timers[key]?.cancel();
    _timers[key] = Timer(
      const Duration(milliseconds: 500),
      () => _persist(key),
    );
    if (hadDraft != text.trim().isNotEmpty) notifyListeners();
  }

  void _persist(String key) {
    _timers.remove(key)?.cancel();
    final text = _pending.remove(key);
    if (text == null) return;
    unawaited(
      text.isEmpty
          ? _preferences.remove(key)
          : _preferences.setString(key, text),
    );
  }

  @override
  void dispose() {
    for (final key in _pending.keys.toList()) {
      _persist(key);
    }
    super.dispose();
  }
}
