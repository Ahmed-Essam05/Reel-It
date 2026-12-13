import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite/sqflite.dart';

import 'sort_store.dart';

typedef VideoRow = Map<String, Object?>;

AssetEntity catalogAsset(VideoRow row) => AssetEntity(
  id: row['id'] as String,
  typeInt: 2,
  title: row['title'] as String?,
  createDateSecond: row['created'] as int,
  modifiedDateSecond: row['modified'] as int,
  duration: row['duration'] as int,
  width: row['width'] as int,
  height: row['height'] as int,
  relativePath: row['folder'] as String?,
  mimeType: row['mime'] as String?,
);

class CatalogSource {
  static const channel = MethodChannel(
    'com.example.tiktok_video_gallery/media_actions',
  );

  static Future<bool> hasChanges(Database db) async {
    final revision = await channel.invokeMethod<String>('catalogRevision');
    if (revision == null) return false;
    final rows = await db.query('snapshot');
    return rows.isEmpty || rows.single['revision'] != revision;
  }

  Stream<List<VideoRow>> pages(
    VideoSortOrder order, {
    Database? database,
  }) async* {
    final db = database;
    if (db == null) {
      yield* _native(order);
      return;
    }
    final revision = await channel.invokeMethod<String>('catalogRevision');
    if (revision == null) {
      yield* _native(order);
      return;
    }
    final snapshot = await db.query('snapshot');
    final previous = snapshot.isEmpty
        ? null
        : snapshot.single['revision'] as String;
    if (previous != revision) {
      final since = _deltaStart(previous, revision);
      if (since == null) {
        // Publish the first screen before paying for SQLite writes. An interrupted
        // refresh has no revision and will be rebuilt on the next launch.
        await db.transaction((txn) async {
          await txn.delete('snapshot');
          await txn.delete('videos');
        });
        await for (final rows in _native(order)) {
          yield rows;
          final batch = db.batch();
          _upsert(batch, rows);
          await batch.commit(noResult: true);
        }
        await db.insert('snapshot', {'revision': revision});
        return;
      }
      final changes = <VideoRow>[];
      await for (final rows in _native(order, since: since)) {
        changes.addAll(rows);
      }
      final ids = await channel.invokeListMethod<String>('videoIds');
      if (ids == null) throw PlatformException(code: 'missing_video_ids');
      final current = ids.toSet();
      final batch = db.batch();
      for (final row in await db.query('videos', columns: ['id'])) {
        if (!current.contains(row['id'])) {
          batch.delete('videos', where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      _upsert(batch, changes.where((row) => current.contains(row['id'])));
      batch.update('snapshot', {'revision': revision});
      await batch.commit(noResult: true);
    }
    final sort = switch (order) {
      VideoSortOrder.size => 'bytes DESC, created DESC',
      VideoSortOrder.name => 'title COLLATE NOCASE, created DESC',
      _ => 'created DESC, title COLLATE NOCASE',
    };
    var offset = 0;
    while (true) {
      final count = offset == 0 ? 60 : 512;
      final rows = await db.query(
        'videos',
        orderBy: sort,
        limit: count,
        offset: offset,
      );
      if (rows.isNotEmpty) yield rows;
      if (rows.length < count) break;
      offset += count;
    }
  }

  // Generations are comparable only within one volume and MediaStore version.
  int? _deltaStart(String? before, String after) {
    if (before == null || before.contains('|') || after.contains('|')) {
      return null;
    }
    final split = before.lastIndexOf(':');
    if (split < 0 ||
        split != after.lastIndexOf(':') ||
        before.substring(0, split) != after.substring(0, split)) {
      return null;
    }
    final old = int.tryParse(before.substring(split + 1));
    final next = int.tryParse(after.substring(split + 1));
    return old != null && next != null && old < next ? old : null;
  }

  void _upsert(Batch batch, Iterable<VideoRow> rows) {
    for (final row in rows) {
      batch.insert('videos', row, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Stream<List<VideoRow>> _native(VideoSortOrder order, {int? since}) async* {
    String? first = order.name;
    try {
      while (true) {
        final limit = first == null ? 512 : 60;
        final rows = first != null && since != null
            ? await channel.invokeListMethod<Object?>('catalogDelta', since)
            : await channel.invokeListMethod<Object?>('catalogPage', first);
        if (rows == null) throw PlatformException(code: 'invalid_cursor');
        if (rows.isNotEmpty) {
          yield [for (final row in rows) Map<String, Object?>.from(row as Map)];
        }
        if (rows.length < limit) break;
        first = null;
      }
    } finally {
      await channel.invokeMethod<void>('closeCatalog');
    }
  }
}
