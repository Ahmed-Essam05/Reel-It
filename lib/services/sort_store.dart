import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Available sort orders for the video feed.
enum VideoSortOrder {
  date('date', 'Date', 'Newest videos first'),
  name('name', 'Name', 'Alphabetical (A–Z)'),
  size('size', 'Size', 'Largest files first'),
  random('random', 'Random', 'New random order every app restart');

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
  static const String _storageKey = 'video_sort_order';

  VideoSortOrder _sortOrder = VideoSortOrder.date;
  SharedPreferences? _prefs;

  VideoSortOrder get sortOrder => _sortOrder;

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final saved = _prefs!.getString(_storageKey);
    _sortOrder = VideoSortOrder.fromStorageValue(saved);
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
    await _prefs!.setString(_storageKey, _sortOrder.storageValue);
  }
}
