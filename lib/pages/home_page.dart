import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../services/collections_store.dart';
import '../services/likes_store.dart';
import '../services/sort_store.dart';
import '../widgets/save_collection_sheet.dart';
import '../widgets/sort_order_sheet.dart';
import '../widgets/video_grid_tile.dart';
import '../widgets/video_info_sheet.dart';
import 'video_feed_page.dart';

enum _HomeVideoAction { info, share, save, like, delete }

enum _DatePreset { any, today, last7Days, last30Days, custom }

/// Home gallery page displaying all local videos in a 3-column grid with
/// name search and date filtering.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.videos,
    required this.likesStore,
    required this.sortOrder,
    required this.onSelectSortOrder,
    this.collectionsStore,
    this.activeTabListenable,
    this.tabIndex = 0,
    this.onOverlaysVisibilityChanged,
    this.onShareVideo,
    this.onRenameVideo,
    this.onDeleteVideo,
  });

  final List<AssetEntity> videos;
  final LikesStore likesStore;
  final CollectionsStore? collectionsStore;
  final VideoSortOrder sortOrder;
  final Future<void> Function(VideoSortOrder order) onSelectSortOrder;
  final ValueListenable<int>? activeTabListenable;
  final int tabIndex;
  final ValueChanged<bool>? onOverlaysVisibilityChanged;
  final Future<bool> Function(AssetEntity asset)? onShareVideo;
  final Future<bool> Function(AssetEntity asset, String newName)? onRenameVideo;
  final Future<bool> Function(AssetEntity asset)? onDeleteVideo;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  DateTimeRange? _dateRange;
  String? _dateLabel;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<AssetEntity> _filteredVideos() {
    final query = _searchQuery.trim().toLowerCase();
    final range = _dateRange;
    if (query.isEmpty && range == null) {
      return widget.videos;
    }

    final start = range == null
        ? null
        : DateTime(range.start.year, range.start.month, range.start.day);
    final end = range == null
        ? null
        : DateTime(
            range.end.year,
            range.end.month,
            range.end.day,
            23,
            59,
            59,
            999,
          );

    return widget.videos
        .where((video) {
          if (query.isNotEmpty) {
            final title = (video.title ?? '').toLowerCase();
            if (!title.contains(query)) return false;
          }
          if (start != null && end != null) {
            final created = video.createDateTime;
            if (created.isBefore(start) || created.isAfter(end)) {
              return false;
            }
          }
          return true;
        })
        .toList(growable: false);
  }

  Future<void> _openSortSheet() async {
    final selected = await showSortOrderSheet(context, widget.sortOrder);
    if (selected != null && selected != widget.sortOrder) {
      await widget.onSelectSortOrder(selected);
    }
  }

  Future<void> _openDateFilterSheet() async {
    final preset = await showModalBottomSheet<_DatePreset>(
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
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(
                    'Filter by Date',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(
                    Icons.all_inclusive_rounded,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Any Date',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () => Navigator.of(sheetContext).pop(_DatePreset.any),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.today_rounded,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Today',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_DatePreset.today),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.date_range_rounded,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Last 7 Days',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_DatePreset.last7Days),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.calendar_month_rounded,
                    color: Colors.white70,
                  ),
                  title: const Text(
                    'Last 30 Days',
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_DatePreset.last30Days),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.edit_calendar_rounded,
                    color: Color(0xFFFF2C55),
                  ),
                  title: const Text(
                    'Custom Date Range...',
                    style: TextStyle(
                      color: Color(0xFFFF2C55),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_DatePreset.custom),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || preset == null) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    switch (preset) {
      case _DatePreset.any:
        setState(() {
          _dateRange = null;
          _dateLabel = null;
        });
      case _DatePreset.today:
        setState(() {
          _dateRange = DateTimeRange(start: today, end: today);
          _dateLabel = 'Today';
        });
      case _DatePreset.last7Days:
        setState(() {
          _dateRange = DateTimeRange(
            start: today.subtract(const Duration(days: 6)),
            end: today,
          );
          _dateLabel = 'Last 7 Days';
        });
      case _DatePreset.last30Days:
        setState(() {
          _dateRange = DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          );
          _dateLabel = 'Last 30 Days';
        });
      case _DatePreset.custom:
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2000),
          lastDate: today,
          initialDateRange: _dateRange,
          builder: (context, child) {
            return Theme(
              data: ThemeData.dark().copyWith(
                colorScheme: const ColorScheme.dark(
                  primary: Color(0xFFFF2C55),
                  onPrimary: Colors.white,
                  surface: Color(0xFF1A1A1A),
                  onSurface: Colors.white,
                ),
              ),
              child: child!,
            );
          },
        );
        if (picked != null && mounted) {
          setState(() {
            _dateRange = picked;
            _dateLabel =
                '${_shortDate(picked.start)} – ${_shortDate(picked.end)}';
          });
        }
    }
  }

  String _shortDate(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _dateRange = null;
      _dateLabel = null;
    });
  }

  Future<void> _openVideoFromIndex(
    List<AssetEntity> list,
    int index,
  ) async {
    var routeVideos = List<AssetEntity>.of(list);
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

    final action = await showModalBottomSheet<_HomeVideoAction>(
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
                      Navigator.of(sheetContext).pop(_HomeVideoAction.info),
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
                    ).pop(_HomeVideoAction.share),
                  ),
                if (widget.collectionsStore != null)
                  ListTile(
                    leading: const Icon(
                      Icons.bookmark_border_rounded,
                      color: Colors.white,
                    ),
                    title: const Text(
                      'Save to Collection',
                      style: TextStyle(color: Colors.white),
                    ),
                    onTap: () => Navigator.of(
                      sheetContext,
                    ).pop(_HomeVideoAction.save),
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
                      Navigator.of(sheetContext).pop(_HomeVideoAction.like),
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
                    ).pop(_HomeVideoAction.delete),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return;

    switch (action) {
      case _HomeVideoAction.info:
        await showVideoInfoSheet(
          context,
          asset,
          onRenameVideo: widget.onRenameVideo,
        );
      case _HomeVideoAction.share:
        final ok = await widget.onShareVideo!(asset);
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not share video.')),
          );
        }
      case _HomeVideoAction.save:
        if (widget.collectionsStore != null) {
          await showSaveToCollectionSheet(
            context,
            widget.collectionsStore!,
            asset,
          );
        }
      case _HomeVideoAction.like:
        await widget.likesStore.toggleLike(asset.id);
      case _HomeVideoAction.delete:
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
    final filtered = _filteredVideos();
    final hasActiveFilter = _searchQuery.trim().isNotEmpty || _dateRange != null;

    return ListenableBuilder(
      listenable: widget.likesStore,
      builder: (context, _) {
        return SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'All Videos',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  hasActiveFilter
                                      ? '${filtered.length} of ${widget.videos.length} videos'
                                      : '${widget.videos.length} ${widget.videos.length == 1 ? 'video' : 'videos'} on device',
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ActionChip(
                            avatar: Icon(
                              widget.sortOrder == VideoSortOrder.random
                                  ? Icons.shuffle_rounded
                                  : Icons.sort_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                            label: Text(
                              widget.sortOrder.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            backgroundColor: Colors.grey.shade900,
                            side: const BorderSide(color: Colors.white24),
                            onPressed: _openSortSheet,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              onChanged: (value) =>
                                  setState(() => _searchQuery = value),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Search videos by name...',
                                hintStyle: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 14,
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  color: Colors.white54,
                                  size: 20,
                                ),
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.clear_rounded,
                                          color: Colors.white54,
                                          size: 18,
                                        ),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() => _searchQuery = '');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: Colors.grey.shade900,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Colors.white12,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Colors.white12,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: Color(0xFFFF2C55),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Filter by date',
                            onPressed: _openDateFilterSheet,
                            style: IconButton.styleFrom(
                              backgroundColor: _dateRange != null
                                  ? const Color(0xFFFF2C55)
                                  : Colors.grey.shade900,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: _dateRange != null
                                      ? const Color(0xFFFF2C55)
                                      : Colors.white12,
                                ),
                              ),
                            ),
                            icon: const Icon(
                              Icons.date_range_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                      if (_dateLabel != null) ...[
                        const SizedBox(height: 8),
                        InputChip(
                          avatar: const Icon(
                            Icons.calendar_today_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          label: Text(
                            _dateLabel!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          deleteIcon: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: Colors.white70,
                          ),
                          onDeleted: () => setState(() {
                            _dateRange = null;
                            _dateLabel = null;
                          }),
                          backgroundColor: const Color(
                            0xFFFF2C55,
                          ).withValues(alpha: 0.25),
                          side: const BorderSide(color: Color(0xFFFF2C55)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (filtered.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            hasActiveFilter
                                ? Icons.search_off_rounded
                                : Icons.videocam_off_outlined,
                            size: 44,
                            color: Colors.white30,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            hasActiveFilter
                                ? 'No matching videos'
                                : 'No videos found on this phone yet.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                            ),
                          ),
                          if (hasActiveFilter) ...[
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: _clearFilters,
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFFF2C55),
                              ),
                              child: const Text('Clear Filters'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.all(2),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 2,
                          crossAxisSpacing: 2,
                          childAspectRatio: 9 / 14,
                        ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final asset = filtered[index];
                        return VideoGridTile(
                          asset: asset,
                          isLiked: widget.likesStore.isLiked(asset.id),
                          onTap: () => _openVideoFromIndex(filtered, index),
                          onLongPress: () => _showVideoOptions(asset),
                        );
                      },
                      childCount: filtered.length,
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
