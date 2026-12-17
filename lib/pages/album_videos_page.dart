import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/video_feed_page.dart';
import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/media.dart';
import '../services/playback_store.dart';
import '../services/sort_store.dart';
import '../services/video_index.dart';
import '../widgets/media_controls.dart';
import '../widgets/sort_order_sheet.dart';
import '../widgets/video_grid_tile.dart';
import '../widgets/video_selection.dart';

enum AlbumKind { likedVideos, likedPhotos, history, collection }

/// Displays videos inside either the built-in "Liked" album or a custom
/// collection, with sorting support.
class AlbumVideosPage extends StatefulWidget {
  const AlbumVideosPage({
    super.key,
    this.playback,
    this.batch,
    required this.title,
    this.kind = AlbumKind.collection,
    this.photos,
    required this.allVideos,
    required this.likesStore,
    required this.collectionsStore,
    required this.sortVideos,
    this.initialSortOrder = VideoSortOrder.date,
    this.activeTabListenable,
    this.tabIndex = 2,
    this.onOverlaysVisibilityChanged,
    this.onShareVideo,
    this.onRenameVideo,
    this.onDeleteVideo,
  });

  final String title;
  final PhotoSettings? photos;
  final AlbumKind kind;
  bool get isLikedAlbum =>
      kind == AlbumKind.likedPhotos || kind == AlbumKind.likedVideos;
  bool get isHistory => kind == AlbumKind.history;
  final List<AssetEntity> allVideos;
  final PlaybackStore? playback;
  final BatchActions? batch;
  final LikesStore likesStore;
  final CollectionsStore collectionsStore;
  final Future<List<AssetEntity>> Function(
    List<AssetEntity> videos,
    VideoSortOrder order,
  )
  sortVideos;
  final VideoSortOrder initialSortOrder;
  final ValueListenable<int>? activeTabListenable;
  final int tabIndex;
  final ValueChanged<bool>? onOverlaysVisibilityChanged;
  final Future<bool> Function(AssetEntity asset)? onShareVideo;
  final Future<bool> Function(AssetEntity asset, String newName)? onRenameVideo;
  final Future<bool> Function(AssetEntity asset)? onDeleteVideo;

  @override
  State<AlbumVideosPage> createState() => _AlbumVideosPageState();
}

class _AlbumVideosPageState extends State<AlbumVideosPage> with VideoSelection {
  MediaMode _chosen = MediaMode.all;
  bool _modeChanged = false;
  bool get _mixed =>
      widget.kind == AlbumKind.collection && widget.photos?.enabled == true;
  MediaMode get _mode => _mixed
      ? _chosen
      : widget.kind == AlbumKind.likedPhotos
      ? MediaMode.photos
      : MediaMode.videos;
  String get _modeKey => 'album_mode_${widget.title}';
  Future<void> _chooseMode(MediaMode mode) async {
    _modeChanged = true;
    setState(() => _chosen = mode);
    await _recomputeVideos();
    final prefs = await SharedPreferences.getInstance();
    if (mounted) await prefs.setString(_modeKey, _chosen.name);
  }

  late VideoSortOrder _sortOrder;
  final _feedVideos = ValueNotifier<List<AssetEntity>>(const []);
  final _grid = ScrollController();
  List<String>? _watchOrder;
  List<AssetEntity> _sortedVideos = const <AssetEntity>[];

  @override
  void initState() {
    super.initState();
    _sortOrder = widget.isHistory
        ? VideoSortOrder.history
        : widget.initialSortOrder;
    if (!widget.isHistory) _loadOrder();
    if (widget.isHistory) {
      widget.playback!.history.addListener(_historyChanged);
    } else if (!widget.isLikedAlbum) {
      widget.collectionsStore.addListener(_recomputeVideos);
    }
    widget.likesStore.addListener(_likesChanged);
    widget.activeTabListenable?.addListener(_onTabChanged);
    _recomputeVideos();
  }

  void _historyChanged() {
    if (_watchOrder == null) _recomputeVideos();
  }

  void _likesChanged() {
    if (widget.isLikedAlbum) {
      _recomputeVideos();
    } else {
      setState(() {}); // Only the heart badges changed.
    }
  }

