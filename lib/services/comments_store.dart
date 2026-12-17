import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import 'media.dart';

class CommentsScope extends InheritedNotifier<CommentsStore> {
  const CommentsScope({
    super.key,
    required super.notifier,
    required super.child,
  });
  static CommentsStore? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CommentsScope>()?.notifier;
}

class MediaComment {
  MediaComment.fromRow(Map<String, Object?> row)
    : id = row['id'] as int,
      body = row['body'] as String,
      created = DateTime.fromMillisecondsSinceEpoch(row['created'] as int),
      edited = row['edited'] != null,
      pinned = row['pinned'] == 1,
      position = row['position'] as int?;
  final int id;
  final String body;
  final DateTime created;
  final bool edited, pinned;
  final int? position;
}

class CommentsStore extends ChangeNotifier {
  CommentsStore(this._db);
  // The v4 column named video stores the full media key (e.g. 42 or p:42).
  final Database _db;
  final _counts = <String, int>{};
  int count(String mediaKey) => _counts[mediaKey] ?? 0;

  Future<void> load() async {
    final rows = await _db.rawQuery(
      'SELECT video, COUNT(*) AS total FROM comments GROUP BY video',
    );
    _counts.clear();
    for (final row in rows) {
      _counts[row['video'] as String] = row['total'] as int;
    }
  }

  Future<List<MediaComment>> thread(String mediaKey) async => (await _db.query(
    'comments',
    where: 'video = ?',
    whereArgs: [mediaKey],
    orderBy: 'pinned DESC, created DESC, id DESC',
  )).map(MediaComment.fromRow).toList();

  Future<int> save(
    String mediaKey,
    String text, {
    int? id,
    int? position,
  }) async {
    final body = text.trim();
    if (body.isEmpty) throw ArgumentError('Empty comment');
    final now = DateTime.now().millisecondsSinceEpoch;
    final values = {
      'body': body,
      'position': photoKey(mediaKey) ? null : position,
    };
    if (id != null) {
      await _update(mediaKey, id, {...values, 'edited': now});
      return id;
    }
    final inserted = await _db.insert('comments', {
      ...values,
      'created': now,
      'video': mediaKey,
    });
    _counts[mediaKey] = count(mediaKey) + 1;
    notifyListeners();
    return inserted;
  }

  Future<void> pin(String mediaKey, int id, bool pinned) =>
      _update(mediaKey, id, {'pinned': pinned ? 1 : 0});

  Future<void> _update(
    String mediaKey,
    int id,
    Map<String, Object?> values,
  ) async {
    final changes = await _db.update(
      'comments',
      values,
      where: 'video = ? AND id = ?',
      whereArgs: [mediaKey, id],
    );
    if (changes != 1) throw StateError('Comment unavailable');
  }

  Future<void> delete(String mediaKey, int id) async {
    final changes = await _db.delete(
      'comments',
      where: 'video = ? AND id = ?',
      whereArgs: [mediaKey, id],
    );
    if (changes == 1) {
      _counts[mediaKey] = count(mediaKey) - 1;
      notifyListeners();
    }
  }
}
