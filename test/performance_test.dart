import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiktok_video_gallery/pages/saved_library_page.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/collections_store.dart';
import 'package:tiktok_video_gallery/services/likes_store.dart';
import 'package:tiktok_video_gallery/services/media.dart';
import 'package:tiktok_video_gallery/services/thumbnail_cache.dart';
import 'package:tiktok_video_gallery/services/video_index.dart';

class _Counts {
  int calls = 0;
  int reads = 0;
}

class _Video extends AssetEntity {
  _Video(String id, {int modified = 1, String title = 'Beach'})
    : super(
        id: id,
        title: title,
        modifiedDateSecond: modified,
        typeInt: 2,
        width: 320,
        height: 240,
      );

  final counts = _Counts();

  @override
  String? get title {
    counts.reads++;
    return super.title;
  }

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 95,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) async {
    counts.calls++;
    return size.width == 400 ? null : Uint8List(4);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('thumbnail requests share work, retry misses and evict least recently used bytes', () async {
    final cache = ThumbnailCache(maxBytes: 8);
    final a = _Video('a');
    final b = _Video('b');
    await Future.wait([cache.load(a, 320), cache.load(a, 320)]);
    await cache.load(b, 320);
    await cache.load(a, 320);
    await cache.load(_Video('c'), 320);
    await cache.load(a, 320);
    expect(a.counts.calls, 1);
    await cache.load(b, 320);
    expect(b.counts.calls, 2);
    final changed = _Video('a', modified: 2);
    await cache.load(changed, 320);
    await cache.load(changed, 400);
    await cache.load(changed, 400);
    expect(changed.counts.calls, 3);
  });

  test(
    'catalog keeps cover order and drops missing IDs, names track renames',
    () {
      final a = _Video('a');
      final b = _Video('b');
      final videos = [b, a];
      final index = VideoIndex(videos);
      expect(VideoIndex(videos), same(index));
      expect(index.likedSummary(['a', 'missing', 'b']), (count: 2, cover: b));
      expect(index.inCatalogOrder(['a', 'missing', 'b']), [b, a]);
      expect(normalizedTitle(a), 'beach');
      expect(normalizedTitle(a), 'beach');
      expect(a.counts.reads, 1);
      expect(normalizedTitle(_Video('a', title: 'New')), 'new');
    },
  );

  test(
    'membership survives reload and removal from just one collection',
    () async {
      final store = CollectionsStore();
      await store.load();
      await store.addVideoToCollection('A', '1');
      await store.addVideoToCollection('A', '1');
      await store.addVideoToCollection('B', '1');
      await store.load();
      await store.deleteCollection('B');
      expect(store.isSavedInAnyCollection('1'), isTrue);
      await store.removeVideoFromCollection('A', '1');
      expect(store.isSavedInAnyCollection('1'), isFalse);
      await store.addVideoToCollection('A', '1');
      await store.removeVideoEverywhere('1');
      expect(store.isSavedInAnyCollection('1'), isFalse);
    },
  );

  testWidgets(
    'removing a cover updates only the affected album and preserves files',
    (tester) async {
      final videos = [_Video('first'), _Video('second')];
      final likes = LikesStore();
      final collections = CollectionsStore();
      await likes.load();
      await collections.load();
      for (final asset in videos) {
        await likes.like(asset.id);
        await collections.addVideoToCollection('Trips', asset.id);
        await collections.addVideoToCollection('Other', asset.id);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SavedLibraryPage(
              allVideos: videos,
              likesStore: likes,
              collectionsStore: collections,
              sortVideos: (items, _) async => items,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String?>('first')), findsNWidgets(3));
      expect(find.text('2 videos'), findsNWidgets(3));
      expect(videos.last.counts.calls, 0);
      await collections.removeFromCollection('Trips', {'first'});
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String?>('second')), findsOneWidget);
      expect(find.text('1 video'), findsOneWidget);
      expect(videos.last.counts.calls, 1);
      await likes.removeMany({'first'});
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String?>('second')), findsNWidgets(2));
      expect(find.text('1 video'), findsNWidgets(2));
      expect(find.text('2 videos'), findsOneWidget);
      expect(collections.videoIdsFor('Other'), ['first', 'second']);
      expect(videos, hasLength(2));
    },
  );

  testWidgets(
    'Saved defers cover requests until active and shows current likes',
    (tester) async {
      final tab = ValueNotifier(0);
      final video = _Video('hidden');
      final likes = LikesStore();
      await likes.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SavedLibraryPage(
              allVideos: [video],
              likesStore: likes,
              collectionsStore: CollectionsStore(),
              activeTabListenable: tab,
              sortVideos: (videos, _) async => videos,
            ),
          ),
        ),
      );
      await likes.like(video.id);
      await tester.pump();
      expect(video.counts.calls, 0);
      tab.value = 2;
      await tester.pump();
      expect(video.counts.calls, 1);
      expect(find.text('1 video'), findsOneWidget);
    },
  );

  test(
    'same numeric IDs keep independent covers and discard a late photo decode',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final result = Completer<Uint8List>();
      messenger.setMockMethodCallHandler(
        CatalogSource.channel,
        (call) async => result.future,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      final cache = ThumbnailCache();
      final clip = _Video('5');
      final image = AssetEntity(
        id: '5',
        typeInt: 1,
        width: 1,
        height: 1,
        modifiedDateSecond: 1,
      );
      final cover = await cache.load(clip, 320);
      final preview = cache.load(image, 320);
      cache.evict(photoKey);
      result.complete(Uint8List(6));
      expect(await preview, isNull);
      expect(cache.peek(image, 320), isNull);
      expect(cache.peek(clip, 320), same(cover));
      expect(VideoIndex([clip, image])['p:5'], same(image));
    },
  );
}
