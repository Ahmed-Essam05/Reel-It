import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// At fit scale the outer vertical PageView owns one-finger drags.
/// Accept both pointers together before either can turn into a page swipe.
class _PinchRecognizer extends ScaleGestureRecognizer {
  bool zoomed = false;

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && pointerCount == 1 && !zoomed) return;
    super.handleEvent(event);
    if (event is PointerDownEvent && pointerCount == 2) {
      resolve(GestureDisposition.accepted);
    }
  }
}

class ZoomableVideo extends StatefulWidget {
  const ZoomableVideo({
    super.key,
    required this.child,
    required this.aspectRatio,
    required this.hideOverlays,
    required this.onTwoFingerTap,
    this.onZoomChanged,
    this.canZoom = true,
  });

  final Widget child;
  final double aspectRatio;
  final bool hideOverlays;
  final bool canZoom;
  final VoidCallback onTwoFingerTap;
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<ZoomableVideo> createState() => _ZoomableVideoState();
}

class _ZoomableVideoState extends State<ZoomableVideo> {
  // The pinch recognizer owns both pointers in Flutter's gesture arena.
  // Only a short overlapping pair with no significant motion is a tap.
  final _touches = <int, Offset>{};
  final _positions = <int, Offset>{};
  Duration _firstDown = Duration.zero;
  bool _possibleTap = false;
  bool _paired = false;

  void _down(PointerDownEvent event) {
    if (_touches.isEmpty) {
      _firstDown = event.timeStamp;
      _possibleTap = true;
      _paired = false;
    } else if (_paired || (event.timeStamp - _firstDown).inMilliseconds > 175) {
      _possibleTap = false;
    } else {
      _paired = true;
    }
    _touches[event.pointer] = event.localPosition;
    _positions[event.pointer] = event.localPosition;
  }

  void _move(PointerEvent event) {
    if (!_possibleTap) return;
    final start = _touches[event.pointer];
    if (start != null && (event.localPosition - start).distance > 9) {
      _possibleTap = false;
      return;
    }
    _positions[event.pointer] = event.localPosition;
    // A small pinch can move each finger less than the tap tolerance
    // while changing their separation by much more.
    if (_touches.length == 2) {
      final initial = _touches.values.first - _touches.values.last;
      final current = _positions.values.first - _positions.values.last;
      if ((current - initial).distance > 9) _possibleTap = false;
    }
  }

  void _up(PointerEvent event) {
    _move(event);
    if (event is PointerCancelEvent) _possibleTap = false;
    _touches.remove(event.pointer);
    _positions.remove(event.pointer);
    if (_touches.isNotEmpty) return;
    if (_paired &&
        _possibleTap &&
        (event.timeStamp - _firstDown).inMilliseconds <= 320) {
      widget.onTwoFingerTap();
    }
  }

  bool _settling = false;
  double _scale = 1;
  double _startScale = 1;
  Offset _offset = Offset.zero;
  Offset _anchor = Offset.zero;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final center = size.center(Offset.zero);
        final video = applyBoxFit(
          BoxFit.contain,
          Size(widget.aspectRatio, 1),
          size,
        ).destination;
        return Stack(
          fit: StackFit.expand,
          children: [
            Listener(
              onPointerDown: _down,
              onPointerMove: _move,
              onPointerCancel: _up,
              onPointerUp: _up,
              child: RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  _PinchRecognizer:
                      GestureRecognizerFactoryWithHandlers<_PinchRecognizer>(
                        _PinchRecognizer.new,
                        (recognizer) {
                          recognizer
                            ..zoomed = _scale > 1
                            ..onStart = (details) {
                              _settling = false;
                              _startScale = _scale;
                              _anchor =
                                  (details.localFocalPoint - center - _offset) /
                                  _scale;
                            }
                            ..onUpdate = (details) {
                              if (!widget.canZoom ||
                                  (_paired && _possibleTap)) {
                                return;
                              }
                              final scale = (_startScale * details.scale).clamp(
                                1.0,
                                5.0,
                              );
                              final offset =
                                  details.localFocalPoint -
                                  center -
                                  _anchor * scale;
                              final dx =
                                  (video.width * scale - size.width).clamp(
                                    0.0,
                                    double.infinity,
                                  ) /
                                  2;
                              final dy =
                                  (video.height * scale - size.height).clamp(
                                    0.0,
                                    double.infinity,
                                  ) /
                                  2;
                              if ((_scale > 1) != (scale > 1)) {
                                widget.onZoomChanged?.call(scale > 1);
                              }
                              setState(() {
                                _settling = scale == 1 && _scale > 1;
                                _scale = scale;
                                _offset = Offset(
                                  offset.dx.clamp(-dx, dx),
                                  offset.dy.clamp(-dy, dy),
                                );
                              });
                            };
                        },
                      ),
                },
                child: ClipRect(
                  child: AnimatedContainer(
                    duration: _settling
                        ? const Duration(milliseconds: 160)
                        : Duration.zero,
                    curve: Curves.easeOut,
                    transformAlignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
                      ..scaleByDouble(_scale, _scale, 1, 1),
                    child: widget.child,
                  ),
                ),
              ),
            ),
            if (_scale > 1 && !widget.hideOverlays)
              Positioned(
                left: 12,
                top: MediaQuery.paddingOf(context).top + 64,
                child: ActionChip(
                  label: Text('Reset zoom · ${_scale.toStringAsFixed(1)}×'),
                  onPressed: () => setState(() {
                    widget.onZoomChanged?.call(false);
                    _settling = true;
                    _scale = 1;
                    _offset = Offset.zero;
                  }),
                ),
              ),
          ],
        );
      },
    );
  }
}
