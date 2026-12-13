import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Stores likes in SQLite when attached to the application database.
class LikesStore extends ChangeNotifier {
  static const String _storageKey = 'liked_video_ids';

  final Set<String> _likedIds = <String>{};
  SharedPreferences? _prefs;
  Database? _db;

  Set<String> get likedIds => Set<String>.unmodifiable(_likedIds);

  int get count => _likedIds.length;

  bool isLiked(String videoId) => _likedIds.contains(videoId);

  Future<void> load({Database? database}) async {
    _db = database;
    if (database != null) {
      final rows = await database.query('likes');
      _likedIds
        ..clear()
        ..addAll(rows.map((row) => row['id'] as String));
      notifyListeners();
      return;
    }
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
    await _persist(videoId);
  }

  Future<void> like(String videoId) async {
    if (_likedIds.add(videoId)) {
      notifyListeners();
      await _persist(videoId);
    }
  }

  Future<void> remove(String videoId) async {
    if (_likedIds.remove(videoId)) {
      notifyListeners();
      await _persist(videoId);
    }
  }

  Future<void> removeMany(Set<String> ids) async {
    final removed = ids.where(_likedIds.remove).toList();
    if (removed.isEmpty) return;
    notifyListeners();
    final db = _db;
    if (db == null) return _persist(removed.first);
    final batch = db.batch();
    for (final id in removed) {
      batch.delete('likes', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  Future<void> _persist(String id) async {
    final db = _db;
    if (db != null) {
      if (_likedIds.contains(id)) {
        await db.insert('likes', {
          'id': id,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      } else {
        await db.delete('likes', where: 'id = ?', whereArgs: [id]);
      }
      return;
    }
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(_storageKey, _likedIds.toList(growable: false));
  }
}
