import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/sort_store.dart';
import '../widgets/save_collection_sheet.dart';
import '../widgets/sort_order_sheet.dart';
import '../widgets/video_feed_item.dart';
import '../widgets/video_info_sheet.dart';

/// Vertical TikTok-style swipe feed for local videos with a 3-controller
/// sliding window (previous, current, next) to stay within Android decoder limits.
class VideoFeedPage extends StatefulWidget {
  const VideoFeedPage({
    super.key,
    required this.videos,
    required this.likesStore,
    this.collectionsStore,
    this.initialIndex = 0,
    this.isActive = true,
    this.showBackButton = false,
    this.sortOrder,
    this.onSelectSortOrder,
    this.onShareVideo,
    this.onRenameVideo,
    this.onDeleteVideo,
    this.onOverlaysVisibilityChanged,
    this.inactivityHideDuration = const Duration(seconds: 5),
  });

  final List<AssetEntity> videos;
  final LikesStore likesStore;
  final CollectionsStore? collectionsStore;
  final int initialIndex;
  final bool isActive;
  final bool showBackButton;
  final VideoSortOrder? sortOrder;
  final Future<void> Function(VideoSortOrder order)? onSelectSortOrder;
  final Future<bool> Function(AssetEntity asset)? onShareVideo;
  final Future<bool> Function(AssetEntity asset, String newName)? onRenameVideo;
  final Future<bool> Function(AssetEntity asset)? onDeleteVideo;
  final ValueChanged<bool>? onOverlaysVisibilityChanged;
  final Duration inactivityHideDuration;

  @override
  State<VideoFeedPage> createState() => _VideoFeedPageState();
}

