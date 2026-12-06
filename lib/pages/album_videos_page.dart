import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../pages/video_feed_page.dart';
import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/sort_store.dart';
import '../widgets/sort_order_sheet.dart';
import '../widgets/video_grid_tile.dart';
import '../widgets/video_info_sheet.dart';

enum _AlbumVideoAction { info, share, like, removeFromAlbum, delete }

/// Displays videos inside either the built-in "Liked" album or a custom
/// collection, with sorting support.
class AlbumVideosPage extends StatefulWidget {
  const AlbumVideosPage({
    super.key,
    required this.title,
    required this.isLikedAlbum,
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
  final bool isLikedAlbum;
  final List<AssetEntity> allVideos;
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

class _AlbumVideosPageState extends State<AlbumVideosPage> {
  late VideoSortOrder _sortOrder;
  List<AssetEntity> _sortedVideos = const <AssetEntity>[];

  @override
  void initState() {
    super.initState();
    _sortOrder = widget.initialSortOrder;
    widget.likesStore.addListener(_recomputeVideos);
    widget.collectionsStore.addListener(_recomputeVideos);
    _recomputeVideos();
  }

  @override
  void didUpdateWidget(covariant AlbumVideosPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.allVideos != widget.allVideos) {
      _recomputeVideos();
    }
  }

  @override
  void dispose() {
    widget.likesStore.removeListener(_recomputeVideos);
    widget.collectionsStore.removeListener(_recomputeVideos);
    super.dispose();
  }

  List<AssetEntity> _rawAlbumVideos() {
    if (widget.isLikedAlbum) {
      return widget.allVideos
          .where((v) => widget.likesStore.isLiked(v.id))
          .toList(growable: false);
    }
    final ids = widget.collectionsStore.videoIdsFor(widget.title).toSet();
    return widget.allVideos
        .where((v) => ids.contains(v.id))
        .toList(growable: false);
  }

  Future<void> _recomputeVideos() async {
    final raw = _rawAlbumVideos();
    final sorted = await widget.sortVideos(raw, _sortOrder);
    if (!mounted) return;
    setState(() => _sortedVideos = sorted);
  }

  Future<void> _openSortSheet() async {
    final selected = await showSortOrderSheet(context, _sortOrder);
    if (selected == null || selected == _sortOrder) return;
    setState(() => _sortOrder = selected);
    await _recomputeVideos();
  }

  Future<void> _openVideoAt(int index) async {
    var routeVideos = List<AssetEntity>.of(_sortedVideos);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StatefulBuilder(
          builder: (routeContext, setRouteState) {
            Widget buildFeed(bool isActive) {
              return VideoFeedPage(
                videos: routeVideos,
                likesStore: widget.likesStore,
                collectionsStore: widget.collectionsStore,
                initialIndex: index,
                isActive: isActive,
                showBackButton: true,
                onOverlaysVisibilityChanged: widget.onOverlaysVisibilityChanged,
                onShareVideo: widget.onShareVideo,
                onRenameVideo: widget.onRenameVideo,
                onDeleteVideo: widget.onDeleteVideo == null
                    ? null
                    : (deletedAsset) async {
                        final ok = await widget.onDeleteVideo!(deletedAsset);
                        if (ok && routeContext.mounted) {
                          setRouteState(() {
                            routeVideos = routeVideos
                                .where((v) => v.id != deletedAsset.id)
                                .toList(growable: false);
                          });
                          if (routeVideos.isEmpty) {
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
    widget.onOverlaysVisibilityChanged?.call(false);
  }

  Future<void> _showVideoOptions(AssetEntity asset) async {
    final isLiked = widget.likesStore.isLiked(asset.id);
    final title = asset.title?.isNotEmpty == true ? asset.title! : 'Local Video';

    final action = await showModalBottomSheet<_AlbumVideoAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.grey.shade900,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                ListTile(
                  leading: const Icon(
                    Icons.info_outline_rounded,
                    color: Colors.white,
                  ),
                  title: const Text(
                    'Info',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AlbumVideoAction.info),
                ),
                if (widget.onShareVideo != null)
                  ListTile(
                    leading: const Icon(
                      Icons.share_rounded,
                      color: Colors.white,
                    ),
                    title: const Text(
                      'Share',
                      style: TextStyle(color: Colors.white),
                    ),
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(_AlbumVideoAction.share),
                  ),
                ListTile(
                  leading: Icon(
                    isLiked ? Icons.favorite : Icons.favorite_border,
                    color: isLiked ? const Color(0xFFFF2C55) : Colors.white,
                  ),
                  title: Text(
                    isLiked ? 'Unlike' : 'Like',
                    style: const TextStyle(color: Colors.white),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_AlbumVideoAction.like),
                ),
                if (!widget.isLikedAlbum)
                  ListTile(
                    leading: const Icon(
                      Icons.bookmark_remove_outlined,
                      color: Colors.white,
                    ),
                    title: const Text(
                      'Remove from collection',
                      style: TextStyle(color: Colors.white),
                    ),
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(_AlbumVideoAction.removeFromAlbum),
                  ),
                if (widget.onDeleteVideo != null)
                  ListTile(
                    leading: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFFF2C55),
                    ),
                    title: const Text(
                      'Delete',
                      style: TextStyle(color: Color(0xFFFF2C55)),
                    ),
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(_AlbumVideoAction.delete),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return;

    switch (action) {
      case _AlbumVideoAction.info:
        await showVideoInfoSheet(
          context,
          asset,
          onRenameVideo: widget.onRenameVideo,
        );
      case _AlbumVideoAction.share:
        final ok = await widget.onShareVideo!(asset);
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not share video.')),
          );
        }
      case _AlbumVideoAction.like:
        await widget.likesStore.toggleLike(asset.id);
      case _AlbumVideoAction.removeFromAlbum:
        await widget.collectionsStore.removeVideoFromCollection(
          widget.title,
          asset.id,
        );
      case _AlbumVideoAction.delete:
        final confirmed = await confirmDeleteVideo(context, asset);
        if (!confirmed || !mounted) return;
        final deleted = await widget.onDeleteVideo!(asset);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              deleted ? 'Video deleted.' : 'Could not delete video.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              avatar: Icon(
                _sortOrder == VideoSortOrder.random
                    ? Icons.shuffle_rounded
                    : Icons.sort_rounded,
                size: 18,
                color: Colors.white,
              ),
              label: Text(
                _sortOrder.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: Colors.grey.shade900,
              side: const BorderSide(color: Colors.white24),
              onPressed: _openSortSheet,
            ),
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
                      widget.isLikedAlbum
                          ? Icons.favorite_border
                          : Icons.bookmark_border_rounded,
                      size: 48,
                      color: Colors.white30,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.isLikedAlbum
                          ? 'No liked videos yet'
                          : 'No videos in "${widget.title}" yet',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.isLikedAlbum
                          ? 'Tap the heart or double-tap any video in the feed to save it here.'
                          : 'Tap Save on any video in the feed to add it to this collection.',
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
                  isLiked: widget.likesStore.isLiked(asset.id),
                  onTap: () => _openVideoAt(index),
                  onLongPress: () => _showVideoOptions(asset),
                );
              },
            ),
    );
  }
}
