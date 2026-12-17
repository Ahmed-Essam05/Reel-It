import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import '../services/collections_store.dart';
import '../services/comments_store.dart';
import '../widgets/comments_sheet.dart';
import '../widgets/photo_view.dart';
import '../services/likes_store.dart';
import '../services/media.dart';
import '../services/playback_store.dart';
import '../services/sort_store.dart';
import '../services/thumbnail_cache.dart';
import '../services/video_library_service.dart';
import '../widgets/media_controls.dart';
import '../widgets/save_collection_sheet.dart';
import '../widgets/sort_order_sheet.dart';
import '../widgets/video_feed_item.dart';
import '../widgets/video_info_sheet.dart';
import 'settings_page.dart';

/// Vertical TikTok-style swipe feed for local videos with a 3-controller
/// sliding window (previous, current, next) to stay within Android decoder limits.
class VideoFeedPage extends StatefulWidget {
  const VideoFeedPage({
    super.key,
    required this.videos,
    required this.likesStore,
    this.playback,
    this.photos,
    this.mode = MediaMode.videos,
    this.retryPhotos,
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
    this.includeHistory = false,
  });

  final List<AssetEntity> videos;
  final LikesStore likesStore;
  final PlaybackStore? playback;
  final PhotoSettings? photos;
  final MediaMode mode;
  final VoidCallback? retryPhotos;
  final CollectionsStore? collectionsStore;
  final int initialIndex;
  final bool isActive;
  final bool showBackButton;
  final VideoSortOrder? sortOrder;
  final Future<void> Function(VideoSortOrder order, String? currentId)?
  onSelectSortOrder;
  final Future<bool> Function(AssetEntity asset)? onShareVideo;
  final Future<bool> Function(AssetEntity asset, String newName)? onRenameVideo;
  final Future<bool> Function(AssetEntity asset)? onDeleteVideo;
  final ValueChanged<bool>? onOverlaysVisibilityChanged;
  final bool includeHistory;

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
      widget.videos.isEmpty ? null : widget.videos[_currentIndex].mediaKey;
  bool _zoomed = false;
  bool _userPaused = false;
  VideoSortOrder? _pendingSort;
  bool _boosting = false;
  bool _playingBeforeBoost = false;
  VideoPlayerController? _visiblePlayer;
  String? _visibleId;
  Duration _lastValidPosition = Duration.zero;
  Timer? _checkpoint;
  bool _started = false;
  double get _speed => widget.playback?.speed ?? 1;

  bool _keepingScreenOn = false;
  final _anchors = <MediaMode, ({String? id, int index})>{};
  Timer? _slide;
  String? _ready;
  final _pointers = <int>{};
  bool get _photo =>
      widget.videos.isNotEmpty && widget.videos[_currentIndex].isPhoto;
  bool get _selector =>
      !widget.showBackButton && widget.photos?.enabled == true;
  void _screen(bool value) {
    if (_keepingScreenOn == value) return;
    _keepingScreenOn = value;
    unawaited(VideoLibraryService.setKeepScreenOn(value));
  }

  void _pauseSlide() {
    _slide?.cancel();
    _slide = null;
    if (_visiblePlayer?.value.isPlaying != true) _screen(false);
  }

  void _schedule() {
    _pauseSlide();
    if (!mounted ||
        widget.photos?.checking == true ||
        !_foreground ||
        !widget.isActive ||
        _modalOpen ||
        _zoomed ||
        _pointers.isNotEmpty ||
        widget.mode != MediaMode.photos ||
        !_photo ||
        _ready != _currentId ||
        widget.photos?.enabled != true ||
        !widget.photos!.slideshow ||
        _currentIndex + 1 >= widget.videos.length) {
      return;
    }
    _screen(true);
    _slide = Timer(Duration(seconds: widget.photos!.seconds), () {
      _pauseSlide();
      if (_pageController.hasClients) {
        _pageController.nextPage(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  void _sheet(bool open) {
    if (!mounted) return;
    _modalOpen = open;
    _schedule();
  }

  void _touchEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    _schedule();
  }

  void _photoChanged() {
    _refreshCommentPreview();
    if (widget.showBackButton &&
        widget.mode == MediaMode.photos &&
        widget.photos?.enabled == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      });
    }
    if (widget.photos?.checking == false && _foreground && widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncControllersAround(_currentIndex);
      });
    }
    _schedule();
    setState(() {});
  }

