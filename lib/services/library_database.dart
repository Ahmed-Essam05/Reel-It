import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// The schema and legacy import commit together in SQLite's onCreate
/// transaction. The old preferences are never overwritten or imported twice.
Future<Database> openLibraryDatabase({
  DatabaseFactory? factory,
  String path = 'reel_it.db',
}) async {
  final prefs = await SharedPreferences.getInstance();
  return (factory ?? databaseFactory).openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 4,
      onUpgrade: (db, old, _) async {
        if (old < 2) await _addPlayback(db);
        if (old < 3) await _addPhotos(db);
        if (old < 4) await _addComments(db);
      },
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE likes (id TEXT PRIMARY KEY)');
        await db.execute('CREATE TABLE albums (name TEXT PRIMARY KEY)');
        await db.execute('''CREATE TABLE members (
        album TEXT REFERENCES albums(name) ON DELETE CASCADE,
        id TEXT NOT NULL, PRIMARY KEY (album,id))''');
        await db.execute('CREATE INDEX members_by_id ON members(id)');
        await db.execute('''CREATE TABLE videos (
        id TEXT PRIMARY KEY, title TEXT, bytes INTEGER, created INTEGER,
        modified INTEGER, duration INTEGER, width INTEGER, height INTEGER,
        mime TEXT, folder TEXT)''');
        await db.execute(
          'CREATE INDEX by_date ON videos(created DESC, title COLLATE NOCASE)',
        );
        await db.execute(
          'CREATE INDEX by_size ON videos(bytes DESC, created DESC)',
        );
        await db.execute(
          'CREATE INDEX by_name ON videos(title COLLATE NOCASE, created DESC)',
        );
        await db.execute('CREATE TABLE snapshot (revision TEXT NOT NULL)');
        await _addPlayback(db);
        await _addPhotos(db);
        await _addComments(db);
        final batch = db.batch();
        for (final id
            in prefs.getStringList('liked_video_ids') ?? const <String>[]) {
          batch.insert('likes', {
            'id': id,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        final raw = prefs.getString('saved_video_collections');
        if (raw != null && raw.isNotEmpty) {
          final legacy = _legacyAlbums(raw);
          for (final entry in legacy.entries) {
            final name = entry.key.trim();
            if (name.isEmpty ||
                name.toLowerCase() == 'liked' ||
                entry.value is! List) {
              continue;
            }
            batch.insert('albums', {
              'name': name,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
            for (final id in (entry.value as List).whereType<String>()) {
              batch.insert('members', {
                'album': name,
                'id': id,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
          }
        }
        await batch.commit(noResult: true);
      },
    ),
  );
}

// Match the legacy store's tolerance for a damaged preference. Keep the
// original value in preferences so it remains recoverable.
Map<String, dynamic> _legacyAlbums(String raw) {
  try {
    final value = jsonDecode(raw);
    if (value is Map<String, dynamic>) return value;
  } on FormatException {
    return const {};
  }
  return const {};
}

Future<void> _addPlayback(Database db) async {
  await db.execute(
    'ALTER TABLE albums ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0',
  );
  await db.execute(
    'CREATE TABLE history (id TEXT PRIMARY KEY, position INTEGER NOT NULL)',
  );
}

// Photo metadata is disposable. Likes, members and history keep their original
// row order and numeric video IDs, including during a direct v1 upgrade.
Future<void> _addPhotos(Database db) async {
  await db.execute('''CREATE TABLE photos (
    id TEXT PRIMARY KEY, title TEXT, bytes INTEGER, created INTEGER,
    modified INTEGER, duration INTEGER, width INTEGER, height INTEGER,
    mime TEXT, folder TEXT, orientation INTEGER)''');
  await db.execute('CREATE TABLE photo_snapshot (revision TEXT NOT NULL)');
  await db.execute(
    'CREATE INDEX photo_date ON photos(created DESC, title COLLATE NOCASE)',
  );
  await db.execute(
    'CREATE INDEX photo_size ON photos(bytes DESC, created DESC)',
  );
  await db.execute(
    'CREATE INDEX photo_name ON photos(title COLLATE NOCASE, created DESC)',
  );
}

// The catalog is disposable. Never cascade a catalog refresh into user notes.
Future<void> _addComments(Database db) async {
  await db.execute('''CREATE TABLE comments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    video TEXT NOT NULL, body TEXT NOT NULL, created INTEGER NOT NULL,
    edited INTEGER, position INTEGER, pinned INTEGER NOT NULL DEFAULT 0
  )''');
  await db.execute(
    'CREATE INDEX comments_by_video ON comments(video, pinned DESC, created DESC, id DESC)',
  );
}
