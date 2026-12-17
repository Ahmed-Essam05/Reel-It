import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Available sort orders for the video feed.
enum VideoSortOrder {
  history('history', 'Watch order', 'Most recently watched first'),
  date('date', 'Newest to oldest', ''),
  oldest('oldest', 'Oldest to newest', ''),
  name('name', 'Name', 'Alphabetical (A–Z)'),
  size('size', 'Size', 'Largest files first'),
  random('random', 'Random', 'Shuffle the current list');

  const VideoSortOrder(this.storageValue, this.label, this.description);

  final String storageValue;
  final String label;
  final String description;

  static VideoSortOrder fromStorageValue(String? value) {
    for (final order in VideoSortOrder.values) {
      if (order.storageValue == value) {
        return order;
      }
    }
    return VideoSortOrder.date;
  }
}

/// Persists the selected [VideoSortOrder] offline using [SharedPreferences].
class SortStore extends ChangeNotifier {
  SortStore({this.storageKey = 'video_sort_order'});
  final String storageKey;

  VideoSortOrder _sortOrder = VideoSortOrder.date;
  SharedPreferences? _prefs;

  VideoSortOrder get sortOrder => _sortOrder;

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final saved =
        _prefs!.getString(storageKey) ?? _prefs!.getString('video_sort_order');
    _sortOrder = VideoSortOrder.fromStorageValue(saved);
    if (storageKey != 'video_sort_order' && !_prefs!.containsKey(storageKey)) {
      await _persist();
    }
    notifyListeners();
  }

  Future<void> setSortOrder(VideoSortOrder order) async {
    if (_sortOrder == order) return;
    _sortOrder = order;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(storageKey, _sortOrder.storageValue);
  }
}
