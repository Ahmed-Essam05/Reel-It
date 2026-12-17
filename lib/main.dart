import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'pages/album_videos_page.dart';
import 'pages/home_page.dart';
import 'pages/permission_gate_page.dart';
import 'pages/saved_library_page.dart';
import 'pages/settings_page.dart';
import 'pages/video_feed_page.dart';
import 'services/catalog_source.dart';
import 'services/collections_store.dart';
import 'services/library_database.dart';
import 'services/comments_store.dart';
import 'services/likes_store.dart';
import 'services/media.dart';
import 'services/playback_store.dart';
import 'services/sort_store.dart';
import 'services/thumbnail_cache.dart';
import 'services/video_index.dart';
import 'services/video_library_service.dart';
import 'widgets/video_selection.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OfflineVideoApp());
}

class OfflineVideoApp extends StatelessWidget {
  const OfflineVideoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Reel gallery',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Color(0xff1c1c20),
          showDragHandle: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          centerTitle: false,
          scrolledUnderElevation: 0,
          titleTextStyle: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 21,
            color: Colors.white,
          ),
        ),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        ),
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF2C55),
          surface: Colors.black,
        ),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const String _manageMediaPromptedKey = 'prompted_manage_media';

  final VideoLibraryService _libraryService = VideoLibraryService();
  final LikesStore _likesStore = LikesStore();
  final CollectionsStore _collectionsStore = CollectionsStore();
  final _playback = PlaybackStore();
  late final _batch = BatchActions(
    share: _libraryService.shareVideos,
    delete: _deleteSelected,
  );
  final SortStore _sortStore = SortStore();
  final _feedSort = SortStore(storageKey: 'feed_sort_order');
  final _photos = PhotoSettings();
  final _home = ValueNotifier<List<AssetEntity>>(const []);
  int _photoEpoch = 0;
  Future<void> _photoQueue = Future.value();
  bool _videoAccess = false;
  bool get _checking => _photos.checking;
  final _visible = ValueNotifier<List<AssetEntity>>(const []);
  final _saved = ValueNotifier<List<AssetEntity>>(const []);
  final _feed = ValueNotifier<List<AssetEntity>>(const []);
  int _feedRequest = 0;
  List<AssetEntity> _shuffle = const [];
  final GlobalKey<NavigatorState> _homeNavKey = GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _savedNavKey = GlobalKey<NavigatorState>();
  final ValueNotifier<int> _tabIndexNotifier = ValueNotifier<int>(0);
  final _catalog = ValueNotifier<List<AssetEntity>>(const []);

  Database? _database;
  CommentsStore? _comments;
  bool _fullAccess = false;
  Future<void>? _initialLibraryLoad;
  int _sortRequest = 0;
  int _tabIndex = 0;
  bool _hideBottomBar = false;
  bool _loading = true;
  bool _catalogComplete = false;
  bool _catalogFailed = false;
  bool _hasPermission = false;
  bool _permanentlyDenied = false;
  List<AssetEntity> get _videos => _catalog.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _photos.home.addListener(_syncHome);
    _photos.feed.addListener(_syncFeedMode);
    _photos.addListener(_syncVisibility);
    _catalog.addListener(_syncVisibility);
    _playback.addListener(_onPlaybackSettings);
    _collectionsStore.visibleInSaved = (id) =>
        VideoIndex(_saved.value)[id] != null;
    _initApp();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _photoEpoch++;
    _photos.dispose();
    _home.dispose();
    _comments?.dispose();
    _database?.close();
    _playback.dispose();
    _likesStore.dispose();
    _collectionsStore.dispose();
    _sortStore.dispose();
    _tabIndexNotifier.dispose();
    _visible.dispose();
    _saved.dispose();
    _feed.dispose();
    _feedSort.dispose();
    _catalog.dispose();
    super.dispose();
  }

  Future<void> _initApp() async {
    try {
      final db = _database ?? await openLibraryDatabase();
      if (!mounted) {
        await db.close();
        return;
      }
      _database = db;
      _comments ??= CommentsStore(db);
      await Future.wait([
        _likesStore.load(database: db),
        _collectionsStore.load(database: db),
        _sortStore.load(),
        _feedSort.load(),
        _playback.load(db),
        _comments!.load(),
        _photos.load(),
      ]);
    } catch (error) {
      debugPrint('Could not open the library: $error');
      if (mounted) {
        setState(() {
          _loading = false;
          _catalogFailed = true;
        });
      }
      return;
    }
    if (mounted) await _requestAndLoadVideos();
  }

  Future<void> _requestAndLoadVideos() async {
    setState(() {
      _loading = true;
      _catalogFailed = false;
      _catalogComplete = false;
    });

    final permission = _photos.enabled
        ? await _libraryService.currentPermission()
        : await _libraryService.requestVideoPermission();
    if (!mounted) return;
    await _loadWithPermission(permission);
  }

  Future<void> _loadWithPermission(PermissionState permission) async {
    _videoAccess = permission.hasAccess;
    if (!permission.hasAccess && _photos.enabled) {
      _catalogComplete = true;
      _publishCatalog([]);
      await _checkPhotos();
      if (mounted && !_photos.enabled) {
        setState(() {
          _hasPermission = false;
          _catalogComplete = false;
        });
      }
      return;
    }
    if (!permission.hasAccess) {
      setState(() {
        _hasPermission = false;
        _permanentlyDenied = permission == PermissionState.denied;
        _loading = false;
      });
      return;
    }

    _fullAccess = permission.isAuth;
    try {
      await (_initialLibraryLoad = _loadCatalog());
    } on PlatformException {
      if (mounted) {
        setState(() {
          _loading = false;
          _catalogFailed = true;
        });
      }
      return;
    }
    if (mounted && _photos.enabled && !_photos.loading) {
      unawaited(_checkPhotos());
    }
    if (mounted) await _maybePromptManageMedia();
  }

  Set<String> _hidden = {};
  bool _filterSaved = true;
  void _onPlaybackSettings() {
    if (_filterSaved == _playback.filterSaved &&
        setEquals(_hidden, _playback.hidden)) {
      return;
    }
    _syncVisibility();
  }

  void _syncVisibility() {
    _hidden = _playback.hidden;
    _filterSaved = _playback.filterSaved;
    final folders = _photos.folders;
    final all = _photos.enabled && folders != null
        ? _videos
              .where((a) => !a.isPhoto || folders.contains(folderOf(a)))
              .toList()
        : _videos;
    _saved.value = _playback.visibleVideos(all, saved: true);
    _visible.value = _playback.visibleVideos(all);
    _syncHome();
    _syncFeedMode();
  }

  void _syncHome() {
    _home.value = _photos.enabled
        ? _photos.home.apply(_visible.value)
        : _visible.value;
  }

  void _syncFeedMode() => unawaited(_refreshFeed());

  Future<void> _refreshFeed({
    bool changedOrder = false,
    String? currentId,
  }) async {
    final request = ++_feedRequest;
    final order = _feedSort.sortOrder;
    if (order == VideoSortOrder.random) {
      _shuffle = changedOrder
          ? freshShuffle(_visible.value, _feed.value, currentId: currentId)
          : keepShuffle(_shuffle, _visible.value);
      _feed.value = _photos.enabled ? _photos.feed.apply(_shuffle) : _shuffle;
      return;
    }
    _shuffle = const [];
    final videos = _photos.enabled
        ? _photos.feed.apply(_visible.value)
        : _visible.value;
    if (order == _sortStore.sortOrder) {
      _feed.value = videos;
      return;
    }
    // Keep the current page by identity until the new order is ready.
    if (videos.isEmpty) {
      _feed.value = videos;
      return;
    }
    final sorted = await _libraryService.sortVideos(videos, order);
    if (mounted && request == _feedRequest) _feed.value = sorted;
  }

  Future<void> _selectFeedSort(VideoSortOrder order, String? currentId) async {
    await _feedSort.setSortOrder(order);
    if (mounted) await _refreshFeed(changedOrder: true, currentId: currentId);
  }

  void _publishCatalog(List<AssetEntity> videos) {
    if (!mounted) return;
    setState(() {
      _hasPermission = true;
      _permanentlyDenied = false;
      _catalog.value = videos;
      _loading = false;
    });
  }

  Future<void> _loadCatalog() async {
    final sortedVideos = await _libraryService.loadCatalog(
      _sortStore.sortOrder,
      _publishCatalog,
      database: _fullAccess ? _database : null,
    );
    _catalogComplete = true;
    _publishCatalog(sortedVideos);
  }

  bool _refreshing = false;
  int _edits = 0;

  Future<void> _dropPhotos({String? reason}) async {
    _photoEpoch++;
    _photos.error = reason;
    _photos.busy = false;
    _libraryService.clearPhotos();
    ThumbnailCache.shared.evict(photoKey);
    if (_photos.enabled && reason != null) {
      // Dismiss any photo actions still covering a viewer after permission loss.
      for (final key in [_homeNavKey, _savedNavKey]) {
        key.currentState?.popUntil((route) => route is! PopupRoute);
      }
      Navigator.of(context).popUntil((route) => route is! PopupRoute);
    }
    unawaited(_cancelPhotoWork());
    _catalog.value = _videos.where((v) => !v.isPhoto).toList();
    await Future.wait([_photos.enable(false), _clearPhotoTables()]);
    if (mounted && !_videoAccess && !_photos.enabled) {
      setState(() {
        _hasPermission = false;
        _catalogComplete = false;
      });
    }
  }

  Future<void> _cancelPhotoWork() async {
    try {
      await CatalogSource.channel.invokeMethod<void>('cancelPhotos');
    } on MissingPluginException {
      return;
    } on PlatformException catch (e) {
      debugPrint('Photo cleanup: $e');
    }
  }

  Future<void> _clearPhotoTables() async {
    final batch = _database!.batch();
    batch.delete('photo_snapshot');
    batch.delete('photos');
    await batch.commit(noResult: true);
  }

  Future<void> _mergePhotos(List<AssetEntity> images, int epoch) async {
    final order = _sortStore.sortOrder;
    final base = _videos;
    final combined = [...base.where((a) => !a.isPhoto), ...images];
    final result = order == VideoSortOrder.random
        ? keepShuffle(base, combined)
        : await _libraryService.sortVideos(combined, order);
    if (!mounted || epoch != _photoEpoch || !_photos.enabled) return;
    if (base != _videos || order != _sortStore.sortOrder) {
      return _mergePhotos(images, epoch);
    }
    _publishCatalog(result);
  }

  Future<void> _checkPhotos({
    bool request = false,
    bool reselect = false,
    bool refresh = false,
  }) async {
    if (_photos.busy) return;
    final previousError = _photos.error;
    if (!_catalogComplete && _hasPermission) await _initialLibraryLoad;
    if (!mounted) return;
    final epoch = ++_photoEpoch;
    bool valid() => mounted && epoch == _photoEpoch;
    _photos.busy = true;
    _photos.error = null;
    _photos.changed();
    try {
      final access = await _libraryService.photoPermission(
        request: request,
        reselect: reselect,
      );
      if (!valid()) return;
      if (!access.hasAccess) {
        await _dropPhotos(
          reason: 'Photo access unavailable. Retry or open App Settings.',
        );
        return;
      }
      final wasLimited = _photos.limited;
      _photos.limited = !access.isAuth;
      if (!_photos.enabled) await _photos.enable(true);
      if (!valid()) return;
      if (refresh &&
          previousError == null &&
          !wasLimited &&
          access.isAuth &&
          !_photos.loading &&
          !await CatalogSource.hasChanges(_database!, photo: true)) {
        return;
      }
      if (!valid()) return;
      if (!access.isAuth || wasLimited) {
        ThumbnailCache.shared.evict(photoKey);
        _libraryService.clearPhotos();
        await _cancelPhotoWork();
        await _clearPhotoTables();
      }
      if (!valid()) return;
      _photos.busy = false;
      _photos.loading = true;
      _photos.changed();
      _photoQueue = _photoQueue.then((_) async {
        if (!valid()) return;
        try {
          final progressive = !_videos.any((v) => v.isPhoto);
          var published = Future<void>.value();
          final images = await _libraryService.loadCatalog(
            _sortStore.sortOrder,
            (page) {
              if (valid() && progressive) {
                published = published.then((_) async {
                  if (valid()) await _mergePhotos(page, epoch);
                });
              }
            },
            database: access.isAuth ? _database : null,
            photo: true,
            valid: valid,
          );
          await published;
          if (valid()) await _mergePhotos(images, epoch);
        } catch (e) {
          if (!valid()) return;
          debugPrint('Photo scan: $e');
          await _mergePhotos([], epoch);
          _photos.error = 'Could not load photos. Tap Retry.';
        } finally {
          if (valid()) {
            _photos.loading = false;
            _photos.changed();
          }
        }
      });
      if (refresh || reselect) await _photoQueue;
    } catch (e) {
      if (valid()) {
        await _dropPhotos(
          reason: 'Could not check photos. Retry or open App Settings.',
        );
      }
    } finally {
      if (valid()) {
        _photos.busy = false;
        _photos.changed();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (_catalogComplete && !_photos.busy && !_checking) {
        setState(() => _photos.checking = true);
      }
      return;
    }
    final atGate = !_loading && !_catalogFailed && !_hasPermission;
    if ((_catalogComplete || atGate) && !_refreshing) {
      unawaited(_refreshOnResume());
    }
  }

  Future<void> _refreshOnResume() async {
    _refreshing = true;
    final edits = _edits;
    try {
      final permission = await _libraryService.currentPermission();
      if (!mounted) return;
      if (!_catalogComplete) {
        if (!_loading && !_hasPermission && permission.hasAccess) {
          setState(() => _loading = true);
          await _loadWithPermission(permission);
        }
        return;
      }
      final previous = _videoAccess;
      _videoAccess = permission.hasAccess;
      if (!_videoAccess) {
        _catalog.value = _videos.where((a) => a.isPhoto).toList();
        if (!_photos.enabled) {
          _catalogComplete = false;
          setState(() => _hasPermission = false);
          return;
        }
      }
      if (_photos.enabled && !_photos.busy) await _checkPhotos(refresh: true);
      if (!mounted || !_videoAccess) return;
      if (previous &&
          _fullAccess &&
          permission.isAuth &&
          !await CatalogSource.hasChanges(_database!)) {
        return;
      }
      _fullAccess = permission.isAuth;
      final order = _sortStore.sortOrder;
      final updated = await _libraryService.loadCatalog(
        order,
        (_) {},
        database: _fullAccess ? _database : null,
      );
      if (!mounted || edits != _edits) return;
      final combined = [...updated, ..._videos.where((a) => a.isPhoto)];
      final sorted = order == VideoSortOrder.random
          ? keepShuffle(_videos, combined)
          : await _libraryService.sortVideos(combined, order);
      if (mounted && edits == _edits && order == _sortStore.sortOrder) {
        _publishCatalog(sorted);
      }
    } catch (error) {
      debugPrint('Could not refresh the library: $error');
      if (mounted && _photos.enabled && _photos.limited) {
        _catalog.value = _videos.where((a) => !a.isPhoto).toList();
      }
    } finally {
      _refreshing = false;
      if (mounted) {
        setState(() => _photos.checking = false);
        _photos.changed();
      }
    }
  }

  Future<void> _maybePromptManageMedia() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_manageMediaPromptedKey) == true) return;
    await prefs.setBool(_manageMediaPromptedKey, true);

    final canManage = await _libraryService.canManageMedia();
    if (canManage || !mounted) return;

    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.grey.shade900,
        title: const Text(
          'Quick Video Management?',
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          'Want to delete or rename videos without Android asking for confirmation every single time? Allow this once in settings and you\'re all set.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Maybe Later'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFF2C55),
            ),
            child: const Text('Allow'),
          ),
        ],
      ),
    );

    if (shouldOpen == true) {
      await _libraryService.requestManageMedia();
    }
  }

  Future<void> _selectSortOrder(
    VideoSortOrder order,
    List<AssetEntity> visible,
    String? currentId,
  ) async {
    final request = ++_sortRequest;
    await _initialLibraryLoad;
    if (!mounted || request != _sortRequest) return;
    await _sortStore.setSortOrder(order);
    final base = _videos;
    final sortedVideos = order == VideoSortOrder.random
        ? freshShuffle(base, visible, currentId: currentId)
        : await _libraryService.sortVideos(base, order);
    if (mounted && request == _sortRequest && base != _videos) {
      return _selectSortOrder(order, visible, currentId);
    }
    if (!mounted || request != _sortRequest) return;

    setState(() {
      _catalog.value = sortedVideos;
    });
  }

  Future<bool> _renameVideo(AssetEntity asset, String newName) async {
    await _initialLibraryLoad;
    await _photoQueue;
    if (!mounted || VideoIndex(_videos)[asset.mediaKey] == null) return false;
    final renamed = await _libraryService.renameVideo(asset, newName);
    if (!renamed || !mounted) return false;

    _edits++;
    final refreshed = await _libraryService.refreshAsset(asset.mediaKey);
    final updated =
        refreshed ??
        asset.copyWith(
          title: VideoLibraryService.fileName(asset, newName),
          modifiedDateSecond: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        );
    if (!mounted) return true;
    final renamedAsset = updated.relativePath != null
        ? updated
        : updated.copyWith(relativePath: asset.relativePath);
    final base = _videos;
    final replaced = _videos
        .map((v) => v.mediaKey == asset.mediaKey ? renamedAsset : v)
        .toList(growable: false);
    final sorted = _sortStore.sortOrder == VideoSortOrder.random
        ? replaced
        : await _libraryService.sortVideos(replaced, _sortStore.sortOrder);
    if (!mounted) return true;
    if (base == _videos) _publishCatalog(sorted);
    return true;
  }

  Future<bool> _deleteVideo(AssetEntity asset) async {
    await _initialLibraryLoad;
    await _photoQueue;
    if (!mounted || VideoIndex(_videos)[asset.mediaKey] == null) return false;
    final deleted = await _libraryService.deleteVideo(asset.mediaKey);
    if (!deleted || !mounted) return false;

    await _removeDeleted({asset.mediaKey});
    return true;
  }

  Future<Set<String>> _deleteSelected(Set<String> ids) async {
    await _initialLibraryLoad;
    if (!mounted) return {};
    await _photoQueue;
    if (!mounted) return {};
    final present = ids.intersection(_videos.map((v) => v.mediaKey).toSet());
    final removed = await _libraryService.deleteVideos(present);
    if (mounted && removed.isNotEmpty) await _removeDeleted(removed);
    return removed;
  }

  Future<void> _removeDeleted(Set<String> ids) async {
    _edits++;
    ThumbnailCache.shared.evict(ids.contains);
    await Future.wait([
      _likesStore.removeMany(ids),
      _collectionsStore.removeVideosEverywhere(ids),
      _playback.forget(ids),
    ]);
    if (mounted) {
      _publishCatalog(
        _videos.where((v) => !ids.contains(v.mediaKey)).toList(growable: false),
      );
    }
  }

  void _openHistory() {
    _savedNavKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder(
          valueListenable: _visible,
          builder: (_, videos, _) => AlbumVideosPage(
            title: 'Watch history',
            kind: AlbumKind.history,
            allVideos: videos,
            playback: _playback,
            batch: _batch,
            likesStore: _likesStore,
            collectionsStore: _collectionsStore,
            sortVideos: _libraryService.sortVideos,
            activeTabListenable: _tabIndexNotifier,
            tabIndex: 2,
            onOverlaysVisibilityChanged: _handleOverlaysVisibilityChanged,
            onShareVideo: _libraryService.shareVideo,
            onRenameVideo: _renameVideo,
            onDeleteVideo: _deleteVideo,
          ),
        ),
      ),
    );
  }

  void _onSelectTab(int index) {
    final leaving = _tabIndex == 0
        ? _homeNavKey.currentState
        : _tabIndex == 2
        ? _savedNavKey.currentState
        : null;
    // Pop nested viewers and local selection history, retaining the root grid.
    leaving?.popUntil(
      (route) => route.isFirst && !route.willHandlePopInternally,
    );
    if (index == _tabIndex) return;

    setState(() {
      _tabIndex = index;
      _tabIndexNotifier.value = index;
      _hideBottomBar = false;
    });
  }

  void _handleOverlaysVisibilityChanged(bool hidden) {
    if (_hideBottomBar != hidden && mounted) {
      setState(() => _hideBottomBar = hidden);
    }
  }

  Future<void> _handlePopInvoked(bool didPop, Object? _) async {
    if (didPop) return;

    final nav = _tabIndex == 0
        ? _homeNavKey.currentState
        : (_tabIndex == 2 ? _savedNavKey.currentState : null);
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }

    if (_tabIndex != 0) {
      _onSelectTab(0);
      return;
    }

    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFFFF2C55)),
        ),
      );
    }

    if (_catalogFailed) {
      return Scaffold(
        body: Center(
          child: TextButton(
            onPressed: _initApp,
            child: const Text(
              'Could not load the video library. Tap to retry.',
            ),
          ),
        ),
      );
    }

    if (!_hasPermission) {
      return PermissionGatePage(
        isPermanentlyDenied: _permanentlyDenied,
        onRequestPermission: _requestAndLoadVideos,
        onOpenSettings: _libraryService.openAppSettings,
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _handlePopInvoked,
      child: Offstage(
        offstage: _checking,
        child: Scaffold(
          backgroundColor: Colors.black,
          extendBody: true,
          body: CommentsScope(
            notifier: _comments!,
            child: IndexedStack(
              index: _tabIndex,
              children: [
                Navigator(
                  key: _homeNavKey,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => ValueListenableBuilder<List<AssetEntity>>(
                      valueListenable: _home,
                      builder: (_, videos, _) => HomePage(
                        photos: _photos,
                        mode: _photos.home.mode,
                        retryPhotos: () => _checkPhotos(request: true),
                        sortVideos: _libraryService.sortVideos,
                        playback: _playback,
                        batch: _batch,

                        onSettings: () => _homeNavKey.currentState!.push(
                          MaterialPageRoute<void>(
                            builder: (_) => SettingsPage(
                              store: _playback,
                              catalog: _catalog,
                              photos: _photos,
                              togglePhotos: (value) => value
                                  ? _checkPhotos(request: true)
                                  : _dropPhotos(),
                              reselect: () => _checkPhotos(reselect: true),
                            ),
                          ),
                        ),
                        loadingMore: !_catalogComplete,
                        videos: videos,
                        likesStore: _likesStore,
                        collectionsStore: _collectionsStore,
                        sortOrder: _sortStore.sortOrder,
                        onSelectSortOrder: _selectSortOrder,
                        activeTabListenable: _tabIndexNotifier,
                        tabIndex: 0,
                        onOverlaysVisibilityChanged:
                            _handleOverlaysVisibilityChanged,
                        onShareVideo: _libraryService.shareVideo,
                        onRenameVideo: _renameVideo,
                        onDeleteVideo: _deleteVideo,
                      ),
                    ),
                  ),
                ),
                TickerMode(
                  enabled: _tabIndex == 1,
                  child: ValueListenableBuilder(
                    valueListenable: _feed,
                    builder: (_, videos, _) => VideoFeedPage(
                      photos: _photos,
                      mode: _photos.feed.mode,
                      retryPhotos: () => _checkPhotos(request: true),
                      playback: _playback,
                      videos: videos,
                      likesStore: _likesStore,
                      collectionsStore: _collectionsStore,
                      isActive: _tabIndex == 1,
                      sortOrder: _feedSort.sortOrder,
                      onSelectSortOrder: _selectFeedSort,
                      onOverlaysVisibilityChanged:
                          _handleOverlaysVisibilityChanged,
                      onShareVideo: _libraryService.shareVideo,
                      onRenameVideo: _renameVideo,
                      onDeleteVideo: _deleteVideo,
                    ),
                  ),
                ),
                Navigator(
                  key: _savedNavKey,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => ValueListenableBuilder<List<AssetEntity>>(
                      valueListenable: _saved,
                      builder: (_, videos, _) => !_catalogComplete
                          ? const Center(child: CircularProgressIndicator())
                          : SavedLibraryPage(
                              onHistory: _openHistory,
                              photos: _photos,
                              allVideos: videos,
                              playback: _playback,
                              batch: _batch,
                              catalog: _saved,
                              likesStore: _likesStore,
                              collectionsStore: _collectionsStore,
                              sortVideos: _libraryService.sortVideos,
                              activeTabListenable: _tabIndexNotifier,
                              tabIndex: 2,
                              onOverlaysVisibilityChanged:
                                  _handleOverlaysVisibilityChanged,
                              onShareVideo: _libraryService.shareVideo,
                              onRenameVideo: _renameVideo,
                              onDeleteVideo: _deleteVideo,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: IgnorePointer(
            ignoring: _hideBottomBar,
            child: AnimatedOpacity(
              opacity: _hideBottomBar ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 250),
              child: BottomNavigationBar(
                currentIndex: _tabIndex,
                onTap: _onSelectTab,
                backgroundColor: Colors.black,
                selectedItemColor: Colors.white,
                unselectedItemColor: Colors.white54,
                type: BottomNavigationBarType.fixed,
                items: const [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.home_outlined),
                    activeIcon: Icon(Icons.home_rounded),
                    label: 'Home',
                  ),
                  BottomNavigationBarItem(
                    icon: _TikTokFeedIcon(active: false),
                    activeIcon: _TikTokFeedIcon(active: true),
                    label: 'Feed',
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.bookmark_outline_rounded),
                    activeIcon: Icon(Icons.bookmark_rounded),
                    label: 'Saved',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TikTokFeedIcon extends StatelessWidget {
  const _TikTokFeedIcon({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 28,
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (active) ...[
            const Positioned(
              left: 3,
              top: 1,
              child: Icon(
                Icons.music_note_rounded,
                size: 22,
                color: Color(0xFF25F4EE),
              ),
            ),
            const Positioned(
              right: 3,
              bottom: 1,
              child: Icon(
                Icons.music_note_rounded,
                size: 22,
                color: Color(0xFFFE2C55),
              ),
            ),
          ],
          Icon(
            Icons.music_note_rounded,
            size: 22,
            color: active ? Colors.white : Colors.white54,
          ),
        ],
      ),
    );
  }
}
