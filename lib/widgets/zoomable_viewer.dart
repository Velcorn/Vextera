import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/themes.dart';

class ZoomableViewer extends StatefulWidget {
  final Widget child;
  final ValueChanged<bool>? onZoomStatusChanged;
  final GestureScaleEndCallback? onInteractionEnd;
  final GestureTapUpCallback? onSecondaryTapUp;

  const ZoomableViewer({
    super.key,
    required this.child,
    this.onZoomStatusChanged,
    this.onInteractionEnd,
    this.onSecondaryTapUp,
  });

  @override
  State<ZoomableViewer> createState() => _ZoomableViewerState();
}

class _ZoomableViewerState extends State<ZoomableViewer>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  final _pointers = <int>{};
  late final AnimationController _animation;
  late Matrix4Tween _tween;
  late Offset _tap;
  bool _locked = false;

  double get _scale => _transform.value.getMaxScaleOnAxis();

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: FluffyThemes.animationDuration,
    )..addListener(_animate);
    _transform.addListener(_updateLock);
  }

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _updateLock() {
    final locked =
        _pointers.length >= 2 ||
        _scale > 1.01 ||
        (_animation.isAnimating && _tween.end!.getMaxScaleOnAxis() > 1);
    if (_locked == locked) return;
    _locked = locked;
    widget.onZoomStatusChanged?.call(locked);
  }

  void _pointerDown(PointerDownEvent event) {
    _animation.stop();
    _pointers.add(event.pointer);
    _updateLock();
  }

  void _pointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.isEmpty && !_animation.isAnimating && _scale <= 1.01) {
      _transform.value = Matrix4.identity();
    }
    _updateLock();
  }

  void _animate() {
    final t = FluffyThemes.animationCurve.transform(_animation.value);
    _transform.value = _tween.transform(t);
  }

  void _doubleTap() {
    final viewport = context.findRenderObject()! as RenderBox;
    final point = viewport.globalToLocal(_tap);
    final scene = _transform.toScene(point);
    final scale = const [
      2.5,
      5.0,
    ].firstWhere((level) => level > _scale + 0.01, orElse: () => 1.0);
    final offset = point - scene * scale;
    final min = viewport.size * (1 - scale);
    final target = Matrix4.identity()
      ..setTranslationRaw(
        offset.dx.clamp(min.width, 0.0),
        offset.dy.clamp(min.height, 0.0),
        0,
      )
      ..scaleByDouble(scale, scale, scale, 1);
    if (_animation.duration == Duration.zero) {
      _transform.value = target;
      return;
    }
    _tween = Matrix4Tween(begin: _transform.value, end: target);
    _animation.forward(from: 0);
    _updateLock();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _pointerDown,
    onPointerUp: _pointerEnd,
    onPointerCancel: _pointerEnd,
    child: InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: 10,
      onInteractionEnd: widget.onInteractionEnd,
      child: Center(
        child: GestureDetector(
          onTap: () {},
          onDoubleTapDown: (details) => _tap = details.globalPosition,
          onDoubleTap: _doubleTap,
          onSecondaryTapUp: widget.onSecondaryTapUp,
          child: widget.child,
        ),
      ),
    ),
  );
}
