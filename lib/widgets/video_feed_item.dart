import 'dart:async';
import 'dart:typed_data';

import 'zoomable_video.dart';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../services/video_library_service.dart';
import '../services/thumbnail_cache.dart';

/// Full-screen TikTok-style player tile for a single local video.
class VideoFeedItem extends StatefulWidget {
  const VideoFeedItem({
    super.key,
    required this.asset,
    required this.controller,
    required this.isLiked,
    required this.isSaved,
    required this.isPaused,
    required this.hideOverlays,
    required this.onTogglePlayPause,
    required this.onRevealOverlays,
    required this.onToggleLike,
    required this.onDoubleTapLike,
    this.edgeSeek = true,
    this.playbackSpeed = 1,
    this.onZoomChanged,
    this.onRetry,
    this.onSave,
    this.onShare,
    this.onInfo,
    this.onDelete,
  });

  final AssetEntity asset;
  final VideoPlayerController? controller;
  final bool isLiked;
  final bool isSaved;
  final bool isPaused;
  final bool hideOverlays;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onRevealOverlays;
  final VoidCallback onToggleLike;
  final VoidCallback onDoubleTapLike;
  final ValueChanged<bool>? onZoomChanged;
  final bool edgeSeek;
  final double playbackSpeed;
  final VoidCallback? onRetry;
  final VoidCallback? onSave;
  final VoidCallback? onShare;
  final VoidCallback? onInfo;
  final VoidCallback? onDelete;

  @override
  State<VideoFeedItem> createState() => _VideoFeedItemState();
}

class _VideoFeedItemState extends State<VideoFeedItem> {
  double _tapX = 0.5;
  int _seekDirection = 0;
  Timer? _seekTimer;

  @override
  void dispose() {
    _seekTimer?.cancel();
    super.dispose();
  }

  bool _showHeartBurst = false;
  bool _isFastForwarding = false;

