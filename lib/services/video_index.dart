import 'package:photo_manager/photo_manager.dart';

import 'media.dart';

// Assets are replaced on rename. Weak keys let old metadata be collected.
final _names = Expando<String>();
String normalizedTitle(AssetEntity asset) =>
    _names[asset] ??= (asset.title ?? '').toLowerCase();

/// Shared by Saved and its albums for the lifetime of a catalog snapshot.
/// The shell publishes a new list whenever content or ordering changes.
class VideoIndex {
  static final _indexes = Expando<VideoIndex>();
  factory VideoIndex(List<AssetEntity> videos) =>
      _indexes[videos] ??= VideoIndex._(videos);

  VideoIndex._(this._videos);
  final List<AssetEntity> _videos;
  late final _positions = {
    for (var i = 0; i < _videos.length; i++) _videos[i].mediaKey: i,
  };

  AssetEntity? operator [](String id) {
    final position = _positions[id];
    return position == null ? null : _videos[position];
  }

  Iterable<AssetEntity> inCatalogOrder(Iterable<String> ids) {
    final positions = ids.map((id) => _positions[id]).whereType<int>().toList()
      ..sort();
    return positions.map((i) => _videos[i]);
  }

  ({int count, AssetEntity? cover}) likedSummary(Iterable<String> ids) {
    var first = _videos.length;
    var count = 0;
    for (final id in ids) {
      final position = _positions[id];
      if (position == null) continue;
      count++;
      if (position < first) first = position;
    }
    return (count: count, cover: count == 0 ? null : _videos[first]);
  }
}