  @override
  void didUpdateWidget(covariant AlbumVideosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.kind == AlbumKind.likedPhotos &&
        widget.photos?.enabled == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) {
          final nav = Navigator.of(context);
          nav.popUntil((r) => r == route);
          nav.pop();
        }
      });
      return;
    }
    if (oldWidget.allVideos != widget.allVideos) {
      // Keep the open feed in album order while refreshing renamed assets.
      if (_feedVideos.value.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _feedVideos.value.isEmpty) return;
          final catalog = VideoIndex(widget.allVideos);
          _feedVideos.value = [
            for (final video in _feedVideos.value)
              if (catalog[video.mediaKey] case final AssetEntity updated)
                updated,
          ];
        });
      }
      _recomputeVideos();
    }
  }

  @override
  void dispose() {
    widget.activeTabListenable?.removeListener(_onTabChanged);
    if (widget.isHistory) {
      widget.playback!.history.removeListener(_historyChanged);
    } else if (!widget.isLikedAlbum) {
      widget.collectionsStore.removeListener(_recomputeVideos);
    }
    widget.likesStore.removeListener(_likesChanged);
    _grid.dispose();
    _feedVideos.dispose();
    super.dispose();
  }

  String get _sortKey => widget.kind == AlbumKind.likedPhotos
      ? 'liked_photo_sort'
      : widget.isLikedAlbum
      ? 'liked_sort'
      : 'album_sort_${widget.title}';
  bool _userSorted = false;

  Future<void> _loadOrder() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    if (_mixed && !_modeChanged) {
      _chosen = MediaMode.read(prefs.getString(_modeKey), MediaMode.all);
      _recomputeVideos();
    }
    final saved = prefs.getString(_sortKey);
    if (!mounted || _userSorted || saved == null) return;
    final order = VideoSortOrder.fromStorageValue(saved);
    if (order == _sortOrder || order == VideoSortOrder.history) return;
    _sortOrder = order;
    await _recomputeVideos(reordered: true);
  }

  bool _dirty = false;
  int _request = 0;

  void _onTabChanged() {
    if (_dirty && widget.activeTabListenable?.value == widget.tabIndex) {
      _recomputeVideos();
    }
  }

  Future<void> _recomputeVideos({
    bool reordered = false,
    String? currentId,
  }) async {
    final request = ++_request;
    final active = widget.activeTabListenable;
    if (active != null && active.value != widget.tabIndex) {
      _dirty = true;
      return;
    }
    _dirty = false;
    final index = VideoIndex(widget.allVideos);
    final raw = widget.isHistory
        ? (_watchOrder ?? widget.playback!.recent)
              .map((id) => index[id])
              .whereType<AssetEntity>()
              .toList()
        : index
              .inCatalogOrder(
                widget.isLikedAlbum
                    ? widget.likesStore.likedIds
                    : widget.collectionsStore.videoIdsFor(widget.title),
              )
              .toList();
    raw.removeWhere((a) => !_mode.accepts(a));
    final List<AssetEntity> sorted;
    if (_sortOrder == VideoSortOrder.history) {
      sorted = raw;
    } else if (_sortOrder == VideoSortOrder.random) {
      sorted = reordered
          ? freshShuffle(raw, _sortedVideos, currentId: currentId)
          : keepShuffle(_sortedVideos, raw);
    } else {
      sorted = await widget.sortVideos(raw, _sortOrder);
    }
    if (!mounted || request != _request) return;
    setState(() => _sortedVideos = sorted);
    // Keep watch order stable while swiping through history.
    if (_feedVideos.value.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && request == _request && _feedVideos.value.isNotEmpty) {
          _feedVideos.value = sorted;
        }
      });
    }
  }

  Future<void> _selectOrder(VideoSortOrder order, [String? currentId]) async {
    _userSorted = true;
    setState(() => _sortOrder = order);
    await _recomputeVideos(reordered: true, currentId: currentId);
    if (mounted && _grid.hasClients) {
      _grid.jumpTo(0);
    }
    if (!widget.isHistory && mounted) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sortKey, _sortOrder.storageValue);
    }
  }

  Future<void> _openSortSheet() async {
    final selected = await showSortOrderSheet(
      context,
      _sortOrder,
      includeHistory: widget.isHistory,
    );
    if (mounted && selected != null) {
      await _selectOrder(selected);
    }
  }

  Future<void> _openVideoAt(int index) async {
    // Playback moves a clip to the front of history. Keep the viewer's
    // original order available until the user returns to the grid.
    if (widget.isHistory) _watchOrder = widget.playback!.recent.toList();
    _feedVideos.value = _sortedVideos;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder<List<AssetEntity>>(
          valueListenable: _feedVideos,
          builder: (routeContext, routeVideos, _) {
            Widget buildFeed(bool isActive) {
              return VideoFeedPage(
                photos: widget.photos,
                mode: _mode,
                playback: widget.playback,
                videos: routeVideos,
                likesStore: widget.likesStore,
                collectionsStore: widget.collectionsStore,
                initialIndex: index,
                isActive: isActive,
                showBackButton: true,
                sortOrder: _sortOrder,
                includeHistory: widget.isHistory,
                onSelectSortOrder: _selectOrder,
                onOverlaysVisibilityChanged: widget.onOverlaysVisibilityChanged,
                onShareVideo: widget.onShareVideo,
                onRenameVideo: widget.onRenameVideo,
                onDeleteVideo: widget.onDeleteVideo == null
                    ? null
                    : (deletedAsset) async {
                        final ok = await widget.onDeleteVideo!(deletedAsset);
                        if (ok && routeContext.mounted) {
                          _feedVideos.value = _feedVideos.value
                              .where((v) => v.mediaKey != deletedAsset.mediaKey)
                              .toList(growable: false);
                          if (_feedVideos.value.isEmpty) {
                            Navigator.of(routeContext).pop();
                          }
                        }
                        return ok;
                      },
              );
            }

            final listenable = widget.activeTabListenable;
            return Scaffold(
              backgroundColor: Colors.black,
              body: listenable == null
                  ? buildFeed(true)
                  : ValueListenableBuilder<int>(
                      valueListenable: listenable,
                      builder: (_, activeTab, _) =>
                          buildFeed(activeTab == widget.tabIndex),
                    ),
            );
          },
        ),
      ),
    );
    if (!mounted) return;
    _feedVideos.value = const [];
    if (widget.isHistory) {
      _watchOrder = null;
      _recomputeVideos();
    }
    widget.onOverlaysVisibilityChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: selecting
          ? PreferredSize(
              preferredSize: const Size.fromHeight(96),
              child: SafeArea(
                bottom: false,
                child: selectionBar(
                  _sortedVideos,
                  widget.collectionsStore,
                  widget.batch,
                  onRename: widget.onRenameVideo,
                  liked: widget.isLikedAlbum,
                  onRemove: widget.isHistory
                      ? null
                      : widget.isLikedAlbum
                      ? widget.likesStore.removeMany
                      : (ids) => widget.collectionsStore.removeFromCollection(
                          widget.title,
                          ids,
                        ),
                ),
              ),
            )
          : AppBar(
              bottom: _mixed
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(48),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: MediaControls(
                            mode: _mode,
                            select: _chooseMode,
                          ),
                        ),
                      ),
                    )
                  : null,
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(
                widget.kind == AlbumKind.collection &&
                        CollectionsStore.reserved(widget.title)
                    ? '${widget.title} (collection)'
                    : widget.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              actions: [
                FilterButton(onPressed: _openSortSheet),
                if (widget.isHistory)
                  IconButton(
                    tooltip: 'Clear history',
                    icon: const Icon(Icons.delete_sweep_outlined),
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Clear watch history?'),
                          content: const Text(
                            'This clears saved playback positions. Your videos stay on the device.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Clear'),
                            ),
                          ],
                        ),
                      );
                      if (confirm == true && mounted) {
                        await widget.playback!.clearHistory();
                      }
                    },
                  ),
              ],
            ),
      body: _sortedVideos.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.isHistory
                          ? Icons.history
                          : widget.isLikedAlbum
                          ? Icons.favorite_border
                          : Icons.bookmark_border_rounded,
                      size: 48,
                      color: Colors.white30,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.isHistory
                          ? 'No watch history yet'
                          : widget.isLikedAlbum
                          ? 'No liked ${_mode.noun}s yet'
                          : 'No ${_mode.noun}s in "${widget.title}" yet',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.isHistory
                          ? 'Videos you play will appear here.'
                          : widget.isLikedAlbum
                          ? 'Tap the heart or double-tap any item in the feed to save it here.'
                          : 'Tap Save on any item in the feed to add it to this collection.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : GridView.builder(
              controller: _grid,
              padding: const EdgeInsets.all(2),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
                childAspectRatio: 9 / 14,
              ),
              itemCount: _sortedVideos.length,
              itemBuilder: (context, index) {
                final asset = _sortedVideos[index];
                return VideoGridTile(
                  asset: asset,
                  isLiked: widget.likesStore.isLiked(asset.mediaKey),
                  selected: selected(asset.mediaKey),
                  onTap: selecting
                      ? () => toggleSelection(asset.mediaKey)
                      : () => _openVideoAt(index),
                  onLongPress: () => startSelection(asset.mediaKey),
                );
              },
            ),
    );
  }
}
