import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite/sqflite.dart';

import 'sort_store.dart';

typedef VideoRow = Map<String, Object?>;

final _bytes = Expando<int>();
Future<int> mediaSize(AssetEntity asset) =>
    _bytes[asset] == null ? asset.fileSize : Future.value(_bytes[asset]!);

AssetEntity catalogAsset(VideoRow row, {bool photo = false}) {
  final asset = AssetEntity(
    id: row['id'] as String,
    typeInt: (photo ? AssetType.image : AssetType.video).index,
    orientation: row["orientation"] as int? ?? 0,
    title: row['title'] as String?,
    createDateSecond: row['created'] as int,
    modifiedDateSecond: row['modified'] as int,
    duration: row['duration'] as int,
    width: row['width'] as int,
    height: row['height'] as int,
    relativePath: row['folder'] as String?,
    mimeType: row['mime'] as String?,
  );
  _bytes[asset] = row['bytes'] as int?;
  return asset;
}

class CatalogSource {
  CatalogSource({this.photo = false, this.valid});
  final bool photo;
  final bool Function()? valid;
  bool get active => valid?.call() ?? true;
  String get table => photo ? 'photos' : 'videos';
  String get revisions => photo ? 'photo_snapshot' : 'snapshot';
  static const channel = MethodChannel(
    'com.example.tiktok_video_gallery/media_actions',
  );

  static Future<bool> hasChanges(Database db, {bool photo = false}) async {
    final revision = await channel.invokeMethod<String>('catalogRevision');
    if (revision == null) return true;
    final rows = await db.query(photo ? 'photo_snapshot' : 'snapshot');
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
    final snapshot = await db.query(revisions);
    final previous = snapshot.isEmpty
        ? null
        : snapshot.single['revision'] as String;
    if (!active) return;
    if (previous != revision) {
      final since = _deltaStart(previous, revision);
      if (since == null) {
        // Publish the first screen before paying for SQLite writes. An interrupted
        // refresh has no revision and will be rebuilt on the next launch.
        await db.transaction((txn) async {
          await txn.delete(revisions);
          await txn.delete(table);
        });
        await for (final rows in _native(order)) {
          yield rows;
          if (!active) return;
          final batch = db.batch();
          _upsert(batch, rows);
          await batch.commit(noResult: true);
        }
        if (!active) return;
        await db.insert(revisions, {'revision': revision});
        return;
      }
      final changes = <VideoRow>[];
      await for (final rows in _native(order, since: since)) {
        changes.addAll(rows);
      }
      if (!active) return;
      final ids = await channel.invokeListMethod<String>(
        photo ? 'photoIds' : 'videoIds',
      );
      if (ids == null) throw PlatformException(code: 'missing_video_ids');
      final current = ids.toSet();
      final batch = db.batch();
      for (final row in await db.query(table, columns: ['id'])) {
        if (!current.contains(row['id'])) {
          batch.delete(table, where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      _upsert(batch, changes.where((row) => current.contains(row['id'])));
      if (!active) return;
      batch.update(revisions, {'revision': revision});
      await batch.commit(noResult: true);
    }
    final sort = switch (order) {
      VideoSortOrder.oldest => 'created ASC, title COLLATE NOCASE',
      VideoSortOrder.size => 'bytes DESC, created DESC',
      VideoSortOrder.name => 'title COLLATE NOCASE, created DESC',
      _ => 'created DESC, title COLLATE NOCASE',
    };
    var offset = 0;
    while (active) {
      final count = offset == 0 ? 60 : 512;
      final rows = await db.query(
        table,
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
      batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Stream<List<VideoRow>> _native(VideoSortOrder order, {int? since}) async* {
    String? first = order.name;
    try {
      while (active) {
        final limit = first == null ? 512 : 60;
        final rows = first != null && since != null
            ? await channel.invokeListMethod<Object?>(
                photo ? 'photoCatalogDelta' : 'catalogDelta',
                since,
              )
            : await channel.invokeListMethod<Object?>(
                photo ? 'photoCatalogPage' : 'catalogPage',
                first,
              );
        if (rows == null) throw PlatformException(code: 'invalid_cursor');
        if (rows.isNotEmpty) {
          yield [for (final row in rows) Map<String, Object?>.from(row as Map)];
        }
        if (rows.length < limit) break;
        first = null;
      }
    } finally {
      await channel.invokeMethod<void>(
        photo ? 'photoCloseCatalog' : 'closeCatalog',
      );
    }
  }
}