class _VideoFeedPageState extends State<VideoFeedPage>
    with WidgetsBindingObserver {
  late final PageController _pageController;
  final Map<int, VideoPlayerController> _controllers = {};
  final Set<int> _initializing = {};
  final Set<String> _userPausedIds = <String>{};
  final Set<int> _activePointers = <int>{};

  late int _currentIndex;
  bool _isMuted = false;
  bool _hideOverlays = false;
  bool _modalOpen = false;
  Timer? _inactivityTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.videos.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.videos.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    if (widget.videos.isNotEmpty) {
      _syncControllersAround(_currentIndex);
    }
    _startInactivityTimer();
  }

  @override
  void didUpdateWidget(covariant VideoFeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videos != widget.videos) {
      _disposeAllControllers();
      if (widget.videos.isNotEmpty) {
        if (oldWidget.sortOrder != widget.sortOrder) {
          _currentIndex = 0;
          if (_pageController.hasClients) {
            _pageController.jumpToPage(0);
          }
        } else {
          _currentIndex = _currentIndex.clamp(0, widget.videos.length - 1);
        }
        _syncControllersAround(_currentIndex);
      } else {
        _currentIndex = 0;
      }
      _revealOverlays();
      return;
    }

    if (oldWidget.isActive != widget.isActive) {
      final current = _controllers[_currentIndex];
      if (current != null && current.value.isInitialized) {
        if (widget.isActive && !_isCurrentPaused()) {
          current.play();
        } else {
          current.pause();
        }
      }
      if (widget.isActive) {
        _revealOverlays();
      } else {
        _inactivityTimer?.cancel();
        if (_hideOverlays) {
          _hideOverlays = false;
          widget.onOverlaysVisibilityChanged?.call(false);
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final current = _controllers[_currentIndex];
    if (current == null || !current.value.isInitialized) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      current.pause();
      _inactivityTimer?.cancel();
    } else if (state == AppLifecycleState.resumed && widget.isActive) {
      if (!_isCurrentPaused()) {
        current.play();
      }
      _revealOverlays();
    }
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _disposeAllControllers();
    super.dispose();
  }

  bool _isCurrentPaused() {
    if (widget.videos.isEmpty || _currentIndex >= widget.videos.length) {
      return false;
    }
    return _userPausedIds.contains(widget.videos[_currentIndex].id);
  }

  void _startInactivityTimer() {
    _inactivityTimer?.cancel();
    if (!widget.isActive ||
        _modalOpen ||
        widget.videos.isEmpty ||
        _activePointers.isNotEmpty) {
      return;
    }

    _inactivityTimer = Timer(widget.inactivityHideDuration, () {
      if (mounted &&
          widget.isActive &&
          !_modalOpen &&
          !_hideOverlays &&
          _activePointers.isEmpty) {
        setState(() => _hideOverlays = true);
        widget.onOverlaysVisibilityChanged?.call(true);
      }
    });
  }

  void _revealOverlays() {
    if (_hideOverlays && mounted) {
      setState(() => _hideOverlays = false);
      widget.onOverlaysVisibilityChanged?.call(false);
    }
    _startInactivityTimer();
  }

  void _disposeAllControllers() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
  }

  void _onPageChanged(int index) {
    _controllers[_currentIndex]?.pause();
    _currentIndex = index;
    _syncControllersAround(index);
    final current = _controllers[index];
    final asset = widget.videos[index];
    if (current != null &&
        current.value.isInitialized &&
        widget.isActive &&
        !_userPausedIds.contains(asset.id)) {
      current.play();
    }
    _revealOverlays();
    setState(() {});
  }

  void _syncControllersAround(int center) {
    final keepIndices = <int>{
      if (center - 1 >= 0) center - 1,
      center,
      if (center + 1 < widget.videos.length) center + 1,
    };

    final toDispose = _controllers.keys
        .where((i) => !keepIndices.contains(i))
        .toList(growable: false);
    for (final index in toDispose) {
      _controllers.remove(index)?.dispose();
    }

    for (final index in keepIndices) {
      if (!_controllers.containsKey(index) && !_initializing.contains(index)) {
        _initController(index);
      }
    }
  }

  Future<void> _initController(int index) async {
    _initializing.add(index);
    try {
      final file = await widget.videos[index].file;
      if (file == null || !mounted) return;

      final stillNeeded = (index - _currentIndex).abs() <= 1;
      if (!stillNeeded) return;

      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      if (!mounted || (index - _currentIndex).abs() > 1) {
        await controller.dispose();
        return;
      }

      await controller.setLooping(true);
      await controller.setVolume(_isMuted ? 0 : 1);
      _controllers[index] = controller;

      final assetId = widget.videos[index].id;
      if (index == _currentIndex &&
          widget.isActive &&
          !_userPausedIds.contains(assetId)) {
        await controller.play();
      }
      if (mounted) {
        setState(() {});
      }
    } finally {
      _initializing.remove(index);
    }
  }

  void _togglePlayPause(int index, AssetEntity asset) {
    final controller = _controllers[index];
    if (controller == null || !controller.value.isInitialized) return;

    final isPaused = _userPausedIds.contains(asset.id);
    if (isPaused) {
      _userPausedIds.remove(asset.id);
      if (widget.isActive) {
        controller.play();
      }
    } else {
      _userPausedIds.add(asset.id);
      controller.pause();
    }
    setState(() {});
  }

  void _toggleMute() {
    setState(() => _isMuted = !_isMuted);
    for (final controller in _controllers.values) {
      if (controller.value.isInitialized) {
        controller.setVolume(_isMuted ? 0 : 1);
      }
    }
  }

  Future<void> _shareVideo(AssetEntity asset) async {
    final onShare = widget.onShareVideo;
    if (onShare == null) return;
    final ok = await onShare(asset);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not share video.')),
      );
    }
  }

  Future<void> _openSaveSheet(AssetEntity asset) async {
    final store = widget.collectionsStore;
    if (store == null) return;
    _modalOpen = true;
    _inactivityTimer?.cancel();
    await showSaveToCollectionSheet(context, store, asset);
    _modalOpen = false;
    if (mounted) {
      _revealOverlays();
    }
  }

  Future<void> _openInfoSheet(AssetEntity asset) async {
    _modalOpen = true;
    _inactivityTimer?.cancel();
    await showVideoInfoSheet(
      context,
      asset,
      onRenameVideo: widget.onRenameVideo,
    );
    _modalOpen = false;
    if (mounted) {
      _revealOverlays();
    }
  }

  Future<void> _confirmAndDelete(AssetEntity asset) async {
    final onDelete = widget.onDeleteVideo;
    if (onDelete == null) return;

    _modalOpen = true;
    _inactivityTimer?.cancel();

    final current = _controllers[_currentIndex];
    final wasPlaying = current != null && current.value.isPlaying;
    if (wasPlaying) {
      await current.pause();
    }
    if (!mounted) {
      _modalOpen = false;
      return;
    }

    final confirmed = await confirmDeleteVideo(context, asset);
    if (!mounted) {
      _modalOpen = false;
      return;
    }

    if (!confirmed) {
      _modalOpen = false;
      if (wasPlaying && widget.isActive && !_isCurrentPaused()) {
        current.play();
      }
      _revealOverlays();
      return;
    }

    final deleted = await onDelete(asset);
    _modalOpen = false;
    if (!mounted) return;

    if (!deleted) {
      if (wasPlaying && widget.isActive && !_isCurrentPaused()) {
        current.play();
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete video.')),
      );
      _revealOverlays();
      return;
    }

    _userPausedIds.remove(asset.id);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Video deleted.')),
    );
    _revealOverlays();

    if (widget.showBackButton && widget.videos.isEmpty) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _showSortSheet() async {
    final onSelect = widget.onSelectSortOrder;
    if (onSelect == null) return;

    _modalOpen = true;
    _inactivityTimer?.cancel();

    final current = _controllers[_currentIndex];
    final wasPlaying = current != null && current.value.isPlaying;
    if (wasPlaying) {
      await current.pause();
    }
    if (!mounted) {
      _modalOpen = false;
      return;
    }

    final activeOrder = widget.sortOrder ?? VideoSortOrder.date;
    final selected = await showSortOrderSheet(context, activeOrder);
    _modalOpen = false;
    if (!mounted) return;

    if (selected != null && selected != activeOrder) {
      await onSelect(selected);
      _revealOverlays();
      return;
    }

    if (wasPlaying && widget.isActive && !_isCurrentPaused()) {
      _controllers[_currentIndex]?.play();
    }
    _revealOverlays();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.videos.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No videos found on this phone yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 16),
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.likesStore,
        if (widget.collectionsStore != null) widget.collectionsStore!,
      ]),
      builder: (context, _) {
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            _activePointers.add(event.pointer);
            _inactivityTimer?.cancel();
          },
          onPointerMove: (_) {
            _inactivityTimer?.cancel();
          },
          onPointerUp: (event) {
            _activePointers.remove(event.pointer);
            if (_activePointers.isEmpty && !_hideOverlays) {
              _startInactivityTimer();
            }
          },
          onPointerCancel: (event) {
            _activePointers.remove(event.pointer);
            if (_activePointers.isEmpty && !_hideOverlays) {
              _startInactivityTimer();
            }
          },
          child: Stack(
            children: [
              PageView.builder(
                controller: _pageController,
                scrollDirection: Axis.vertical,
                itemCount: widget.videos.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final asset = widget.videos[index];
                  return VideoFeedItem(
                    asset: asset,
                    controller: _controllers[index],
                    isLiked: widget.likesStore.isLiked(asset.id),
                    isSaved:
                        widget.collectionsStore?.isSavedInAnyCollection(
                          asset.id,
                        ) ??
                        false,
                    isPaused: _userPausedIds.contains(asset.id),
                    hideOverlays: _hideOverlays,
                    onTogglePlayPause: () => _togglePlayPause(index, asset),
                    onRevealOverlays: _revealOverlays,
                    onToggleLike: () => widget.likesStore.toggleLike(asset.id),
                    onDoubleTapLike: () => widget.likesStore.like(asset.id),
                    onSave: widget.collectionsStore != null
                        ? () => _openSaveSheet(asset)
                        : null,
                    onShare: widget.onShareVideo != null
                        ? () => _shareVideo(asset)
                        : null,
                    onInfo: () => _openInfoSheet(asset),
                    onDelete: widget.onDeleteVideo != null
                        ? () => _confirmAndDelete(asset)
                        : null,
                  );
                },
              ),
              if (widget.showBackButton)
                Positioned(
                  top: MediaQuery.of(context).padding.top + 8,
                  left: 12,
                  child: IgnorePointer(
                    ignoring: _hideOverlays,
                    child: AnimatedOpacity(
                      opacity: _hideOverlays ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 250),
                      child: IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                        ),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ),
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: widget.showBackButton ? 64 : 12,
                child: IgnorePointer(
                  ignoring: _hideOverlays,
                  child: AnimatedOpacity(
                    opacity: _hideOverlays ? 0.0 : 1.0,
                    duration: const Duration(milliseconds: 250),
                    child: IconButton(
                      tooltip: _isMuted ? 'Unmute' : 'Mute',
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black45,
                      ),
                      icon: Icon(
                        _isMuted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _toggleMute,
                    ),
                  ),
                ),
              ),
              if (widget.onSelectSortOrder != null)
                Positioned(
                  top: MediaQuery.of(context).padding.top + 8,
                  right: 12,
                  child: IgnorePointer(
                    ignoring: _hideOverlays,
                    child: AnimatedOpacity(
                      opacity: _hideOverlays ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 250),
                      child: IconButton(
                        tooltip:
                            'Sort: ${(widget.sortOrder ?? VideoSortOrder.date).label}',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                        ),
                        icon: Icon(
                          widget.sortOrder == VideoSortOrder.random
                              ? Icons.shuffle_rounded
                              : Icons.sort_rounded,
                          color: Colors.white,
                        ),
                        onPressed: _showSortSheet,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
