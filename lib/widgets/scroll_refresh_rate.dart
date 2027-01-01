import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Request a faster Android display mode only while a list is moving.
class ScrollRefreshRate extends StatefulWidget {
  final Widget child;

  const ScrollRefreshRate({super.key, required this.child});

  @override
  State<ScrollRefreshRate> createState() => _ScrollRefreshRateState();
}

class _ScrollRefreshRateState extends State<ScrollRefreshRate> {
  static const _channel = OptionalMethodChannel('xyz.extera.next/scroll');
  static int _activeLists = 0;
  bool _scrolling = false;

  void _setScrolling(bool active) {
    if (_scrolling == active) return;
    _scrolling = active;
    _activeLists += active ? 1 : -1;
    if (_activeLists == (active ? 1 : 0)) {
      _channel.invokeMethod<void>('setScrolling', active);
    }
  }

  @override
  void dispose() {
    _setScrolling(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return widget.child;
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.vertical) {
          if (notification is ScrollStartNotification) _setScrolling(true);
          if (notification is ScrollEndNotification) _setScrolling(false);
        }
        return false;
      },
      child: widget.child,
    );
  }
}
