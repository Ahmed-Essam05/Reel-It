import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists user-created video collections/albums offline using [SharedPreferences].
/// The built-in "Liked" album is managed separately by [LikesStore].
class CollectionsStore extends ChangeNotifier {
  static const String _storageKey = 'saved_video_collections';

  final Map<String, List<String>> _collections = <String, List<String>>{};
  SharedPreferences? _prefs;

  List<String> get collectionNames =>
      List<String>.unmodifiable(_collections.keys);

  List<String> videoIdsFor(String collectionName) {
    final ids = _collections[collectionName];
    if (ids == null) return const <String>[];
    return List<String>.unmodifiable(ids);
  }

  bool isVideoInCollection(String collectionName, String videoId) {
    return _collections[collectionName]?.contains(videoId) ?? false;
  }

  bool isSavedInAnyCollection(String videoId) {
    for (final ids in _collections.values) {
      if (ids.contains(videoId)) return true;
    }
    return false;
  }

  /// Returns `true` if [name] is valid (non-empty and not reserved "Liked").
  static bool isValidCollectionName(String name) {
    final trimmed = name.trim();
    return trimmed.isNotEmpty && trimmed.toLowerCase() != 'liked';
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_storageKey);
    _collections.clear();

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            if (!isValidCollectionName(entry.key)) continue;
            final list = entry.value;
            if (list is List) {
              _collections[entry.key.trim()] = list
                  .whereType<String>()
                  .toList();
            }
          }
        }
      } catch (_) {
        // Ignore corrupted preference payload and start clean.
      }
    }
    notifyListeners();
  }

  /// Creates a collection named [name] if valid and not already present.
  /// Returns the normalized collection name, or `null` if invalid.
  Future<String?> createCollection(String name) async {
    final trimmed = name.trim();
    if (!isValidCollectionName(trimmed)) return null;

    final existingKey = _findKeyCaseInsensitive(trimmed);
    if (existingKey != null) return existingKey;

    _collections[trimmed] = <String>[];
    notifyListeners();
    await _persist();
    return trimmed;
  }

  Future<void> addVideoToCollection(
    String collectionName,
    String videoId,
  ) async {
    final key = _findKeyCaseInsensitive(collectionName) ?? collectionName.trim();
    if (!isValidCollectionName(key)) return;

    final list = _collections.putIfAbsent(key, () => <String>[]);
    if (!list.contains(videoId)) {
      list.add(videoId);
      notifyListeners();
      await _persist();
    }
  }

  Future<void> removeVideoFromCollection(
    String collectionName,
    String videoId,
  ) async {
    final list = _collections[collectionName];
    if (list == null) return;
    if (list.remove(videoId)) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> toggleVideoInCollection(
    String collectionName,
    String videoId,
  ) async {
    if (isVideoInCollection(collectionName, videoId)) {
      await removeVideoFromCollection(collectionName, videoId);
    } else {
      await addVideoToCollection(collectionName, videoId);
    }
  }

  Future<void> deleteCollection(String collectionName) async {
    if (_collections.remove(collectionName) != null) {
      notifyListeners();
      await _persist();
    }
  }

  Future<void> removeVideoEverywhere(String videoId) async {
    var changed = false;
    for (final list in _collections.values) {
      if (list.remove(videoId)) {
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      await _persist();
    }
  }

  String? _findKeyCaseInsensitive(String name) {
    final lower = name.toLowerCase();
    for (final key in _collections.keys) {
      if (key.toLowerCase() == lower) return key;
    }
    return null;
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_storageKey, jsonEncode(_collections));
  }
}
