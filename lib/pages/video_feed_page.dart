import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/playback_store.dart';
import 'settings_page.dart';
import '../services/sort_store.dart';
import '../services/video_library_service.dart';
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
    this.playback,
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
  final PlaybackStore? playback;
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

class _PlayerRequest {
  VideoPlayerController? player;
}

class _VideoFeedPageState extends State<VideoFeedPage>
    with WidgetsBindingObserver {
  late final PageController _pageController;
  final Map<String, VideoPlayerController> _controllers = {};
  final Map<String, _PlayerRequest> _initializing = {};
  String? _resumeId;
  Duration _resumePosition = Duration.zero;
  bool _foreground = true;
  int _direction = 1;
  final _failed = <String>{};

  String? get _currentId =>
      widget.videos.isEmpty ? null : widget.videos[_currentIndex].id;
  bool _zoomed = false;
  bool _userPaused = false;
  VideoPlayerController? _visiblePlayer;
  String? _visibleId;
  Timer? _checkpoint;
  bool _started = false;
  double get _speed => widget.playback?.speed ?? 1;

  bool _keepingScreenOn = false;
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
    widget.playback?.addListener(_preferencesChanged);
    _restoreOnOpen();
    _pageController = PageController(initialPage: _currentIndex);
    if (widget.videos.isNotEmpty) {
      _syncControllersAround(_currentIndex);
    }
    _startInactivityTimer();
  }

  bool _opened = false;

  void _restoreOnOpen() {
    if (_opened || !widget.isActive || widget.videos.isEmpty) return;
    _opened = true;
    final store = widget.playback;
    if (store == null || !store.continueWatching) return;
    if (!widget.showBackButton && store.latest != null) {
      final index = widget.videos.indexWhere((v) => v.id == store.latest);
      if (index >= 0) _currentIndex = index;
    }
    _resumeId = _currentId;
    _resumePosition = store.position(_currentId!);
  }

  void _preferencesChanged() {
    for (final controller in _controllers.values) {
      if (controller.value.playbackSpeed != _speed) {
        controller.setPlaybackSpeed(_speed);
      }
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant VideoFeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videos == widget.videos &&
        oldWidget.isActive == widget.isActive &&
        oldWidget.sortOrder == widget.sortOrder) {
      return;
    }
    final oldId = oldWidget.videos.isEmpty
        ? null
        : oldWidget.videos[_currentIndex].id;
    final oldIndex = _currentIndex;
    if (widget.videos.isEmpty || oldWidget.sortOrder != widget.sortOrder) {
      _currentIndex = 0;
    } else if (_currentIndex >= widget.videos.length ||
        widget.videos[_currentIndex].id != oldId) {
      final retained = widget.videos.indexWhere((v) => v.id == oldId);
      _currentIndex = retained >= 0
          ? retained
          : oldIndex.clamp(0, widget.videos.length - 1);
    }
    _restoreOnOpen();
    if (oldId != _currentId) {
      _userPaused = false;
      _zoomed = false;
    }
    if (oldIndex != _currentIndex && _pageController.hasClients) {
      _pageController.jumpToPage(_currentIndex);
    }
    if (!widget.isActive || widget.videos.isEmpty) {
      _releasePlayers(oldId);
      _inactivityTimer?.cancel();
      _hideOverlays = false;
    } else {
      if (oldId != _currentId) _controllers[oldId]?.pause();
      _syncControllersAround(_currentIndex);
      _revealOverlays();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _releasePlayers(_currentId);
      _inactivityTimer?.cancel();
      if (mounted) setState(() {});
    } else if (widget.isActive) {
      _syncControllersAround(_currentIndex);
      _revealOverlays();
    }
  }

  void _releasePlayers(String? id) {
    final player = _controllers[id];
    if (player != null) {
      _resumeId = id;
      _resumePosition = player.value.position;
    }
    _disposeAllControllers();
  }

  @override
  void dispose() {
    _inactivityTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.playback?.removeListener(_preferencesChanged);
    _pageController.dispose();
    _disposeAllControllers();
    super.dispose();
  }

  void _watchPlayback(VideoPlayerController? player) {
    if (identical(_visiblePlayer, player)) return;
    _savePosition();
    _checkpoint?.cancel();
    _started = false;
    _visibleId = player == null ? null : _currentId;
    _visiblePlayer?.removeListener(_updateScreenTimeout);
    _visiblePlayer = player;
    player?.addListener(_updateScreenTimeout);
    _updateScreenTimeout();
  }

  void _savePosition({bool started = false}) {
    final id = _visibleId;
    final player = _visiblePlayer;
    if (id == null || player == null || !_started) return;
    unawaited(
      widget.playback?.record(id, player.value.position, started: started),
    );
  }

  void _updateScreenTimeout() {
    final playing = _visiblePlayer?.value.isPlaying ?? false;
    if (playing && !_started && widget.playback != null) {
      _started = true;
      _savePosition(started: true);
      _checkpoint = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _savePosition(),
      );
    }
    if (playing == _keepingScreenOn) return;
    if (!playing) _savePosition();
    _keepingScreenOn = playing;
    unawaited(VideoLibraryService.setKeepScreenOn(playing));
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
    _zoomed = false;
    _watchPlayback(null);
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _controllers.clear();
    _failed.clear();
    for (final request in _initializing.values) {
      request.player?.dispose();
    }
    _initializing.clear();
  }

  void _onPageChanged(int index) {
    if (index >= widget.videos.length) return;
    _controllers[_currentId]?.pause();
    if (index != _currentIndex) _userPaused = false;
    _direction = index < _currentIndex ? -1 : 1;
    _currentIndex = index;
    _syncControllersAround(index);
    _revealOverlays();
    setState(() {});
  }

  void _syncControllersAround(int center) {
    if (!widget.isActive || !_foreground || widget.videos.isEmpty) return;
    final current = widget.videos[center];
    final neighbors = [
      for (final i in [center + _direction, center - _direction])
        if (i >= 0 && i < widget.videos.length) widget.videos[i],
    ];
    final keep = {current.id, for (final asset in neighbors) asset.id};
    if (_visibleId != current.id) _watchPlayback(null);
    _failed.retainAll(keep);
    for (final id
        in _initializing.keys.where((id) => !keep.contains(id)).toList()) {
      _initializing.remove(id)?.player?.dispose();
    }
    for (final id
        in _controllers.keys.where((id) => !keep.contains(id)).toList()) {
      _controllers.remove(id)?.dispose();
    }
    final player = _controllers[current.id];
    _watchPlayback(player);
    if (player == null) {
      if (!_failed.contains(current.id)) _prepare(current);
      return;
    }
    if (!_userPaused && !_modalOpen && !player.value.isPlaying) {
      player.play();
    }
    for (final asset in neighbors) {
      if (_controllers.containsKey(asset.id) || _failed.contains(asset.id)) {
        continue;
      }
      _prepare(asset);
      break;
    }
  }

  Future<void> _prepare(AssetEntity asset) async {
    final id = asset.id;
    if (_controllers.containsKey(id) || _initializing.containsKey(id)) return;
    final request = _PlayerRequest();
    _initializing[id] = request;
    bool wanted() => mounted && identical(_initializing[id], request);
    try {
      // MediaStore video IDs can be played without a file lookup or copy.
      if (int.tryParse(id) != null) {
        final uri = Uri.parse('content://media/external/video/media/$id');
        final direct = VideoPlayerController.contentUri(uri);
        request.player = direct;
        try {
          await direct.initialize();
        } catch (_) {
          if (!wanted()) return;
          request.player = null;
          unawaited(direct.dispose());
        }
      }
      if (!wanted()) return;
      if (request.player == null) {
        final file = await asset.file;
        if (!wanted()) return;
        if (file == null) throw StateError('Video unavailable');
        final fallback = VideoPlayerController.file(file);
        request.player = fallback;
        await fallback.initialize();
      }
      if (!wanted()) return;
      final player = request.player!;
      await player.setLooping(true);
      await player.setVolume(_isMuted ? 0 : 1);
      if (!wanted()) return;
      if (_speed != 1) await player.setPlaybackSpeed(_speed);
      if (_resumeId == id && id == _currentId && wanted()) {
        if (_resumePosition > Duration.zero &&
            _resumePosition < player.value.duration) {
          await player.seekTo(_resumePosition);
        }
        if (wanted()) _resumeId = null;
      }
      if (!wanted()) return;
      _controllers[id] = player;
      request.player = null;
      setState(() {});
    } catch (error) {
      if (!wanted()) return;
      setState(() => _failed.add(id));
      debugPrint('Could not prepare video $id: $error');
    } finally {
      if (wanted()) {
        _initializing.remove(id);
        request.player?.dispose();
        _syncControllersAround(_currentIndex);
      }
    }
  }

  void _togglePlayPause(AssetEntity asset) {
    final controller = _controllers[asset.id];
    if (controller == null || !controller.value.isInitialized) return;

    if (asset.id != _currentId) return;
    if (_userPaused) {
      _userPaused = false;
      if (widget.isActive) {
        controller.play();
      }
    } else {
      _userPaused = true;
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not share video.')));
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
      // A system write prompt may have recreated the player behind the sheet.
      _syncControllersAround(_currentIndex);
      _revealOverlays();
    }
  }

  Future<void> _confirmAndDelete(AssetEntity asset) async {
    final onDelete = widget.onDeleteVideo;
    if (onDelete == null) return;

    _modalOpen = true;
    _inactivityTimer?.cancel();

    final current = _controllers[_currentId];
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
      if (wasPlaying && widget.isActive && !_userPaused) {
        current.play();
      }
      _revealOverlays();
      return;
    }

    final deleted = await onDelete(asset);
    _modalOpen = false;
    if (!mounted) return;

    if (!deleted) {
      if (wasPlaying && widget.isActive && !_userPaused) {
        current.play();
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not delete video.')));
      _revealOverlays();
      return;
    }

    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Video deleted.')));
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

    final current = _controllers[_currentId];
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

    if (wasPlaying && widget.isActive && !_userPaused) {
      _controllers[_currentId]?.play();
    }
    _revealOverlays();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.videos.isEmpty) {
      if (widget.playback?.hidden.isNotEmpty == true &&
          !widget.showBackButton) {
        return const Center(
          child: Text('No videos to show. Check hidden folders in Settings.'),
        );
      }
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
                physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                scrollDirection: Axis.vertical,
                itemCount: widget.videos.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final asset = widget.videos[index];
                  return VideoFeedItem(
                    key: ValueKey(asset.id),
                    asset: asset,
                    controller: _controllers[asset.id],
                    edgeSeek: widget.playback?.edgeSeek ?? true,
                    playbackSpeed: _speed,
                    onZoomChanged: (zoomed) {
                      if (asset.id == _currentId) {
                        setState(() => _zoomed = zoomed);
                      }
                    },
                    onRetry: !_failed.contains(asset.id)
                        ? null
                        : () {
                            _revealOverlays();
                            setState(() => _failed.remove(asset.id));
                            _syncControllersAround(_currentIndex);
                          },
                    isLiked: widget.likesStore.isLiked(asset.id),
                    isSaved:
                        widget.collectionsStore?.isSavedInAnyCollection(
                          asset.id,
                        ) ??
                        false,
                    isPaused: index == _currentIndex && _userPaused,
                    hideOverlays: _hideOverlays,
                    onTogglePlayPause: () => _togglePlayPause(asset),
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
              if (widget.playback != null)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 8,
                  left: widget.showBackButton ? 116 : 64,
                  child: IgnorePointer(
                    ignoring: _hideOverlays,
                    child: AnimatedOpacity(
                      opacity: _hideOverlays ? 0 : 1,
                      duration: const Duration(milliseconds: 250),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: Colors.black45,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          _modalOpen = true;
                          _inactivityTimer?.cancel();
                          final speed = await chooseSpeed(context, _speed);
                          if (!mounted) return;
                          _modalOpen = false;
                          if (speed != null) {
                            await widget.playback!.setSpeed(speed);
                          }
                          if (!mounted) return;
                          _syncControllersAround(_currentIndex);
                          _revealOverlays();
                        },
                        child: Text(speedLabel(_speed)),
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
