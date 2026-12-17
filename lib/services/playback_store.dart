import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'media.dart';

String folderOf(AssetEntity asset) {
  final path = asset.relativePath?.replaceAll('\\', '/').trim() ?? '';
  return path.replaceFirst(RegExp(r'/+$'), '');
}

String speedLabel(double value) =>
    '${value == value.round() ? value.toInt() : value}×';

/// Settings rarely change. History has a separate signal so that recording
/// playback never invalidates the feed or its players.
class PlaybackStore extends ChangeNotifier {
  static const speeds = [0.5, 1.0, 1.5, 2.0, 3.0];
  late SharedPreferences _prefs;
  late Database _db;
  double _speed = 1;
  bool _continueWatching = true;
  bool _edgeSeek = true;
  int _seekSeconds = 10;
  bool _adaptiveBoost = true;
  bool _filterSaved = true;
  Set<String> _hidden = {};
  final _positions = <String, int>{};
  final history = ValueNotifier<int>(0);
  bool _disposed = false;

  double get speed => _speed;
  bool get continueWatching => _continueWatching;
  int get seekSeconds => _seekSeconds;
  bool get adaptiveBoost => _adaptiveBoost;
  bool get filterSaved => _filterSaved;
  bool get edgeSeek => _edgeSeek;
  Set<String> get hidden => Set.unmodifiable(_hidden);
  Iterable<String> get recent => _positions.keys.toList().reversed;
  String? get latest => _positions.isEmpty ? null : _positions.keys.last;
  Duration position(String id) => Duration(milliseconds: _positions[id] ?? 0);

  Future<void> load(Database db) async {
    _db = db;
    await loadPreferences();
    _positions.clear();
    for (final row in await db.query('history', orderBy: 'rowid')) {
      _positions[row['id'] as String] = row['position'] as int;
    }
  }

  Future<void> loadPreferences() async {
    _prefs = await SharedPreferences.getInstance();
    final saved = _prefs.getDouble('playback_speed');
    _speed = speeds.contains(saved) ? saved! : 1;
    _continueWatching = _prefs.getBool('continue_watching') ?? true;
    _edgeSeek = _prefs.getBool('edge_seek') ?? true;
    _seekSeconds = _prefs.getInt('seek_seconds') ?? 10;
    _adaptiveBoost = _prefs.getBool('adaptive_boost') ?? true;
    _filterSaved = _prefs.getBool('filter_saved') ?? true;
    _hidden = _prefs.getStringList('hidden_folders')?.toSet() ?? {};
    _feedCache = Expando();
  }

  Future<void> setSpeed(double value) async {
    if (!speeds.contains(value) || value == _speed) return;
    _speed = value;
    notifyListeners();
    await _prefs.setDouble('playback_speed', value);
  }

  Future<void> setContinueWatching(bool value) async {
    _continueWatching = value;
    notifyListeners();
    await _prefs.setBool('continue_watching', value);
  }

  Future<void> setEdgeSeek(bool value) async {
    _edgeSeek = value;
    notifyListeners();
    await _prefs.setBool('edge_seek', value);
  }

  Future<void> setSeekSeconds(int seconds) async {
    if (seconds <= 0) return;
    _seekSeconds = seconds;
    notifyListeners();
    await _prefs.setInt('seek_seconds', seconds);
  }

  Future<void> setAdaptiveBoost(bool enabled) async {
    _adaptiveBoost = enabled;
    notifyListeners();
    await _prefs.setBool('adaptive_boost', enabled);
  }

  Future<void> setFilterSaved(bool enabled) async {
    _filterSaved = enabled;
    notifyListeners();
    await _prefs.setBool('filter_saved', enabled);
  }

  Future<void> setHidden(Set<String> folders) async {
    _hidden = Set.of(folders);
    _feedCache = Expando();
    notifyListeners();
    await _prefs.setStringList('hidden_folders', folders.toList());
  }

  // Keep list identity stable on overlay changes, even with exclusions.
  var _feedCache = Expando<List<AssetEntity>>();

  List<AssetEntity> visibleVideos(
    List<AssetEntity> videos, {
    bool saved = false,
  }) {
    if (_hidden.isEmpty || (saved && !_filterSaved)) return videos;
    return _feedCache[videos] ??= videos
        .where((v) => !_hidden.contains(folderOf(v)))
        .toList(growable: false);
  }

  // Replace moves a revisited video to the newest row. Checkpoints update
  // only existing rows, so a late pause cannot resurrect a deleted video.
  Future<void> record(String id, Duration value, {bool started = false}) async {
    if (_disposed || (!started && id != latest)) return;
    final ms = value.inMilliseconds;
    if (latest == id && _positions[id] == ms) return;
    final move = latest != id;
    _positions.remove(id);
    _positions[id] = ms;
    try {
      if (move) {
        await _db.insert('history', {
          'id': id,
          'position': ms,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } else {
        await _db.update(
          'history',
          {'position': ms},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      if (!_disposed) history.value++;
    } on DatabaseException catch (error) {
      debugPrint('Could not save playback position: $error');
    }
  }

  Future<void> clearHistory() async {
    _positions.clear();
    await _db.delete('history');
    if (!_disposed) history.value++;
  }

  Future<void> forget(Set<String> ids) async {
    _positions.removeWhere((id, _) => ids.contains(id));
    final batch = _db.batch();
    for (final id in ids) {
      batch.delete('history', where: 'id = ?', whereArgs: [id]);
      batch.delete(
        photoKey(id) ? 'photos' : 'videos',
        where: 'id = ?',
        whereArgs: [rawId(id)],
      );
    }
    await batch.commit(noResult: true);
    if (!_disposed) history.value++;
  }

  @override
  void dispose() {
    _disposed = true;
    history.dispose();
    super.dispose();
  }
}
