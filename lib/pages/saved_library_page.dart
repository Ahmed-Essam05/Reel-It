import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/media.dart';
import '../services/playback_store.dart';
import '../services/sort_store.dart';
import '../services/thumbnail_cache.dart';
import '../services/video_index.dart';
import '../widgets/video_selection.dart';
import 'album_videos_page.dart';

/// Saved tab displaying the default "Liked" album plus user-created
/// collections/albums.
class SavedLibraryPage extends StatelessWidget {
  const SavedLibraryPage({
    super.key,
    this.onHistory,
    this.playback,
    this.photos,
    this.batch,
    required this.allVideos,
    this.catalog,
    required this.likesStore,
    required this.collectionsStore,
    required this.sortVideos,
    this.activeTabListenable,
    this.tabIndex = 2,
    this.onOverlaysVisibilityChanged,
    this.onShareVideo,
    this.onRenameVideo,
    this.onDeleteVideo,
  });

  final List<AssetEntity> allVideos;
  final ValueListenable<List<AssetEntity>>? catalog;
  final PlaybackStore? playback;
  final PhotoSettings? photos;
  final BatchActions? batch;
  final LikesStore likesStore;
  final CollectionsStore collectionsStore;
  final Future<List<AssetEntity>> Function(
    List<AssetEntity> videos,
    VideoSortOrder order,
  )
  sortVideos;
  final ValueListenable<int>? activeTabListenable;
  final int tabIndex;
  final ValueChanged<bool>? onOverlaysVisibilityChanged;
  final Future<bool> Function(AssetEntity asset)? onShareVideo;
  final Future<bool> Function(AssetEntity asset, String newName)? onRenameVideo;
  final Future<bool> Function(AssetEntity asset)? onDeleteVideo;

