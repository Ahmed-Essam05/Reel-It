import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/collections_store.dart';
import 'package:tiktok_video_gallery/services/library_database.dart';
import 'package:tiktok_video_gallery/services/likes_store.dart';
import 'package:tiktok_video_gallery/services/comments_store.dart';
import 'package:tiktok_video_gallery/services/playback_store.dart';
import 'package:tiktok_video_gallery/services/sort_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;
  late Directory directory;
  Future<Database> open() => openLibraryDatabase(
    factory: databaseFactoryFfi,
    path: '${directory.path}/library.db',
  );
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'liked_video_ids': ['1', '2'],
      'saved_video_collections': '{"Trips":["2","1","1"],"Empty":[]}',
    });
    directory = await Directory.systemTemp.createTemp('reel-test');
    db = await open();
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });
  test(
    'photo and video notes with identical Android IDs stay separate',
    () async {
      final store = CommentsStore(db);
      final video = await store.save('41', 'Clip', position: 1234);
      final photo = await store.save('p:41', 'Picture', position: 9000);
      await store.pin('p:41', photo, true);
      await db.delete('photos');
      await db.close();
      db = await open();
      final restored = CommentsStore(db);
      await restored.load();
      expect(restored.count('41'), 1);
      expect(restored.count('p:41'), 1);
      final note = (await restored.thread('p:41')).single;
      expect(note.body, 'Picture');
      expect(note.pinned, isTrue);
      expect(note.position, isNull);
      await restored.save('p:41', 'Edited picture', id: photo);
      await restored.delete('p:41', video);
      expect((await restored.thread('41')).single.position, 1234);
      await restored.delete('p:41', photo);
      expect(restored.count('p:41'), 0);
      expect(restored.count('41'), 1);
    },
  );

  test(
    'version 3 upgrade and catalog resets preserve private comments',
    () async {
      await db.execute('DROP TABLE comments');
      await db.execute("INSERT INTO history VALUES ('2',1234)");
      await db.setVersion(3);
      await db.close();
      db = await open();
      final store = CommentsStore(db);
      await store.load();
      final id = await store.save('2', 'First', position: 34000);
      final second = await store.save('2', 'Second');
      await store.save('3', 'Other video');
      await store.pin('2', id, true);
      await store.save('2', 'مرحبا', id: id, position: 34000);
      await db.delete('videos');
      await db.close();
      db = await open();
      final restored = CommentsStore(db);
      await restored.load();
      expect(restored.count('2'), 2);
      final notes = await restored.thread('2');
      expect(notes.first.body, 'مرحبا');
      expect(notes.first.edited, isTrue);
      expect(notes.first.position, 34000);
      expect(notes.first.pinned, isTrue);
      await restored.pin('2', id, false);
      expect((await restored.thread('2')).first.id, second);
      await restored.delete('3', id);
      expect(restored.count('2'), 2);
      await restored.delete('2', id);
      expect(restored.count('2'), 1);
      expect((await restored.thread('3')).single.body, 'Other video');
      expect(await db.query('history'), hasLength(1));
      expect(await db.query('likes'), hasLength(2));
      expect(await db.query('members'), hasLength(2));
    },
  );
  test(
    'legacy import runs once and SQLite preserves membership edits',
    () async {
      final likes = LikesStore();
      final albums = CollectionsStore();
      await likes.load(database: db);
      await albums.load(database: db);
      expect(likes.likedIds, {'1', '2'});
      expect(albums.videoIdsFor('Trips'), ['2', '1']);
      expect(albums.collectionNames, ['Trips', 'Empty']);
      await likes.remove('1');
      await likes.like('3');
      await albums.addVideoToCollection('New', '2');
      await albums.deleteCollection('Trips');
      await albums.addVideoToCollection('New', '4');
      await albums.removeVideoEverywhere('2');
      await db.close();
      db = await open();
      await likes.load(database: db);
      await albums.load(database: db);
      expect(likes.likedIds, {'2', '3'});
      expect(albums.collectionNames, ['Empty', 'New']);
      expect(albums.videoIdsFor('New'), ['4']);
      expect(await db.query('members'), [
        {'album': 'New', 'id': '4'},
      ]);
    },
  );
  test(
    'cache reuses a snapshot, reconciles changes and rebuilds after a reset',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var revision = 'primary:v1:8';
      final calls = <String>[];
      Map<String, Object?> row(String id) => {
        'id': id,
        'title': 'clip$id',
        'duration': 1,
        'width': 2,
        'height': 3,
        'bytes': 4,
        'created': int.parse(id),
        'modified': 0,
      };
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'catalogRevision':
            return revision;
          case 'catalogPage':
            return [row('2'), row('1')];
          case 'catalogDelta':
            expect(call.arguments, 8);
            return [
              row('3'),
              {...row('2'), 'title': 'updated'},
            ];
          case 'videoIds':
            return ['2', '3'];
          case 'closeCatalog':
            return null;
          default:
            fail('unexpected method');
        }
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      Future<List<Object?>> titles() => CatalogSource()
          .pages(VideoSortOrder.date, database: db)
          .expand((page) => page.map((r) => r['title']))
          .toList();
      expect(await titles(), ['clip2', 'clip1']);
      calls.clear();
      expect(await titles(), ['clip2', 'clip1']);
      expect(calls, ['catalogRevision']);
      revision = 'primary:v1:11';
      expect(await titles(), ['clip3', 'updated']);
      expect(calls, contains('videoIds'));
      revision = 'primary:v2:14';
      expect(await titles(), ['clip2', 'clip1']);
      expect(calls, contains('catalogPage'));
    },
  );
  test('upgrade v1 preserves albums and likes, pins and batched edits survive reopening', () async {
    await db.close();
    final path = '${directory.path}/library.db';
    await databaseFactoryFfi.deleteDatabase(path);
    db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE albums (name TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE likes (id TEXT PRIMARY KEY)');
          await db.execute(
            'CREATE TABLE members (album TEXT, id TEXT, PRIMARY KEY (album, id))',
          );
          await db.insert('albums', {'name': 'Original'});
          await db.insert('members', {'album': 'Original', 'id': '3'});
          await db.insert('likes', {'id': '3'});
        },
      ),
    );
    await db.close();
    db = await open();
    final albums = CollectionsStore();
    final likes = LikesStore();
    await albums.load(database: db);
    await likes.load(database: db);
    expect(likes.likedIds, {'3'});
    expect(albums.videoIdsFor('Original'), ['3']);
    await albums.addVideosToCollection('New', ['3', '4', '3', '5']);
    await albums.togglePin('New');
    await albums.removeVideosEverywhere({'4', '5'});
    await likes.removeMany({'3', '4'});
    await db.close();
    db = await open();
    await albums.load(database: db);
    await likes.load(database: db);
    expect(likes.likedIds, isEmpty);
    expect(albums.collectionNames, ['New', 'Original']);
    expect(albums.isPinned('New'), isTrue);
    expect(albums.videoIdsFor('New'), ['3']);
    await albums.togglePin('New');
    expect(albums.collectionNames, ['Original', 'New']);
  });

  test(
    'watch order, checkpoints, preferences and exact folder filtering persist',
    () async {
      final store = PlaybackStore();
      await store.load(db);
      await store.record('1', const Duration(seconds: 1), started: true);
      await store.record('2', const Duration(seconds: 2), started: true);
      await store.record('1', const Duration(seconds: 5), started: true);
      await store.record('1', const Duration(seconds: 11));
      await store.record('2', const Duration(seconds: 99));
      await store.setSpeed(3);
      await store.setAdaptiveBoost(false);
      await store.setSeekSeconds(17);
      await store.setFilterSaved(false);
      await store.setEdgeSeek(false);
      await store.setContinueWatching(false);
      await store.setHidden({'DCIM/Camera'});
      await db.close();
      db = await open();
      final restored = PlaybackStore();
      await restored.load(db);
      expect(restored.recent, ['1', '2']);
      expect(restored.position('1'), const Duration(seconds: 11));
      expect(restored.position('2'), const Duration(seconds: 2));
      expect(restored.speed, 3);
      expect(restored.adaptiveBoost, isFalse);
      expect(restored.seekSeconds, 17);
      expect(restored.filterSaved, isFalse);
      expect(restored.edgeSeek, isFalse);
      expect(restored.continueWatching, isFalse);
      final videos = [
        for (final path in ['DCIM/Camera/', 'Movies/Camera/', 'DCIM/Camera 2/'])
          AssetEntity(
            id: path,
            typeInt: 2,
            width: 1,
            height: 1,
            relativePath: path,
          ),
      ];
      expect(restored.visibleVideos(videos), videos.skip(1));
      expect(
        restored.visibleVideos(videos),
        same(restored.visibleVideos(videos)),
      );
      expect(restored.visibleVideos(videos, saved: true), videos);
      await restored.setFilterSaved(true);
      expect(restored.visibleVideos(videos, saved: true), videos.skip(1));
      await restored.setHidden({});
      expect(restored.visibleVideos(videos), videos);
      await restored.forget({'1'});
      await restored.record('1', const Duration(seconds: 12));
      expect(restored.latest, '2');
      await restored.clearHistory();
      await restored.load(db);
      expect(restored.recent, isEmpty);
      expect(restored.latest, isNull);
    },
  );

  test('v2 preserves rows, pins and collisions across two v3 opens', () async {
    await db.execute(
      "INSERT INTO albums (name,pinned) VALUES ('Liked Photos',1)",
    );
    await db.execute("INSERT INTO history VALUES ('2',1234)");
    await db.execute('DROP TABLE photos');
    await db.execute('DROP TABLE photo_snapshot');
    await db.execute('DROP TABLE comments');
    await db.setVersion(2);
    await db.close();
    db = await open();
    final likes = LikesStore(), albums = CollectionsStore();
    await likes.load(database: db);
    await albums.load(database: db);
    expect(albums.collectionNames, ['Liked Photos', 'Trips', 'Empty']);
    expect(albums.isPinned('Liked Photos'), isTrue);
    expect(albums.videoIdsFor('Trips'), ['2', '1']);
    expect(await albums.createCollection('LIKED VIDEOS'), isNull);
    await albums.addVideosToCollection('Liked Photos', ['2', 'p:2']);
    await likes.like('p:2');
    await likes.remove('2');
    await db.close();
    db = await open();
    await likes.load(database: db);
    await albums.load(database: db);
    expect(likes.likedIds, {'1', 'p:2'});
    expect(albums.videoIdsFor('Liked Photos'), ['2', 'p:2']);
    final playback = PlaybackStore();
    await playback.load(db);
    expect(playback.position('2').inMilliseconds, 1234);
    await playback.forget({'p:2'});
    expect(await db.query('history'), hasLength(1));
    expect(await db.getVersion(), 4);
  });

  test(
    'photo delta and cached video snapshot never prune each other',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var generation = 1;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        calls.add(call.method);
        if (call.method == 'catalogRevision') {
          return 'primary:version:$generation';
        }
        if (call.method == 'photoIds') return <String>[];
        if (call.method == 'photoCatalogDelta') return [];
        if (call.method.endsWith('Page')) {
          return [
            {'id': '7', 'created': 1, 'title': 'seven'},
          ];
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      Future<int> scan(bool photo) =>
          CatalogSource(photo: photo)
              .pages(VideoSortOrder.date, database: db)
              .expand((v) => v)
              .length;
      expect(await scan(false), 1);
      expect(await scan(true), 1);
      calls.clear();
      expect(await scan(true), 1);
      expect(calls, ['catalogRevision']);
      generation++;
      expect(await scan(true), 0);
      expect(await db.query('videos'), hasLength(1));
      expect(calls, contains('photoIds'));
      expect(calls, isNot(contains('videoIds')));
    },
  );
}
