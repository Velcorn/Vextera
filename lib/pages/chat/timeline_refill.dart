import 'dart:async';

import 'package:matrix/matrix.dart';

class TimelineRefill {
  TimelineRefill({
    required this.load,
    required this.isLoading,
    required this.contains,
    required this.oldestId,
    required this.canLoad,
    required this.onComplete,
  });

  final Future<void> Function() load;
  final bool Function() isLoading;
  final bool Function(String) contains;
  final String? Function() oldestId;
  final bool Function() canLoad;
  final void Function() onComplete;

  Timer? _deadline;
  String? _pending;
  bool _disposed = false;
  bool get active => _deadline != null;

  void start(String target) {
    if (_disposed) return;
    _pending = target;
    if (active) return;
    final deadline = Timer(const Duration(seconds: 15), _timeout);
    _deadline = deadline;
    unawaited(_run(deadline));
  }

  Future<void> _run(Timer deadline) async {
    while (deadline.isActive && _pending != null) {
      // Let the SDK's later onSync listener prune the timeline first.
      await Future<void>.delayed(Duration.zero);
      if (!deadline.isActive) return;
      final target = _pending!;
      _pending = null;
      try {
        for (var i = 0; i < 5; i++) {
          while (deadline.isActive && _pending == null && isLoading()) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          if (!deadline.isActive ||
              _pending != null ||
              contains(target) ||
              !canLoad()) {
            break;
          }
          final before = oldestId();
          await load();
          if (!deadline.isActive || _pending != null || oldestId() == before) {
            break;
          }
        }
      } catch (e, s) {
        Logs().w('Failed to refill timeline', e, s);
      }
    }
    if (deadline.isActive) _finish();
  }

  void _timeout() {
    Logs().w('Timeline refill timed out');
    _finish();
  }

  void _finish() {
    cancel();
    onComplete();
  }

  void cancel() {
    _deadline?.cancel();
    _deadline = null;
    _pending = null;
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}