  final VoidCallback? onHistory;
  Future<void> _collectionMenu(BuildContext context, String name) async {
    final pinned = collectionsStore.isPinned(name);
    final remove = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
              title: Text(pinned ? 'Unpin collection' : 'Pin collection'),
              onTap: () => Navigator.pop(context, false),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete collection'),
              textColor: Theme.of(context).colorScheme.error,
              onTap: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || remove == null) return;
    if (remove) {
      await _confirmDeleteCollection(context, name);
    } else {
      await collectionsStore.togglePin(name);
    }
  }

  Future<void> _confirmDeleteCollection(
    BuildContext context,
    String collectionName,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.grey.shade900,
        title: const Text(
          'Delete Collection?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Remove the "$collectionName" collection? Your files on the phone will not be deleted.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFF2C55),
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await collectionsStore.deleteCollection(collectionName);
    }
  }

  void _openAlbum(
    BuildContext context, {
    required String title,
    required AlbumKind kind,
  }) {
    AlbumVideosPage album(List<AssetEntity> videos) => AlbumVideosPage(
      title: title,
      playback: playback,
      batch: batch,
      kind: kind,
      photos: photos,
      allVideos: videos,
      likesStore: likesStore,
      collectionsStore: collectionsStore,
      sortVideos: sortVideos,
      activeTabListenable: activeTabListenable,
      tabIndex: tabIndex,
      onOverlaysVisibilityChanged: onOverlaysVisibilityChanged,
      onShareVideo: onShareVideo,
      onRenameVideo: onRenameVideo,
      onDeleteVideo: onDeleteVideo,
    );
    final source = catalog;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => source == null
            ? album(allVideos)
            : ValueListenableBuilder<List<AssetEntity>>(
                valueListenable: source,
                builder: (_, videos, _) => album(videos),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = activeTabListenable;
    if (active == null) return _buildLibrary();
    return ValueListenableBuilder<int>(
      valueListenable: active,
      builder: (_, tab, _) =>
          tab == tabIndex ? _buildLibrary() : const SizedBox.shrink(),
    );
  }

  Widget _buildLibrary() {
    return ListenableBuilder(
      listenable: Listenable.merge([likesStore, collectionsStore]),
      builder: (context, _) {
        final videoById = VideoIndex(allVideos);
        final enabled = photos?.enabled == true;
        final builtIns = enabled ? 2 : 1;
        final ids = likesStore.likedIds;
        final liked = videoById.likedSummary(ids.where((id) => !photoKey(id)));
        final likedPhotos = videoById.likedSummary(ids.where(photoKey));
        final collectionNames = collectionsStore.collectionNames;

        return SafeArea(
          child: CustomScrollView(
            key: const PageStorageKey('saved-library'),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Saved',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (onHistory != null)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          onPressed: onHistory,
                          icon: const Icon(Icons.history),
                          label: const Text('Watch history'),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.all(12),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.85,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (index < builtIns) {
                      final photo = index == 1;
                      final summary = photo ? likedPhotos : liked;
                      final title = photo ? 'Liked Photos' : 'Liked Videos';
                      final kind = photo
                          ? AlbumKind.likedPhotos
                          : AlbumKind.likedVideos;
                      return _AlbumCard(
                        key: ValueKey(kind),
                        title: title,
                        mode: photo ? MediaMode.photos : MediaMode.videos,
                        videoCount: summary.count,
                        coverAsset: summary.cover,
                        fallbackIcon: Icons.favorite_rounded,
                        fallbackColor: const Color(0xFFFF2C55),
                        onTap: () =>
                            _openAlbum(context, title: title, kind: kind),
                      );
                    }
                    final name = collectionNames[index - builtIns];
                    final ids = collectionsStore.videoIdsFor(name);
                    final matchingVideos = ids
                        .map((id) => videoById[id])
                        .whereType<AssetEntity>()
                        .toList(growable: false);

                    return _AlbumCard(
                      key: ValueKey(name),
                      mode: enabled ? MediaMode.all : MediaMode.videos,
                      title: CollectionsStore.reserved(name)
                          ? '$name (collection)'
                          : name,
                      pinned: collectionsStore.isPinned(name),
                      videoCount: matchingVideos.length,
                      coverAsset: matchingVideos.isNotEmpty
                          ? matchingVideos.first
                          : null,
                      fallbackIcon: Icons.bookmark_rounded,
                      fallbackColor: const Color(0xFFFFC107),
                      onTap: () => _openAlbum(
                        context,
                        title: name,
                        kind: AlbumKind.collection,
                      ),
                      onLongPress: () => _collectionMenu(context, name),
                    );
                  }, childCount: builtIns + collectionNames.length),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AlbumCard extends StatefulWidget {
  const _AlbumCard({
    super.key,
    required this.title,
    required this.videoCount,
    required this.mode,
    required this.coverAsset,
    required this.fallbackIcon,
    required this.fallbackColor,
    required this.onTap,
    this.onLongPress,
    this.pinned = false,
  });

  final String title;
  final int videoCount;
  final MediaMode mode;
  final AssetEntity? coverAsset;
  final IconData fallbackIcon;
  final Color fallbackColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool pinned;

  @override
  State<_AlbumCard> createState() => _AlbumCardState();
}

class _AlbumCardState extends State<_AlbumCard> {
  Future<Uint8List?>? _thumbFuture;

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  @override
  void didUpdateWidget(covariant _AlbumCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverAsset?.mediaKey != widget.coverAsset?.mediaKey ||
        oldWidget.coverAsset?.modifiedDateSecond !=
            widget.coverAsset?.modifiedDateSecond) {
      _loadThumb();
    }
  }

  void _loadThumb() {
    final asset = widget.coverAsset;
    _thumbFuture = asset == null
        ? null
        : ThumbnailCache.shared.load(asset, 400);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade900,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white12),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _thumbFuture == null
                      ? Center(
                          child: Icon(
                            widget.fallbackIcon,
                            size: 42,
                            color: widget.fallbackColor.withValues(alpha: 0.85),
                          ),
                        )
                      : FutureBuilder<Uint8List?>(
                          key: ValueKey(widget.coverAsset?.mediaKey),
                          future: _thumbFuture,
                          builder: (context, snapshot) {
                            final bytes = snapshot.data;
                            if (bytes == null) {
                              return Center(
                                child: Icon(
                                  widget.fallbackIcon,
                                  size: 42,
                                  color: widget.fallbackColor.withValues(
                                    alpha: 0.85,
                                  ),
                                ),
                              );
                            }
                            return Image.memory(bytes, fit: BoxFit.cover);
                          },
                        ),
                  if (widget.pinned)
                    const Positioned(
                      top: 8,
                      right: 8,
                      child: CircleAvatar(
                        radius: 15,
                        backgroundColor: Colors.black54,
                        child: Icon(
                          Icons.push_pin,
                          size: 16,
                          color: Colors.white,
                          semanticLabel: 'Pinned',
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.mode.count(widget.videoCount),
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