  Widget _modes() => MediaControls(
    mode: widget.mode,

    select: widget.photos!.feed.select,
    onSheet: _sheet,
  );
  Future<void> _sources() async {
    _sheet(true);
    await showPhotoSources(context, widget.photos!.feed);
    _sheet(false);
  }

  Future<void> _speedPicker() async {
    _sheet(true);
    final speed = await chooseSpeed(context, _speed);
    if (mounted && speed != null) await widget.playback!.setSpeed(speed);
    if (!mounted) return;
    _sheet(false);
    _syncControllersAround(_currentIndex);
  }

  Future<void> _rename(AssetEntity asset) async {
    _sheet(true);
    try {
      final name = await askFileName(context, asset);
      if (!mounted || name == null || asset.mediaKey != _currentId) return;
      final ok = await widget.onRenameVideo!(asset, name);
      if (mounted && !ok) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not rename file.')));
      }
    } finally {
      if (mounted) {
        _sheet(false);
        _syncControllersAround(_currentIndex);
      }
    }
  }

  Future<void> _wallpaper(AssetEntity asset) async {
    _sheet(true);
    final opened = await VideoLibraryService.wallpaper(asset);
    if (!mounted) return;
    _sheet(false);
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Wallpaper preview unavailable.')),
      );
    }
  }

  Future<void> _quickActions(AssetEntity asset) async {
    _sheet(true);
    final action = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        Widget entry(String name, IconData icon, VoidCallback callback) =>
            ListTile(
              leading: Icon(icon),
              title: Text(name),
              onTap: () => Navigator.pop(context, callback),
            );
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              entry('Info', Icons.info_outline, () => _openInfoSheet(asset)),
              if (widget.onRenameVideo != null)
                entry('Rename', Icons.edit_outlined, () => _rename(asset)),
              if (!asset.isPhoto && widget.playback != null)
                entry('Playback speed', Icons.speed, _speedPicker),
              if (asset.isPhoto)
                entry(
                  'Set as wallpaper',
                  Icons.wallpaper,
                  () => _wallpaper(asset),
                ),
              if (widget.onSelectSortOrder != null)
                entry('Sort', Icons.sort, _showSortSheet),
              if (_selector && widget.mode != MediaMode.videos)
                entry('Photo sources', Icons.photo_library_outlined, _sources),
              if (widget.onDeleteVideo != null)
                entry(
                  'Delete',
                  Icons.delete_outline,
                  () => _confirmAndDelete(asset),
                ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    _sheet(false);
    if (_currentId == asset.mediaKey) action?.call();
  }

  late int _currentIndex;
  bool _isMuted = false;
  bool _hideOverlays = false;
  bool _modalOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.videos.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.videos.length - 1);
    widget.photos?.addListener(_photoChanged);
    widget.playback?.addListener(_preferencesChanged);
    _restoreOnOpen();
    _pageController = PageController(
      initialPage: _currentIndex,
      keepPage: false,
    );
    if (widget.videos.isNotEmpty) {
      _syncControllersAround(_currentIndex);
    }
  }

  bool _opened = false;

  void _restoreOnOpen() {
    if (_opened || !widget.isActive || widget.videos.isEmpty) return;
    _opened = true;
    final store = widget.playback;
    if (store == null || !store.continueWatching) return;
    if (!widget.showBackButton && store.latest != null) {
      final index = widget.videos.indexWhere((v) => v.mediaKey == store.latest);
      if (index >= 0) _currentIndex = index;
    }
    _resumeId = _currentId;
    _resumePosition = store.position(_currentId!);
  }

  void _preferencesChanged() {
    if (_boosting && !_playingBeforeBoost) _visiblePlayer?.pause();
    _boosting = false;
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
    if (oldWidget.mode == widget.mode &&
        oldWidget.videos == widget.videos &&
        oldWidget.isActive == widget.isActive &&
        oldWidget.sortOrder == widget.sortOrder) {
      return;
    }
    final oldId = oldWidget.videos.isEmpty
        ? null
        : oldWidget.videos[_currentIndex].mediaKey;
    final oldIndex = _currentIndex;
    if (oldWidget.mode != widget.mode && !widget.showBackButton) {
      _anchors[oldWidget.mode] = (id: oldId, index: oldIndex);
    }
    if (_pendingSort != null &&
        widget.sortOrder == _pendingSort &&
        oldWidget.videos != widget.videos) {
      _pendingSort = null;
      _direction = 1;
      _currentIndex = 0;
    } else if (widget.videos.isEmpty) {
      _currentIndex = 0;
    } else if (_currentIndex >= widget.videos.length ||
        widget.videos[_currentIndex].mediaKey != oldId) {
      final retained = widget.videos.indexWhere((v) => v.mediaKey == oldId);
      _currentIndex = retained >= 0
          ? retained
          : oldIndex.clamp(0, widget.videos.length - 1);
    }
    if (oldWidget.mode != widget.mode &&
        !widget.showBackButton &&
        widget.videos.isNotEmpty) {
      final anchor = _anchors[widget.mode];
      final i = widget.videos.indexWhere((a) => a.mediaKey == anchor?.id);
      _currentIndex = i >= 0
          ? i
          : (anchor?.index ?? 0).clamp(0, widget.videos.length - 1);
    }
    if (widget.videos.isEmpty &&
        widget.showBackButton &&
        oldWidget.videos.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.videos.isEmpty &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      });
    }
    _restoreOnOpen();
    if (oldId != _currentId ||
        (oldWidget.videos.isNotEmpty &&
            widget.videos.isNotEmpty &&
            oldWidget.videos[oldIndex].modifiedDateSecond !=
                widget.videos[_currentIndex].modifiedDateSecond)) {
      _ready = null;
    }
    _schedule();
    if (oldIndex != _currentIndex) _zoomed = false;
    _refreshCommentPreview();
    if (oldId != _currentId) {
      _resetBoost(oldId);
      _userPaused = false;
      _zoomed = false;
    }
    if (oldIndex != _currentIndex && _pageController.hasClients) {
      _pageController.jumpToPage(_currentIndex);
    } else if (oldWidget.videos.isEmpty && widget.videos.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(_currentIndex);
        }
      });
    }
    if (!widget.isActive || widget.videos.isEmpty) {
      _ready = null;
      _releasePlayers(oldId);
      if (_hideOverlays && widget.videos.isEmpty) {
        _hideOverlays = false;
        unawaited(_systemBars(false));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.isActive) {
            widget.onOverlaysVisibilityChanged?.call(false);
          }
        });
      }
      if (_hideOverlays && oldWidget.isActive && !widget.isActive) {
        unawaited(_systemBars(false));
      }
    } else {
      if (_hideOverlays && !oldWidget.isActive) {
        unawaited(_systemBars(true));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.isActive) {
            widget.onOverlaysVisibilityChanged?.call(true);
          }
        });
      }
      if (oldId != _currentId) _controllers[oldId]?.pause();
      _syncControllersAround(_currentIndex);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _refreshCommentPreview();
    if (!_foreground) {
      _ready = null;
      _pointers.clear();
      _pauseSlide();
      _releasePlayers(_currentId);
      if (mounted) setState(() {});
    } else if (widget.isActive) {
      if (_hideOverlays) unawaited(_systemBars(true));
      _schedule();
      setState(() {});
      _syncControllersAround(_currentIndex);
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
    if (_hideOverlays && widget.isActive) unawaited(_systemBars(false));
    WidgetsBinding.instance.removeObserver(this);
    _pauseSlide();
    widget.photos?.removeListener(_photoChanged);
    widget.playback?.removeListener(_preferencesChanged);
    _pageController.dispose();
    _disposeAllControllers();
    super.dispose();
  }

  ValueNotifier<VideoPlayerController?>? _commentPlayer;
  String? _commentKey;

  ValueNotifier<bool>? _photoPreviewVisible;

  void _refreshCommentPreview() {
    final preview = _photoPreviewVisible;
    if (preview == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(preview, _photoPreviewVisible)) {
        preview.value =
            mounted &&
            _foreground &&
            widget.isActive &&
            _commentKey == _currentId &&
            widget.photos?.enabled == true &&
            widget.photos?.checking == false;
      }
    });
  }

  Future<void> _openComments(CommentsStore store, AssetEntity asset) async {
    final id = asset.mediaKey;
    if (_currentId != id || _commentPlayer != null) return;
    final player = ValueNotifier<VideoPlayerController?>(_controllers[id]);
    _commentKey = id;
    _commentPlayer = player;
    final visible = asset.isPhoto ? ValueNotifier(true) : null;
    _photoPreviewVisible = visible;
    if (visible != null) _sheet(true);
    try {
      await showComments(
        context,
        store,
        id,
        player,
        photoPreview: visible == null
            ? null
            : ValueListenableBuilder(
                valueListenable: visible,
                builder: (_, show, child) =>
                    show ? child! : const SizedBox.shrink(),
                child: PhotoView(
                  asset: asset,
                  blur: widget.photos?.blurred ?? true,
                  hidden: true,
                  current: false,
                  onReady: null,
                  onZoom: null,
                ),
              ),
      );
    } finally {
      _photoPreviewVisible = null;
      visible?.dispose();
      if (visible != null) _sheet(false);
      _commentPlayer = null;
      _commentKey = null;
      player.dispose();
    }
  }

  void _watchPlayback(VideoPlayerController? player) {
    if (identical(_visiblePlayer, player)) return;
    _savePosition();
    _checkpoint?.cancel();
    _started = false;
    _visibleId = player == null ? null : _currentId;
    _visiblePlayer?.removeListener(_onPlayerChanged);
    _visiblePlayer = player;
    final preview = _commentPlayer;
    if (preview != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(_commentPlayer, preview)) {
          preview.value = _commentKey == _visibleId ? _visiblePlayer : null;
        }
      });
    }
    player?.addListener(_onPlayerChanged);
    _onPlayerChanged();
  }

  void _savePosition({bool started = false}) {
    final id = _visibleId;
    final player = _visiblePlayer;
    if (id == null || player == null || !_started || player.value.hasError) {
      return;
    }
    unawaited(
      widget.playback?.record(id, player.value.position, started: started),
    );
  }

  void _onPlayerChanged() {
    final player = _visiblePlayer;
    if (player != null && player.value.hasError) {
      final id = _visibleId!;
      // A decoder error resets the controller's position to zero.
      if (_started) {
        _resumeId = id;
        _resumePosition = _lastValidPosition;
      }
      _watchPlayback(null);
      _controllers.remove(id);
      unawaited(player.dispose());
      setState(() {
        _boosting = false;
        _failed.add(id);
      });
      return;
    }
    if (player != null) _lastValidPosition = player.value.position;
    final playing = player?.value.isPlaying ?? false;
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
    _screen(playing || _slide != null);
  }

  Future<void> _systemBars(bool fullscreen) async {
    try {
      await const MethodChannel(
        'com.example.tiktok_video_gallery/media_actions',
      ).invokeMethod<void>('fullscreen', fullscreen);
    } on MissingPluginException {
      // Widget tests and non-Android hosts.
    } on PlatformException catch (e) {
      debugPrint('Could not change fullscreen: $e');
    }
  }

  void _toggleFullscreen() {
    if (!widget.isActive || _modalOpen) return;
    setState(() => _hideOverlays = !_hideOverlays);
    unawaited(_systemBars(_hideOverlays));
    widget.onOverlaysVisibilityChanged?.call(_hideOverlays);
  }

  void _disposeAllControllers() {
    _boosting = false;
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
    if (index >= widget.videos.length || index == _currentIndex) return;
    _ready = null;
    _zoomed = false;
    _pauseSlide();
    _resetBoost(_currentId);
    _controllers[_currentId]?.pause();
    _userPaused = false;
    _direction = index < _currentIndex ? -1 : 1;
    _currentIndex = index;
    _syncControllersAround(index);
    setState(() {});
  }

  void _syncControllersAround(int center) {
    if (!widget.isActive ||
        !_foreground ||
        widget.photos?.checking == true ||
        widget.videos.isEmpty) {
      return;
    }
    final current = widget.videos[center];
    final neighbors = [
      for (final i in [center + _direction, center - _direction])
        if (i >= 0 && i < widget.videos.length) widget.videos[i],
    ];
    final keep = {
      current.mediaKey,
      for (final asset in neighbors) asset.mediaKey,
    };
    if (_visibleId != current.mediaKey) _watchPlayback(null);
    _failed.retainAll(keep);
    for (final id
        in _initializing.keys.where((id) => !keep.contains(id)).toList()) {
      _initializing.remove(id)?.player?.dispose();
    }
    for (final id
        in _controllers.keys.where((id) => !keep.contains(id)).toList()) {
      _controllers.remove(id)?.dispose();
    }
    final player = _controllers[current.mediaKey];
    _watchPlayback(player);
    if (current.isPhoto) {
      if (_ready != current.mediaKey) return;
    } else if (_failed.contains(current.mediaKey)) {
      return;
    }
    if (!current.isPhoto && player == null) {
      _prepare(current);
      return;
    }
    if (player != null &&
        !_userPaused &&
        !_modalOpen &&
        !player.value.isPlaying) {
      player.play();
    }
    for (final asset in neighbors.where((a) => a.isPhoto)) {
      unawaited(ThumbnailCache.shared.load(asset, 720).catchError((_) => null));
    }
    for (final asset in neighbors) {
      if (asset.isPhoto) continue;
      if (_controllers.containsKey(asset.mediaKey) ||
          _failed.contains(asset.mediaKey)) {
        continue;
      }
      _prepare(asset);
      break;
    }
  }

  Future<void> _prepare(AssetEntity asset) async {
    if (asset.isPhoto) return;
    final id = asset.mediaKey;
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

  void _resetBoost(String? id) {
    if (!_boosting) return;
    _boosting = false;
    _controllers[id]?.setPlaybackSpeed(_speed);
  }

  Future<void> _setBoost(String id, bool enabled) async {
    final player = _controllers[id];
    if (player == null || id != _currentId || enabled == _boosting) return;
    if (enabled && !(widget.playback?.adaptiveBoost ?? true)) return;
    if (enabled) _playingBeforeBoost = player.value.isPlaying;
    setState(() => _boosting = enabled);
    if (enabled) {
      final rate = _speed >= 2 ? _speed + 1 : 2.0;
      try {
        await player.setPlaybackSpeed(rate);
        if (mounted &&
            _boosting &&
            player == _visiblePlayer &&
            !player.value.isPlaying) {
          await player.play();
        }
      } on PlatformException catch (error) {
        debugPrint('Could not boost speed: $error');
        if (mounted && player == _visiblePlayer && _boosting) {
          await _setBoost(id, false);
        }
      }
    } else {
      if (!_playingBeforeBoost) await player.pause();
      if (player != _visiblePlayer || _boosting) return;
      await player.setPlaybackSpeed(_speed);
    }
  }

  void _togglePlayPause(AssetEntity asset) {
    final controller = _controllers[asset.mediaKey];
    if (controller == null || !controller.value.isInitialized) return;

    if (asset.mediaKey != _currentId) return;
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
    _sheet(true);
    final ok = await onShare(asset).whenComplete(() => _sheet(false));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not share file.')));
    }
  }

  Future<void> _openSaveSheet(AssetEntity asset) async {
    final store = widget.collectionsStore;
    if (store == null) return;
    _sheet(true);
    await showSaveToCollectionSheet(context, store, asset);
    if (mounted) _sheet(false);
    if (mounted) _syncControllersAround(_currentIndex);
  }

  Future<void> _openInfoSheet(AssetEntity asset) async {
    _sheet(true);
    await showVideoInfoSheet(
      context,
      asset,
      onRenameVideo: widget.onRenameVideo,
    );
    if (mounted) _sheet(false);
    if (mounted) {
      // A system write prompt may have recreated the player behind the sheet.
      _syncControllersAround(_currentIndex);
    }
  }

  Future<void> _confirmAndDelete(AssetEntity asset) async {
    final onDelete = widget.onDeleteVideo;
    if (onDelete == null) return;

    _sheet(true);

    var deleted = false;
    try {
      final current = _controllers[_currentId];
      if (current != null && current.value.isPlaying) await current.pause();
      if (!mounted) return;
      final confirmed = await confirmDeleteVideo(context, asset);
      if (!mounted || !confirmed) return;
      deleted = await onDelete(asset);
    } on PlatformException catch (error) {
      debugPrint('Could not delete video: $error');
    } finally {
      if (mounted) _sheet(false);
      // Android consent may have disposed and replaced the original player.
      if (mounted && (!deleted || _currentId != asset.mediaKey)) {
        _syncControllersAround(_currentIndex);
      }
    }
    if (!mounted) return;

    if (!deleted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not delete file.')));
      return;
    }

    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('File deleted.')));
  }

  Future<void> _showSortSheet() async {
    final onSelect = widget.onSelectSortOrder;
    if (onSelect == null) return;
    final order = widget.sortOrder ?? VideoSortOrder.date;
    _sheet(true);
    final selected = await showSortOrderSheet(
      context,
      order,
      includeHistory: widget.includeHistory,
    );
    if (mounted) _sheet(false);
    if (mounted && selected != null) {
      _pendingSort = selected;
      await onSelect(selected, _currentId);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.videos.isEmpty) {
      if (_selector) {
        return SafeArea(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _modes(),
                  if (widget.mode != MediaMode.videos)
                    IconButton(
                      tooltip: 'Photo sources',
                      icon: const Icon(Icons.tune),
                      onPressed: _sources,
                    ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Text(
                    widget.photos!.error ??
                        (widget.photos!.loading &&
                                widget.mode != MediaMode.videos
                            ? 'Loading photos…'
                            : 'No ${widget.mode.noun}s to show. Check filters and folders.'),
                  ),
                ),
              ),
              if (widget.photos!.error != null)
                TextButton(
                  onPressed: widget.retryPhotos,
                  child: const Text('Retry'),
                ),
            ],
          ),
        );
      }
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

    final comments = CommentsScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.likesStore,
        if (widget.collectionsStore != null) widget.collectionsStore!,
      ]),
      builder: (context, _) {
        return Stack(
          children: [
            Listener(
              onPointerDown: (e) {
                _pointers.add(e.pointer);
                _pauseSlide();
              },
              onPointerUp: _touchEnd,
              onPointerCancel: _touchEnd,
              child: PageView.builder(
                controller: _pageController,
                physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
                scrollDirection: Axis.vertical,
                itemCount: widget.videos.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final asset = widget.videos[index];
                  if (asset.isPhoto &&
                      (!widget.isActive ||
                          !_foreground ||
                          widget.photos?.enabled == false ||
                          widget.photos?.checking == true)) {
                    return const SizedBox.shrink();
                  }
                  return VideoFeedItem(
                    key: ValueKey(asset.mediaKey),
                    asset: asset,
                    current:
                        index == _currentIndex &&
                        widget.isActive &&
                        _foreground,
                    blur: widget.photos?.blurred ?? true,
                    onQuickActions: () => _quickActions(asset),
                    onComments: comments == null
                        ? null
                        : () => _openComments(comments, asset),
                    commentCount: comments?.count(asset.mediaKey) ?? 0,
                    onPhotoReady: () {
                      if (mounted && _currentId == asset.mediaKey) {
                        _ready = _currentId;
                        _schedule();
                        _syncControllersAround(_currentIndex);
                      }
                    },
                    controller: _controllers[asset.mediaKey],
                    edgeSeek: widget.playback?.edgeSeek ?? true,
                    boosting: index == _currentIndex && _boosting,
                    onBoost: (enabled) => _setBoost(asset.mediaKey, enabled),
                    onZoomChanged: (zoomed) {
                      if (asset.mediaKey == _currentId) {
                        setState(() => _zoomed = zoomed);
                        _schedule();
                      }
                    },
                    onRetry: !_failed.contains(asset.mediaKey)
                        ? null
                        : () {
                            setState(() => _failed.remove(asset.mediaKey));
                            _syncControllersAround(_currentIndex);
                          },
                    isLiked: widget.likesStore.isLiked(asset.mediaKey),
                    isSaved:
                        widget.collectionsStore?.isSavedInAnyCollection(
                          asset.mediaKey,
                        ) ??
                        false,
                    isPaused: index == _currentIndex && _userPaused,
                    hideOverlays: _hideOverlays,
                    onTogglePlayPause: () => _togglePlayPause(asset),
                    onToggleFullscreen: _toggleFullscreen,
                    seekSeconds: widget.playback?.seekSeconds ?? 10,
                    onToggleLike: () =>
                        widget.likesStore.toggleLike(asset.mediaKey),
                    onDoubleTapLike: () =>
                        widget.likesStore.like(asset.mediaKey),
                    onSave: widget.collectionsStore != null
                        ? () => _openSaveSheet(asset)
                        : null,
                    onShare: widget.onShareVideo != null
                        ? () => _shareVideo(asset)
                        : null,
                  );
                },
              ),
            ),
            if (_selector && !_hideOverlays && !_zoomed)
              Positioned(
                right: 12,
                top: MediaQuery.paddingOf(context).top + 8,
                child: _modes(),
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
                      tooltip: 'Back',
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
              ),
            if (!_photo)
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
          ],
        );
      },
    );
  }
}
