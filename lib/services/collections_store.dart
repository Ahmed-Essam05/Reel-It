import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Keeps ordered album membership in memory with incremental SQLite writes.
/// The built-in "Liked" album is managed separately by [LikesStore].
class CollectionsStore extends ChangeNotifier {
  static const String _storageKey = 'saved_video_collections';

  final Map<String, Set<String>> _collections = <String, Set<String>>{};
  SharedPreferences? _prefs;
  Database? _db;

  final _pinned = <String>{};
  bool isPinned(String name) => _pinned.contains(name);

  List<String> get collectionNames => List.unmodifiable([
    ..._collections.keys.where(isPinned),
    ..._collections.keys.where((name) => !isPinned(name)),
  ]);

  Future<void> togglePin(String name) async {
    if (!_collections.containsKey(name)) return;
    if (!_pinned.remove(name)) _pinned.add(name);
    notifyListeners();
    await _persist((batch) {
      batch.update(
        'albums',
        {'pinned': isPinned(name) ? 1 : 0},
        where: 'name = ?',
        whereArgs: [name],
      );
    });
  }

  bool Function(String id)? visibleInSaved;

  int visibleCount(String name) => (_collections[name] ?? const <String>{})
      .where(visibleInSaved ?? (_) => true)
      .length;

  List<String> videoIdsFor(String collectionName) {
    final ids = _collections[collectionName];
    if (ids == null) return const <String>[];
    return List<String>.unmodifiable(ids);
  }

  bool isVideoInCollection(String collectionName, String videoId) {
    return _collections[collectionName]?.contains(videoId) ?? false;
  }

  final _memberships = <String, int>{};

  bool isSavedInAnyCollection(String videoId) =>
      _memberships.containsKey(videoId);

  void _addMembership(String id) {
    _memberships[id] = (_memberships[id] ?? 0) + 1;
  }

  void _removeMembership(String id) {
    final count = _memberships[id]!;
    if (count == 1) {
      _memberships.remove(id);
    } else {
      _memberships[id] = count - 1;
    }
  }

  /// Returns `true` if [name] is valid (non-empty and not reserved "Liked").
  static bool isValidCollectionName(String name) {
    final trimmed = name.trim();
    return trimmed.isNotEmpty && !reserved(trimmed);
  }

  static bool reserved(String name) {
    return const {
      'liked',
      'liked videos',
      'liked photos',
    }.contains(name.trim().toLowerCase());
  }

  Future<void> load({Database? database}) async {
    _db = database;
    _collections.clear();
    _pinned.clear();
    if (database != null) {
      for (final row in await database.query('albums', orderBy: 'rowid')) {
        _collections[row['name'] as String] = <String>{};
        if (row['pinned'] == 1) _pinned.add(row['name'] as String);
      }
      for (final row in await database.query('members', orderBy: 'rowid')) {
        _collections[row['album']]?.add(row['id'] as String);
      }
    } else {
      _prefs ??= await SharedPreferences.getInstance();
      _pinned.addAll(_prefs!.getStringList('pinned_collections') ?? []);
      final raw = _prefs!.getString(_storageKey);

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
                    .toSet();
              }
            }
          }
        } catch (_) {
          // Ignore corrupted preference payload and start clean.
        }
      }
    }
    _memberships.clear();
    for (final ids in _collections.values) {
      ids.forEach(_addMembership);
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

    _collections[trimmed] = <String>{};
    notifyListeners();
    await _persist((batch) {
      batch.insert('albums', {'name': trimmed});
    });
    return trimmed;
  }

  Future<void> addVideoToCollection(String name, String id) =>
      addVideosToCollection(name, [id]);

  Future<void> addVideosToCollection(String name, Iterable<String> ids) async {
    final key = _findKeyCaseInsensitive(name) ?? name.trim();
    if (!_collections.containsKey(key) && !isValidCollectionName(key)) return;
    final list = _collections.putIfAbsent(key, () => <String>{});
    final added = ids.where(list.add).toList();
    if (added.isEmpty) return;
    added.forEach(_addMembership);
    notifyListeners();
    await _persist((batch) {
      batch.insert('albums', {
        'name': key,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      for (final id in added) {
        batch.insert('members', {
          'album': key,
          'id': id,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  Future<void> removeVideoFromCollection(String name, String id) =>
      removeFromCollection(name, {id});

  Future<void> removeFromCollection(String name, Set<String> ids) async {
    final list = _collections[name];
    if (list == null) return;
    final removed = ids.where(list.contains).toList();
    if (removed.isEmpty) return;
    await _persistRemoval(name, removed);
    for (final id in removed) {
      if (list.remove(id)) _removeMembership(id);
    }
    notifyListeners();
    if (_db == null) await _persist((_) {});
  }

  Future<void> _persistRemoval(String name, List<String> removed) async {
    final db = _db;
    if (db == null) return;
    final batch = db.batch();
    for (final id in removed) {
      batch.delete(
        'members',
        where: 'album = ? AND id = ?',
        whereArgs: [name, id],
      );
    }
    await batch.commit(noResult: true);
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
    final removed = _collections.remove(collectionName);
    if (removed != null) {
      _pinned.remove(collectionName);
      removed.forEach(_removeMembership);
      notifyListeners();
      await _persist((batch) {
        batch.delete('albums', where: 'name = ?', whereArgs: [collectionName]);
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('album_sort_$collectionName');
      await prefs.remove('album_mode_$collectionName');
    }
  }

  Future<void> removeVideoEverywhere(String id) => removeVideosEverywhere({id});

  Future<void> removeVideosEverywhere(Set<String> ids) async {
    final removed = ids.where(_memberships.containsKey).toList();
    if (removed.isEmpty) return;
    for (final list in _collections.values) {
      list.removeAll(removed);
    }
    for (final id in removed) {
      _memberships.remove(id);
    }
    notifyListeners();
    await _persist((batch) {
      for (final id in removed) {
        batch.delete('members', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  String? _findKeyCaseInsensitive(String name) {
    final lower = name.toLowerCase();
    for (final key in _collections.keys) {
      if (key.toLowerCase() == lower) return key;
    }
    return null;
  }

  Future<void> _persist(void Function(Batch) write) async {
    final db = _db;
    if (db != null) {
      final batch = db.batch();
      write(batch);
      await batch.commit(noResult: true);
      return;
    }
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList('pinned_collections', _pinned.toList());
    await _prefs!.setString(
      _storageKey,
      jsonEncode(_collections.map((name, ids) => MapEntry(name, ids.toList()))),
    );
  }
}
