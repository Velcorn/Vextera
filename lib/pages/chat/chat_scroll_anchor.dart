import 'package:material_ui/material_ui.dart';

int? preCenterChildIndex(int? index, int newEventCount) {
  if (index == null || index < 0 || index >= newEventCount) return null;
  return newEventCount - 1 - index;
}

class ScrollAnchorWaiter {
  bool _pending = false;
  late ScrollController _controller;
  late ScrollPosition _position;
  late bool Function() _canRun;
  late VoidCallback _onIdle;

  void wait(
    ScrollController controller, {
    required bool Function() canRun,
    required VoidCallback onIdle,
  }) {
    _controller = controller;
    _position = controller.position;
    _canRun = canRun;
    _onIdle = onIdle;
    if (!_pending) _schedule();
  }

  void _schedule() {
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback(_check);
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _check(Duration _) {
    _pending = false;
    if (!_canRun() || !_controller.positions.contains(_position)) return;
    if (_position.isScrollingNotifier.value) {
      _schedule();
      return;
    }
    _onIdle();
  }
}
