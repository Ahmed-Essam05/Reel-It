import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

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
import 'video_feed_page.dart';

enum _DatePreset { any, today, last7Days, last30Days, custom }

/// Home gallery page displaying all local videos in a 3-column grid with
/// name search and date filtering.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.photos,
    this.mode = MediaMode.videos,
    this.retryPhotos,
    this.playback,
    this.sortVideos,
    this.batch,
    required this.videos,
    this.loadingMore = false,
    this.onSettings,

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

  final PhotoSettings? photos;
  final MediaMode mode;
  final VoidCallback? retryPhotos;
  final List<AssetEntity> videos;
  final bool loadingMore;
  final VoidCallback? onSettings;

  final PlaybackStore? playback;
  final Future<List<AssetEntity>> Function(List<AssetEntity>, VideoSortOrder)?
  sortVideos;
  final BatchActions? batch;
  final LikesStore likesStore;
  final CollectionsStore? collectionsStore;
  final VideoSortOrder sortOrder;
  final Future<void> Function(
    VideoSortOrder order,
    List<AssetEntity> visible,
    String? currentId,
  )
  onSelectSortOrder;
  final ValueListenable<int>? activeTabListenable;
  final int tabIndex;
  final ValueChanged<bool>? onOverlaysVisibilityChanged;
  final Future<bool> Function(AssetEntity asset)? onShareVideo;
  final Future<bool> Function(AssetEntity asset, String newName)? onRenameVideo;
  final Future<bool> Function(AssetEntity asset)? onDeleteVideo;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with VideoSelection {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _header = GlobalKey();
  final _anchors = <MediaMode, ({String? key, int index, double offset})>{};
  double get _stride => (MediaQuery.sizeOf(context).width - 8) / 3 * 14 / 9 + 2;
  double get _top =>
      (_header.currentContext?.findRenderObject() as RenderBox?)?.size.height ??
      0;
  void _remember(MediaMode mode, List<AssetEntity> items) {
    if (!_scroll.hasClients) return;
    final y = _scroll.offset;
    final row = ((y - _top) / _stride).floor();
    final index = row * 3;
    final valid = index >= 0 && index < items.length;
    _anchors[mode] = (
      key: valid ? items[index].mediaKey : null,
      index: index,
      offset: valid ? y - _top - row * _stride : y,
    );
  }

  void _restore(MediaMode mode) {
    final anchor = _anchors[mode];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.mode != mode || !_scroll.hasClients) return;
      var y = anchor?.offset ?? 0;
      if (anchor != null && anchor.key != null) {
        final items = _filteredVideos();
        var i = items.indexWhere((a) => a.mediaKey == anchor.key);
        if (i < 0) i = anchor.index;
        y += _top + (i ~/ 3) * _stride;
      }
      _scroll.jumpTo(y.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    if (value.isEmpty) {
      setState(() => _searchQuery = '');
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 200), () {
      setState(() => _searchQuery = value);
    });
  }

  String _searchQuery = '';
  DateTimeRange? _dateRange;
  String? _dateLabel;
  bool _searching = false;
  String? _dismissed;
  bool _feedOpen = false;
  MediaMode _openedMode = MediaMode.videos;
  VideoSortOrder? _filteredOrder;
  int _feedRevision = 0;

  Future<void> _refreshViewer({String? shuffleFrom}) async {
    final revision = ++_feedRevision;
    final items = _filteredVideos();
    final order = _filteredOrder;
    final sorted = order == VideoSortOrder.random
        ? shuffleFrom != null
              ? freshShuffle(items, _feedVideos.value, currentId: shuffleFrom)
              : keepShuffle(_feedVideos.value, items)
        : order == null
        ? items
        : await widget.sortVideos!(items, order);
    if (mounted && _feedOpen && revision == _feedRevision) {
      _feedVideos.value = sorted;
    }
  }

  Future<void> _sortViewer(VideoSortOrder order, String? currentId) async {
    if ((_searchQuery.trim().isNotEmpty || _dateRange != null) &&
        widget.sortVideos != null) {
      _filteredOrder = order;
      await _refreshViewer(shuffleFrom: currentId);
    } else {
      await widget.onSelectSortOrder(order, widget.videos, currentId);
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  final ValueNotifier<List<AssetEntity>> _feedVideos = ValueNotifier([]);

  @override
  void didUpdateWidget(HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _remember(oldWidget.mode, _filteredVideos(oldWidget.videos));
      _restore(widget.mode);
    }
    if (oldWidget.videos != widget.videos && _feedOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _feedOpen) _refreshViewer();
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _feedVideos.dispose();
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<AssetEntity> _filteredVideos([List<AssetEntity>? source]) {
    final items = source ?? widget.videos;
    final query = _searchQuery.trim().toLowerCase();
    final range = _dateRange;
    if (query.isEmpty && range == null) {
      return items;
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

    return items
        .where((video) {
          if (query.isNotEmpty) {
            final title = normalizedTitle(video);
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
    final selected = await showSortOrderSheet(
      context,
      widget.sortOrder,
      date: _openDateFilterSheet,
      dateLabel: _dateLabel,
      sources: widget.photos?.enabled == true && widget.mode != MediaMode.videos
          ? () => showPhotoSources(context, widget.photos!.home)
          : null,
    );
    if (mounted && selected != null) {
      await widget.onSelectSortOrder(selected, _filteredVideos(), null);
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(0);
      }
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
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _dateRange = null;
      _dateLabel = null;
    });
  }

  Future<void> _openVideoFromIndex(List<AssetEntity> list, int index) async {
    _filteredOrder = null;
    _feedOpen = true;
    _openedMode = widget.mode;
    _feedVideos.value = list;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder<List<AssetEntity>>(
          valueListenable: _feedVideos,
          builder: (routeContext, routeVideos, _) {
            Widget buildFeed(bool isActive) {
              return VideoFeedPage(
                photos: widget.photos,
                mode: _openedMode,
                playback: widget.playback,
                videos: routeVideos,
                likesStore: widget.likesStore,
                collectionsStore: widget.collectionsStore,
                initialIndex: index,
                isActive: isActive,
                showBackButton: true,
                sortOrder: _filteredOrder ?? widget.sortOrder,
                onSelectSortOrder: _sortViewer,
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
    _feedOpen = false;
    widget.onOverlaysVisibilityChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredVideos();
    final mode = widget.mode;
    final noun = mode.noun;
    final photos = widget.photos;
    final showPhotos = photos != null && photos.enabled;
    final hasActiveFilter =
        _searchQuery.trim().isNotEmpty || _dateRange != null;

    return ListenableBuilder(
      listenable: widget.likesStore,
      builder: (context, _) {
        return SafeArea(
          child: Column(
            children: [
              if (selecting)
                selectionBar(
                  filtered,
                  widget.collectionsStore,
                  widget.batch,
                  onRename: widget.onRenameVideo,
                ),
              Expanded(
                child: CustomScrollView(
                  controller: _scroll,
                  slivers: [
                    if (!selecting)
                      SliverToBoxAdapter(
                        child: Padding(
                          key: _header,
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (showPhotos)
                                          MediaControls(
                                            mode: mode,
                                            select: photos.home.select,
                                          )
                                        else
                                          Text(
                                            'All Videos',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        const SizedBox(height: 2),
                                        Text(
                                          (widget.loadingMore ||
                                                  (mode != MediaMode.videos &&
                                                      photos?.loading == true))
                                              ? 'Loading library… ${mode.count(widget.videos.length)} loaded'
                                              : hasActiveFilter
                                              ? '${filtered.length} of ${widget.videos.length} ${noun}s'
                                              : '${mode.count(widget.videos.length)} on device',
                                          style: const TextStyle(
                                            color: Colors.white54,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: _searching
                                        ? 'Close search'
                                        : 'Search',
                                    icon: Icon(
                                      _searching ? Icons.close : Icons.search,
                                    ),
                                    onPressed: () {
                                      _searchDebounce?.cancel();
                                      setState(() {
                                        _searching = !_searching;
                                        _searchController.clear();
                                        _searchQuery = '';
                                      });
                                    },
                                  ),
                                  FilterButton(
                                    active:
                                        _dateRange != null ||
                                        (showPhotos &&
                                            mode != MediaMode.videos &&
                                            photos.home.sources.length !=
                                                PhotoSource.values.length),
                                    onPressed: _openSortSheet,
                                  ),
                                  if (widget.onSettings != null)
                                    IconButton(
                                      tooltip: 'Settings',
                                      onPressed: widget.onSettings,
                                      icon: const Icon(Icons.settings_outlined),
                                    ),
                                ],
                              ),
                              if (_searching)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: TextField(
                                    autofocus: true,
                                    controller: _searchController,
                                    onChanged: _onSearchChanged,
                                    decoration: InputDecoration(
                                      hintText: 'Search ${noun}s by name...',
                                      filled: true,
                                      fillColor: const Color(0xff1c1c20),
                                      border: OutlineInputBorder(
                                        borderSide: BorderSide.none,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      prefixIcon: const Icon(Icons.search),
                                      suffixIcon: IconButton(
                                        tooltip: 'Clear search',
                                        icon: const Icon(Icons.clear_rounded),
                                        onPressed: () {
                                          _searchController.clear();
                                          _onSearchChanged('');
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              if (showPhotos && photos.error != null)
                                ListTile(
                                  title: Text(photos.error!),
                                  trailing: TextButton(
                                    onPressed: widget.retryPhotos,
                                    child: const Text('Retry'),
                                  ),
                                ),

                              if (widget.playback != null && !hasActiveFilter)
                                ListenableBuilder(
                                  listenable: Listenable.merge([
                                    widget.playback,
                                    widget.playback!.history,
                                  ]),
                                  builder: (_, _) {
                                    final store = widget.playback!;
                                    final id = store.latest;
                                    if (!store.continueWatching ||
                                        id == null ||
                                        id == _dismissed) {
                                      return const SizedBox.shrink();
                                    }
                                    final video = VideoIndex(filtered)[id];
                                    if (video == null) {
                                      return const SizedBox.shrink();
                                    }
                                    final position = store.position(id);
                                    final time =
                                        '${position.inMinutes}:${(position.inSeconds % 60).toString().padLeft(2, "0")}';
                                    return Material(
                                      color: const Color(0xff1c1c20),
                                      borderRadius: BorderRadius.circular(14),
                                      child: ListTile(
                                        dense: true,
                                        contentPadding: const EdgeInsets.only(
                                          left: 12,
                                          right: 4,
                                        ),
                                        leading: const Icon(
                                          Icons.play_circle_outline,
                                        ),
                                        title: const Text('Continue watching'),
                                        subtitle: Text(
                                          '${video.title ?? "Local Video"} · $time',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        trailing: IconButton(
                                          tooltip: 'Dismiss',
                                          icon: const Icon(
                                            Icons.close,
                                            size: 20,
                                          ),
                                          onPressed: () =>
                                              setState(() => _dismissed = id),
                                        ),
                                        onTap: () => _openVideoFromIndex(
                                          filtered,
                                          filtered.indexOf(video),
                                        ),
                                      ),
                                    );
                                  },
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
                                  backgroundColor: const Color(0xFFFF2C55)
                                      .withValues(alpha: 0.25),
                                  side: const BorderSide(
                                    color: Color(0xFFFF2C55),
                                  ),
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
                                      ? 'No matching ${noun}s'
                                      : mode != MediaMode.videos &&
                                            photos?.loading == true
                                      ? 'Loading photos…'
                                      : mode != MediaMode.videos
                                      ? 'No ${noun}s to show. Check photo sources and folders.'
                                      : widget.playback?.hidden.isNotEmpty ==
                                            true
                                      ? 'No videos to show. Check hidden folders in Settings.'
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
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final asset = filtered[index];
                            return VideoGridTile(
                              asset: asset,
                              isLiked: widget.likesStore.isLiked(
                                asset.mediaKey,
                              ),
                              selected: selected(asset.mediaKey),
                              onTap: selecting
                                  ? () => toggleSelection(asset.mediaKey)
                                  : () => _openVideoFromIndex(filtered, index),
                              onLongPress: () {
                                _searchDebounce?.cancel();
                                startSelection(asset.mediaKey);
                              },
                            );
                          }, childCount: filtered.length),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
