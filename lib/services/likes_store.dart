import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists liked local video IDs offline using [SharedPreferences].
class LikesStore extends ChangeNotifier {
  static const String _storageKey = 'liked_video_ids';

  final Set<String> _likedIds = <String>{};
  SharedPreferences? _prefs;

  Set<String> get likedIds => Set<String>.unmodifiable(_likedIds);

  int get count => _likedIds.length;

  bool isLiked(String videoId) => _likedIds.contains(videoId);

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final saved = _prefs!.getStringList(_storageKey) ?? const <String>[];
    _likedIds
      ..clear()
      ..addAll(saved);
    notifyListeners();
  }

  Future<void> toggleLike(String videoId) async {
    if (_likedIds.contains(videoId)) {
      _likedIds.remove(videoId);
    } else {
      _likedIds.add(videoId);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> like(String videoId) async {
    if (_likedIds.add(videoId)) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> remove(String videoId) async {
    if (_likedIds.remove(videoId)) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(_storageKey, _likedIds.toList(growable: false));
  }
}