  @override
  void didUpdateWidget(covariant VideoFeedItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _isFastForwarding = false;
    }
  }

  void _setFastForward(bool enabled) {
    final controller = widget.controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (enabled == _isFastForwarding) return;
    controller.setPlaybackSpeed(enabled ? 2.0 : widget.playbackSpeed);
    if (enabled && !controller.value.isPlaying) {
      controller.play();
    } else if (!enabled && widget.isPaused && controller.value.isPlaying) {
      controller.pause();
    }
    setState(() => _isFastForwarding = enabled);
  }

  void _handleTap() {
    if (widget.hideOverlays) {
      widget.onRevealOverlays();
      return;
    }
    widget.onTogglePlayPause();
  }

  void _handleDoubleTap() {
    widget.onRevealOverlays();
    if (widget.edgeSeek && (_tapX < .25 || _tapX > .75)) {
      final player = widget.controller;
      if (player == null || !player.value.isInitialized) return;
      final direction = _tapX < .25 ? -1 : 1;
      final ms = (player.value.position.inMilliseconds + direction * 10000)
          .clamp(0, player.value.duration.inMilliseconds);
      player.seekTo(Duration(milliseconds: ms));
      setState(() => _seekDirection = direction);
      _seekTimer?.cancel();
      _seekTimer = Timer(const Duration(milliseconds: 550), () {
        setState(() => _seekDirection = 0);
      });
      return;
    }
    widget.onDoubleTapLike();
    setState(() => _showHeartBurst = true);
    Future<void>.delayed(const Duration(milliseconds: 550), () {
      if (mounted) {
        setState(() => _showHeartBurst = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final initialized = controller != null && controller.value.isInitialized;
    final thumbnail = initialized
        ? null
        : ThumbnailCache.shared.peek(widget.asset, 320);
    final title = widget.asset.title?.isNotEmpty == true
        ? widget.asset.title!
        : 'Local Video';

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _handleTap,
            onDoubleTapDown: (details) {
              _tapX = details.localPosition.dx / context.size!.width;
            },
            onDoubleTap: _handleDoubleTap,
            onLongPressStart: (_) => _setFastForward(true),
            onLongPressEnd: (_) => _setFastForward(false),
            onLongPressCancel: () => _setFastForward(false),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(color: Colors.black),
                if (thumbnail != null)
                  Image.memory(thumbnail, fit: BoxFit.contain),
                if (initialized)
                  ZoomableVideo(
                    onZoomChanged: widget.onZoomChanged,
                    hideOverlays: widget.hideOverlays,
                    aspectRatio: controller.value.aspectRatio,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: controller.value.aspectRatio > 0
                            ? controller.value.aspectRatio
                            : 9 / 16,
                        child: VideoPlayer(controller),
                      ),
                    ),
                  )
                else if (widget.onRetry != null)
                  Center(
                    child: TextButton(
                      onPressed: widget.onRetry,
                      child: const Text('Video unavailable. Retry'),
                    ),
                  )
                else
                  const Center(
                    child: CircularProgressIndicator(color: Colors.white54),
                  ),
              ],
            ),
          ),
        ),

        // Subtle bottom gradient for readable overlay text
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 180,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: widget.hideOverlays ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 250),
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
              ),
            ),
          ),
        ),

        if (_isFastForwarding)
          Positioned(
            top: MediaQuery.of(context).padding.top + 16,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.fast_forward_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                    SizedBox(width: 6),
                    Text(
                      '2x Speed',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

        if (widget.isPaused && !_isFastForwarding && !widget.hideOverlays)
          const IgnorePointer(
            child: Center(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 76,
                color: Colors.white70,
              ),
            ),
          ),

        if (_seekDirection != 0)
          IgnorePointer(
            child: Align(
              alignment: Alignment(_seekDirection * .65, 0),
              child: Chip(label: Text(_seekDirection == 1 ? '+10 s' : '−10 s')),
            ),
          ),
        if (_showHeartBurst)
          const IgnorePointer(
            child: Center(
              child: Icon(Icons.favorite, size: 96, color: Color(0xFFFF2C55)),
            ),
          ),

        // Right-side TikTok-style action column
        Positioned(
          right: 12,
          bottom: 42 + MediaQuery.of(context).padding.bottom,
          child: IgnorePointer(
            ignoring: widget.hideOverlays,
            child: AnimatedOpacity(
              opacity: widget.hideOverlays ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 250),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ActionButton(
                    icon: widget.isLiked
                        ? Icons.favorite
                        : Icons.favorite_border,
                    color: widget.isLiked
                        ? const Color(0xFFFF2C55)
                        : Colors.white,
                    label: widget.isLiked ? 'Liked' : 'Like',
                    onTap: widget.onToggleLike,
                  ),
                  if (widget.onSave != null) ...[
                    const SizedBox(height: 12),
                    _ActionButton(
                      icon: widget.isSaved
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      color: widget.isSaved
                          ? const Color(0xFFFFC107)
                          : Colors.white,
                      label: widget.isSaved ? 'Saved' : 'Save',
                      onTap: widget.onSave!,
                    ),
                  ],
                  if (widget.onShare != null) ...[
                    const SizedBox(height: 12),
                    _ActionButton(
                      icon: Icons.share_rounded,
                      color: Colors.white,
                      label: 'Share',
                      onTap: widget.onShare!,
                    ),
                  ],
                  if (widget.onInfo != null) ...[
                    const SizedBox(height: 12),
                    _ActionButton(
                      icon: Icons.info_outline_rounded,
                      color: Colors.white,
                      label: 'Info',
                      onTap: widget.onInfo!,
                    ),
                  ],
                  if (widget.onDelete != null) ...[
                    const SizedBox(height: 12),
                    _ActionButton(
                      icon: Icons.delete_outline_rounded,
                      color: Colors.white,
                      label: 'Delete',
                      onTap: widget.onDelete!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        // Bottom-left video caption (title only)
        Positioned(
          left: 16,
          right: 84,
          bottom: 32 + MediaQuery.of(context).padding.bottom,
          child: IgnorePointer(
            ignoring: widget.hideOverlays,
            child: AnimatedOpacity(
              opacity: widget.hideOverlays ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 250),
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
                ),
              ),
            ),
          ),
        ),

        if (initialized)
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.of(context).padding.bottom,
            child: IgnorePointer(
              ignoring: widget.hideOverlays,
              child: AnimatedOpacity(
                opacity: widget.hideOverlays ? 0.0 : 1.0,
                duration: const Duration(milliseconds: 250),
                child: _VideoScrubberBar(
                  asset: widget.asset,
                  controller: controller,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 28,
            color: color,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 8)],
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoScrubberBar extends StatefulWidget {
  const _VideoScrubberBar({required this.asset, required this.controller});

  final AssetEntity asset;
  final VideoPlayerController controller;

  @override
  State<_VideoScrubberBar> createState() => _VideoScrubberBarState();
}

class _VideoScrubberBarState extends State<_VideoScrubberBar> {
  static int _nextSession = 0;
  int? _session;
  bool _isScrubbing = false;
  double _dragFraction = 0.0;
  Uint8List? _previewFrameBytes;
  bool _fetchingFrame = false;
  int? _pendingFrameMs;

  @override
  void didUpdateWidget(covariant _VideoScrubberBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _closeSession();
      _isScrubbing = false;
      _previewFrameBytes = null;
      _pendingFrameMs = null;
    }
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (duration.inHours > 0) {
      return '${duration.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  void _closeSession() {
    final session = _session;
    _session = null;
    if (session != null) VideoLibraryService.endFrameSession(session);
  }

  @override
  void dispose() {
    _closeSession();
    super.dispose();
  }

  Future<void> _requestFrame(int positionMs) async {
    if (_fetchingFrame) {
      _pendingFrameMs = positionMs;
      return;
    }

    _fetchingFrame = true;
    var nextMs = positionMs;
    while (true) {
      final session = _session;
      if (session == null) break;
      final bytes = await VideoLibraryService.getVideoFrame(
        widget.asset.id,
        nextMs,
        session,
      );
      if (!mounted) {
        _fetchingFrame = false;
        return;
      }
      if (bytes != null && _session == session) {
        setState(() => _previewFrameBytes = bytes);
      }
      final queued = _pendingFrameMs;
      _pendingFrameMs = null;
      if (queued == null || !_isScrubbing) {
        break;
      }
      nextMs = queued;
    }
    _fetchingFrame = false;
  }

  void _updateScrub(double localDx, double width, Duration totalDuration) {
    if (width <= 0 || totalDuration <= Duration.zero) return;
    final fraction = (localDx / width).clamp(0.0, 1.0);
    setState(() => _dragFraction = fraction);

    final targetMs = (totalDuration.inMilliseconds * fraction).round();
    _requestFrame(targetMs);
  }

  void _startScrub(double localDx, double width, Duration totalDuration) {
    _closeSession();
    _session = ++_nextSession;
    setState(() {
      _isScrubbing = true;
      _previewFrameBytes = null;
    });
    _updateScrub(localDx, width, totalDuration);
  }

  void _endScrub(Duration totalDuration, {required bool commitSeek}) {
    if (!_isScrubbing) return;
    _closeSession();
    if (commitSeek && totalDuration > Duration.zero) {
      final target = Duration(
        milliseconds: (totalDuration.inMilliseconds * _dragFraction).round(),
      );
      widget.controller.seekTo(target);
    }
    _pendingFrameMs = null;
    setState(() {
      _isScrubbing = false;
      _previewFrameBytes = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final total = value.duration;
        final totalMs = total.inMilliseconds;
        final currentMs = value.position.inMilliseconds;
        final progress = _isScrubbing
            ? _dragFraction
            : (totalMs > 0 ? (currentMs / totalMs).clamp(0.0, 1.0) : 0.0);
        final previewTime = Duration(
          milliseconds: (totalMs * progress).round(),
        );
        final aspectRatio = value.aspectRatio > 0 ? value.aspectRatio : 9 / 16;

        return LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            const previewWidth = 92.0;
            final previewLeft = ((width * progress) - (previewWidth / 2)).clamp(
              12.0,
              (width - previewWidth - 12.0).clamp(12.0, width),
            );

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isScrubbing && total > Duration.zero)
                  Padding(
                    padding: EdgeInsets.only(left: previewLeft, bottom: 10),
                    child: Container(
                      width: previewWidth,
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white24),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 10),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 112,
                            child: Center(
                              child: _previewFrameBytes != null
                                  ? AspectRatio(
                                      aspectRatio: aspectRatio,
                                      child: Image.memory(
                                        _previewFrameBytes!,
                                        fit: BoxFit.cover,
                                        gaplessPlayback: true,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.movie_outlined,
                                      color: Colors.white38,
                                      size: 28,
                                    ),
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            color: Colors.black87,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Text(
                              '${_formatDuration(previewTime)} / ${_formatDuration(total)}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (details) =>
                      _startScrub(details.localPosition.dx, width, total),
                  onHorizontalDragUpdate: (details) =>
                      _updateScrub(details.localPosition.dx, width, total),
                  onHorizontalDragEnd: (_) =>
                      _endScrub(total, commitSeek: true),
                  onHorizontalDragCancel: () =>
                      _endScrub(total, commitSeek: false),
                  onTapDown: (details) {
                    if (total <= Duration.zero) return;
                    final fraction = (details.localPosition.dx / width).clamp(
                      0.0,
                      1.0,
                    );
                    widget.controller.seekTo(
                      Duration(milliseconds: (totalMs * fraction).round()),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SizedBox(
                      height: _isScrubbing ? 6 : 3,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(color: Colors.white24),
                          FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: progress,
                            child: Container(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
