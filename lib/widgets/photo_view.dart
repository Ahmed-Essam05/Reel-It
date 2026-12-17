import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/thumbnail_cache.dart';
import 'zoomable_video.dart';

/// Keep the fitted frame in place until its higher resolution replacement is ready.
class PhotoView extends StatefulWidget {
  const PhotoView({
    super.key,
    required this.asset,
    required this.blur,
    required this.hidden,
    required this.current,
    required this.onReady,
    required this.onZoom,
  });
  final AssetEntity asset;
  final bool blur, hidden, current;
  final VoidCallback? onReady;
  final ValueChanged<bool>? onZoom;
  @override
  State<PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<PhotoView> {
  Uint8List? _base, _detail;
  bool _failed = false, _zoomed = false, _ready = false;
  int _size = 0, _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size =
        (MediaQuery.sizeOf(context).longestSide *
                MediaQuery.devicePixelRatioOf(context))
            .round()
            .clamp(720, 2048);
    if (_size != size) {
      if (_size != 0) _release();
      _size = size;
      _base = ThumbnailCache.shared.peek(widget.asset, 720);
      _load();
    }
  }

  @override
  void didUpdateWidget(PhotoView old) {
    super.didUpdateWidget(old);
    if (old.asset.modifiedDateSecond != widget.asset.modifiedDateSecond) {
      _release();
      _load();
    }
    if (!widget.current && old.current) {
      _ready = false;
      _zoom(false);
    }
  }

  void _release() {
    _request++;
    if (_base != null) {
      final image = MemoryImage(_base!);
      image.evict();
      ResizeImage(image, width: 240).evict();
    }
    if (_detail != null) MemoryImage(_detail!).evict();
    _base = _detail = null;
    _ready = _zoomed = false;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  Future<void> _load({bool detail = false}) async {
    final request = ++_request;
    Uint8List? bytes;
    try {
      bytes = await ThumbnailCache.shared.load(
        widget.asset,
        detail ? 3072 : _size,
      );
    } catch (_) {
      // Keep the fitted frame on detail errors. Otherwise show Retry.
    }
    if (!mounted || request != _request) return;
    setState(() {
      if (detail) {
        if (_zoomed) _detail = bytes;
      } else {
        if (bytes != null && bytes.isNotEmpty) _base = bytes;
        _failed = _base == null;
      }
    });
  }

  void _zoom(bool value) {
    if (_zoomed == value) return;
    _zoomed = value;
    if (widget.current) widget.onZoom?.call(value);
    if (value) {
      if (widget.asset.width > _size || widget.asset.height > _size) {
        _load(detail: true);
      }
    } else if (_detail != null) {
      MemoryImage(_detail!).evict();
      setState(() => _detail = null);
    }
  }

  Widget _retry() => Center(
    child: TextButton(
      onPressed: () {
        setState(() {
          _failed = false;
          _release();
        });
        _load();
      },
      child: const Text('Photo unavailable. Retry'),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (_failed) return _retry();
    final bytes = _base;
    if (bytes == null) return const Center(child: CircularProgressIndicator());
    final asset = widget.asset;
    final ratio = asset.width > 0 && asset.height > 0
        ? asset.orientatedWidth / asset.orientatedHeight
        : 1.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.blur && ratio > 1)
          ClipRect(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Image.memory(
                bytes,
                cacheWidth: 240,
                fit: BoxFit.cover,
                color: Colors.black54,
                colorBlendMode: BlendMode.srcOver,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ZoomableVideo(
          key: ValueKey(widget.current),
          aspectRatio: ratio,
          hideOverlays: widget.hidden,
          onTwoFingerTap: () {},
          onZoomChanged: _zoom,
          child: Image.memory(
            _detail ?? bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            frameBuilder: (_, child, frame, _) {
              if (frame != null && widget.current && !_ready) {
                _ready = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && widget.current && _ready) {
                    widget.onReady?.call();
                  }
                });
              }
              return child;
            },
            errorBuilder: (_, _, _) => _retry(),
          ),
        ),
      ],
    );
  }
}
