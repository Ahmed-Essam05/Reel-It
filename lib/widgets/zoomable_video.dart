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
    this.onZoomChanged,
  });

  final Widget child;
  final double aspectRatio;
  final bool hideOverlays;
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<ZoomableVideo> createState() => _ZoomableVideoState();
}

class _ZoomableVideoState extends State<ZoomableVideo> {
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
            RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                _PinchRecognizer:
                    GestureRecognizerFactoryWithHandlers<_PinchRecognizer>(
                      _PinchRecognizer.new,
                      (recognizer) {
                        recognizer
                          ..zoomed = _scale > 1
                          ..onStart = (details) {
                            _startScale = _scale;
                            _anchor =
                                (details.localFocalPoint - center - _offset) /
                                _scale;
                          }
                          ..onUpdate = (details) {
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
                child: Transform.translate(
                  offset: _offset,
                  child: Transform.scale(scale: _scale, child: widget.child),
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
