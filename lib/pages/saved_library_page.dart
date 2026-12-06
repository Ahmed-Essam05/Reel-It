import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/sort_store.dart';
import 'album_videos_page.dart';

/// Saved tab displaying the default "Liked" album plus user-created
/// collections/albums.
class SavedLibraryPage extends StatelessWidget {
  const SavedLibraryPage({
    super.key,
    required this.allVideos,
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
          'Remove the "$collectionName" collection? Your videos on the phone will not be deleted.',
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
    required bool isLikedAlbum,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumVideosPage(
          title: title,
          isLikedAlbum: isLikedAlbum,
          allVideos: allVideos,
          likesStore: likesStore,
          collectionsStore: collectionsStore,
          sortVideos: sortVideos,
          activeTabListenable: activeTabListenable,
          tabIndex: tabIndex,
          onOverlaysVisibilityChanged: onOverlaysVisibilityChanged,
          onShareVideo: onShareVideo,
          onRenameVideo: onRenameVideo,
          onDeleteVideo: onDeleteVideo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([likesStore, collectionsStore]),
      builder: (context, _) {
        final likedVideos = allVideos
            .where((video) => likesStore.isLiked(video.id))
            .toList(growable: false);
        final collectionNames = collectionsStore.collectionNames;
        final videoById = <String, AssetEntity>{
          for (final video in allVideos) video.id: video,
        };

        return SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      const Text(
                        'Saved',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${collectionNames.length} ${collectionNames.length == 1 ? 'collection' : 'collections'}',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 13,
                        ),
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
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      if (index == 0) {
                        return _AlbumCard(
                          title: 'Liked',
                          videoCount: likedVideos.length,
                          coverAsset: likedVideos.isNotEmpty
                              ? likedVideos.first
                              : null,
                          fallbackIcon: Icons.favorite_rounded,
                          fallbackColor: const Color(0xFFFF2C55),
                          onTap: () => _openAlbum(
                            context,
                            title: 'Liked',
                            isLikedAlbum: true,
                          ),
                        );
                      }

                      final name = collectionNames[index - 1];
                      final ids = collectionsStore.videoIdsFor(name);
                      final matchingVideos = ids
                          .map((id) => videoById[id])
                          .whereType<AssetEntity>()
                          .toList(growable: false);

                      return _AlbumCard(
                        title: name,
                        videoCount: matchingVideos.length,
                        coverAsset: matchingVideos.isNotEmpty
                            ? matchingVideos.first
                            : null,
                        fallbackIcon: Icons.bookmark_rounded,
                        fallbackColor: const Color(0xFFFFC107),
                        onTap: () => _openAlbum(
                          context,
                          title: name,
                          isLikedAlbum: false,
                        ),
                        onLongPress: () =>
                            _confirmDeleteCollection(context, name),
                      );
                    },
                    childCount: 1 + collectionNames.length,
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

class _AlbumCard extends StatefulWidget {
  const _AlbumCard({
    required this.title,
    required this.videoCount,
    required this.coverAsset,
    required this.fallbackIcon,
    required this.fallbackColor,
    required this.onTap,
    this.onLongPress,
  });

  final String title;
  final int videoCount;
  final AssetEntity? coverAsset;
  final IconData fallbackIcon;
  final Color fallbackColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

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
    if (oldWidget.coverAsset?.id != widget.coverAsset?.id) {
      _loadThumb();
    }
  }

  void _loadThumb() {
    _thumbFuture = widget.coverAsset?.thumbnailDataWithSize(
      const ThumbnailSize.square(400),
    );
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
              child: _thumbFuture == null
                  ? Center(
                      child: Icon(
                        widget.fallbackIcon,
                        size: 42,
                        color: widget.fallbackColor.withValues(alpha: 0.85),
                      ),
                    )
                  : FutureBuilder<Uint8List?>(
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
                    '${widget.videoCount} ${widget.videoCount == 1 ? 'video' : 'videos'}',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                    ),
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
