import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pages/home_page.dart';
import 'pages/permission_gate_page.dart';
import 'pages/saved_library_page.dart';
import 'pages/video_feed_page.dart';
import 'services/collections_store.dart';
import 'services/likes_store.dart';
import 'services/sort_store.dart';
import 'services/video_library_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OfflineVideoApp());
}

class OfflineVideoApp extends StatelessWidget {
  const OfflineVideoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Reel It',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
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

class _HomeShellState extends State<HomeShell> {
  static const String _manageMediaPromptedKey = 'prompted_manage_media';

  final VideoLibraryService _libraryService = VideoLibraryService();
  final LikesStore _likesStore = LikesStore();
  final CollectionsStore _collectionsStore = CollectionsStore();
  final SortStore _sortStore = SortStore();
  final GlobalKey<NavigatorState> _homeNavKey = GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _savedNavKey = GlobalKey<NavigatorState>();
  final ValueNotifier<int> _tabIndexNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> _contentVersion = ValueNotifier<int>(0);

  int _tabIndex = 0;
  bool _hideBottomBar = false;
  bool _loading = true;
  bool _hasPermission = false;
  bool _permanentlyDenied = false;
  List<AssetEntity> _videos = const <AssetEntity>[];

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  @override
  void dispose() {
    _likesStore.dispose();
    _collectionsStore.dispose();
    _sortStore.dispose();
    _tabIndexNotifier.dispose();
    _contentVersion.dispose();
    super.dispose();
  }

  Future<void> _initApp() async {
    await Future.wait([
      _likesStore.load(),
      _collectionsStore.load(),
      _sortStore.load(),
    ]);
    await _requestAndLoadVideos();
  }

  Future<void> _requestAndLoadVideos() async {
    setState(() => _loading = true);

    final permission = await _libraryService.requestVideoPermission();
    if (!mounted) return;

    if (!permission.hasAccess) {
      setState(() {
        _hasPermission = false;
        _permanentlyDenied = permission == PermissionState.denied;
        _loading = false;
      });
      return;
    }

    final videos = await _libraryService.loadAllVideos();
    final sortedVideos = await _libraryService.sortVideos(
      videos,
      _sortStore.sortOrder,
    );
    if (!mounted) return;

    setState(() {
      _hasPermission = true;
      _permanentlyDenied = false;
      _videos = sortedVideos;
      _loading = false;
    });
    _contentVersion.value++;

    await _maybePromptManageMedia();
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

  Future<void> _selectSortOrder(VideoSortOrder order) async {
    await _sortStore.setSortOrder(order);
    final sortedVideos = await _libraryService.sortVideos(_videos, order);
    if (!mounted) return;

    setState(() {
      _videos = sortedVideos;
    });
    _contentVersion.value++;
  }

  Future<bool> _renameVideo(AssetEntity asset, String newName) async {
    final renamed = await _libraryService.renameVideo(asset, newName);
    if (!renamed || !mounted) return false;

    final updated = await _libraryService.refreshAsset(asset.id);
    if (!mounted) return true;

    if (updated != null) {
      final replaced = _videos
          .map((v) => v.id == asset.id ? updated : v)
          .toList(growable: false);
      final sorted = _sortStore.sortOrder == VideoSortOrder.name
          ? await _libraryService.sortVideos(replaced, VideoSortOrder.name)
          : replaced;
      if (!mounted) return true;
      setState(() => _videos = sorted);
      _contentVersion.value++;
    }
    return true;
  }

  Future<bool> _deleteVideo(AssetEntity asset) async {
    final deleted = await _libraryService.deleteVideo(asset.id);
    if (!deleted || !mounted) return false;

    await _likesStore.remove(asset.id);
    await _collectionsStore.removeVideoEverywhere(asset.id);
    if (!mounted) return true;

    setState(() {
      _videos = _videos
          .where((v) => v.id != asset.id)
          .toList(growable: false);
    });
    _contentVersion.value++;
    return true;
  }

  void _onSelectTab(int index) {
    if (index == _tabIndex) {
      final nav = index == 0
          ? _homeNavKey.currentState
          : (index == 2 ? _savedNavKey.currentState : null);
      nav?.popUntil((route) => route.isFirst);
      if (_hideBottomBar) {
        setState(() => _hideBottomBar = false);
      }
      return;
    }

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
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBody: true,
        body: IndexedStack(
          index: _tabIndex,
          children: [
            Navigator(
              key: _homeNavKey,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => ValueListenableBuilder<int>(
                  valueListenable: _contentVersion,
                  builder: (_, _, _) => HomePage(
                    videos: _videos,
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
            VideoFeedPage(
              videos: _videos,
              likesStore: _likesStore,
              collectionsStore: _collectionsStore,
              isActive: _tabIndex == 1,
              sortOrder: _sortStore.sortOrder,
              onSelectSortOrder: _selectSortOrder,
              onOverlaysVisibilityChanged: _handleOverlaysVisibilityChanged,
              onShareVideo: _libraryService.shareVideo,
              onRenameVideo: _renameVideo,
              onDeleteVideo: _deleteVideo,
            ),
            Navigator(
              key: _savedNavKey,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => ValueListenableBuilder<int>(
                  valueListenable: _contentVersion,
                  builder: (_, _, _) => SavedLibraryPage(
                    allVideos: _videos,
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
