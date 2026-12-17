import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiktok_video_gallery/pages/album_videos_page.dart';
import 'package:tiktok_video_gallery/pages/home_page.dart';
import 'package:tiktok_video_gallery/pages/permission_gate_page.dart';
import 'package:tiktok_video_gallery/pages/saved_library_page.dart';
import 'package:tiktok_video_gallery/pages/settings_page.dart';
import 'package:tiktok_video_gallery/pages/video_feed_page.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/collections_store.dart';
import 'package:tiktok_video_gallery/services/likes_store.dart';
import 'package:tiktok_video_gallery/services/media.dart';
import 'package:tiktok_video_gallery/services/playback_store.dart';
import 'package:tiktok_video_gallery/services/sort_store.dart';
import 'package:tiktok_video_gallery/services/video_library_service.dart';
import 'package:tiktok_video_gallery/widgets/photo_view.dart';
import 'package:tiktok_video_gallery/widgets/video_feed_item.dart';
import 'package:tiktok_video_gallery/widgets/video_grid_tile.dart';
import 'package:tiktok_video_gallery/widgets/video_selection.dart';

void main() {
  testWidgets(
    'photo renderer fits landscape and portrait, requests detail and releases zoom',
    (tester) async {
      final bytes = await tester.runAsync(() async {
        final image = await createTestImage(width: 40, height: 20);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return data!.buffer.asUint8List();
      });
      final frames = <int>[];
      final zoom = <bool>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'photoPreview') {
          frames.add(call.arguments['size'] as int);
          return bytes;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      final asset = AssetEntity(
        id: '444',
        typeInt: 1,
        width: 12000,
        height: 6000,
      );
      Future<void> show(AssetEntity item, bool blur) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PhotoView(
                key: ValueKey(item.mediaKey),
                asset: item,
                blur: blur,
                hidden: false,
                current: true,
                onReady: () {},
                onZoom: zoom.add,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      await show(asset, true);
      expect(find.byType(ImageFiltered), findsOneWidget);
      expect(tester.widgetList<Image>(find.byType(Image)).map((a) => a.fit), [
        BoxFit.cover,
        BoxFit.contain,
      ]);
      final a = await tester.startGesture(const Offset(300, 300), pointer: 1);
      final b = await tester.startGesture(const Offset(500, 300), pointer: 2);
      await tester.pump();
      await a.moveBy(const Offset(-110, 0));
      await b.moveBy(const Offset(110, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      expect(zoom, [true]);
      expect(frames.last, 3072);
      await tester.tap(find.textContaining('Reset zoom'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(zoom, [true, false]);
      await show(asset, false);
      expect(find.byType(ImageFiltered), findsNothing);
      await show(asset.copyWith(orientation: 90), true);
      expect(find.byType(ImageFiltered), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'search and date viewers sort only their results and leave Home unchanged',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final today = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'videoSizes') {
          return {'0': 1, '1': 2, '2': 3, '3': 4};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      final videos = [
        for (var i = 0; i < 4; i++)
          _FakeVideoAsset(
            id: '$i',
            title: i == 1 ? 'other.mp4' : 'trip${4 - i}.mp4',
            createDateSecond: i == 3 ? 1 : today,
            bytes: i + 1,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomePage(
              videos: videos,
              likesStore: LikesStore(),
              sortOrder: VideoSortOrder.date,
              sortVideos: VideoLibraryService().sortVideos,
              onSelectSortOrder: (_, _, _) async =>
                  fail('Filtered sort changed Home'),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> checkViewer(List<String> expected) async {
        await tap(find.byType(VideoGridTile).first);
        final viewer = find.byType(VideoFeedPage);
        await tap(find.byTooltip('More'));
        await tap(find.text('Sort'));
        for (final order in [
          'Name',
          'Newest to oldest',
          'Oldest to newest',
          'Size',
          'Random',
        ]) {
          expect(find.text(order), findsOneWidget);
        }
        expect(find.text('Watch order'), findsNothing);
        await tap(find.text('Size'));
        expect(
          tester.widget<VideoFeedPage>(viewer).videos.map((v) => v.id),
          expected,
        );
        expect(
          tester.widget<VideoFeedPage>(viewer).sortOrder,
          VideoSortOrder.size,
        );
        for (final label in ['Random', 'Shuffle again']) {
          final pages = tester
              .widget<PageView>(find.byType(PageView))
              .controller!;
          if (expected.length > 2) {
            pages.jumpToPage(1);
            await tester.pumpAndSettle();
          }
          final before = tester
              .widget<VideoFeedPage>(viewer)
              .videos
              .map((v) => v.id)
              .toList();
          final current = before[pages.page!.round()];
          await tap(find.byTooltip('More'));
          await tap(find.text('Sort'));
          await tap(find.text(label));
          final after = tester
              .widget<VideoFeedPage>(viewer)
              .videos
              .map((v) => v.id);
          expect(pages.page, 0);
          expect(after.first, isNot(current));
          expect(after, unorderedEquals(expected));
          if (before.length > 2 || current == before.first) {
            expect(after, isNot(orderedEquals(before)));
          }
        }
        final controller = tester
            .widget<PageView>(find.byType(PageView))
            .controller!;
        for (final label in [
          'Oldest to newest',
          'Newest to oldest',
          'Name',
          'Size',
        ]) {
          controller.jumpToPage(1);
          await tester.pumpAndSettle();
          await tap(find.byTooltip('More'));
          await tap(find.text('Sort'));
          await tap(find.text(label));
          expect(controller.page, 0, reason: label);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          tester.widget<HomePage>(find.byType(HomePage)).sortOrder,
          VideoSortOrder.date,
        );
      }

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'TRIP');

      await tester.pump(const Duration(milliseconds: 250));
      await checkViewer(['3', '2', '0']);
      await tap(find.byTooltip('Filter & Sort'));
      await tap(find.text('Filter by date'));
      await tap(find.text('Today'));
      await checkViewer(['2', '0']);
      await tap(find.byIcon(Icons.clear_rounded));
      await checkViewer(['2', '1', '0']);
    },
  );

  testWidgets(
    'history viewer restores its original watch order after playback changes recency',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _RecentPlayback();
      final videos = [
        for (final id in ['1', '2', '3'])
          _FakeVideoAsset(
            id: id,
            title: '$id.mp4',
            createDateSecond: int.parse(id),
            bytes: 1,
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: AlbumVideosPage(
            title: 'Watch history',
            kind: AlbumKind.history,
            allVideos: videos,
            playback: store,
            likesStore: LikesStore(),
            collectionsStore: CollectionsStore(),
            sortVideos: VideoLibraryService().sortVideos,
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final tiles = find.byType(VideoGridTile);
      await tap(tiles.last);
      store.recent
        ..remove('1')
        ..insert(0, '1');
      store.history.value++;
      await tester.pump();
      Iterable<String> ids() => tester
          .widget<VideoFeedPage>(find.byType(VideoFeedPage))
          .videos
          .map((v) => v.id);
      await tap(find.byTooltip('More'));
      await tap(find.text('Sort'));
      await tap(find.text('Name'));
      expect(ids(), ['1', '3']);
      await tap(find.byTooltip('More'));
      await tap(find.text('Sort'));
      await tap(find.text('Watch order'));
      expect(ids(), ['3', '1']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<VideoGridTile>(tiles.first).asset.id, '1');
    },
  );

  testWidgets(
    'selection exits on last deselection, clear, Back and renaming out of search',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final videos = [
        for (final id in ['1', '2'])
          _FakeVideoAsset(
            id: id,
            title: 'trip$id.mp4',
            createDateSecond: 1,
            bytes: 1,
          ),
      ];
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) {
                update = setState;
                return HomePage(
                  videos: videos,
                  likesStore: LikesStore(),
                  sortOrder: VideoSortOrder.date,
                  onSelectSortOrder: (_, _, _) async {},
                  onRenameVideo: (video, name) async {
                    update(
                      () => videos[0] = _FakeVideoAsset(
                        id: video.id,
                        title: '$name.mp4',
                        createDateSecond: 1,
                        bytes: 1,
                      ),
                    );
                    return true;
                  },
                );
              },
            ),
          ),
        ),
      );
      final tiles = find.byType(VideoGridTile);
      Future<void> select() async {
        await tester.longPress(tiles.first);
        await tester.pumpAndSettle();
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.byTooltip('Info'), findsOneWidget);
        expect(find.byTooltip('Remove from collection'), findsNothing);
        expect(find.byTooltip('Unlike selected'), findsNothing);
      }

      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await select();
      await tap(tiles.first);
      expect(find.byTooltip('Close selection'), findsNothing);
      await select();
      await tap(find.byTooltip('Select all'));
      await tap(find.byTooltip('Clear selection'));
      expect(find.byTooltip('Close selection'), findsNothing);
      await select();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close selection'), findsNothing);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'trip');

      await tester.pump(const Duration(milliseconds: 250));
      await select();
      await tap(find.byTooltip('Info'));
      await tap(find.text('Rename'));
      await tester.enterText(find.byType(TextField), 'beach');
      await tap(find.text('Save'));
      expect(videos.first.title, 'beach.mp4');
      expect(find.byTooltip('Close selection'), findsNothing);
      expect(tiles, findsOneWidget);
    },
  );

  test('LikesStore persists liked video IDs offline', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final store = LikesStore();
    await store.load();
    expect(store.count, 0);

    await store.toggleLike('video_1');
    expect(store.isLiked('video_1'), isTrue);
    expect(store.count, 1);

    // Reload into a fresh instance to verify SharedPreferences persistence
    final reloaded = LikesStore();
    await reloaded.load();
    expect(reloaded.isLiked('video_1'), isTrue);

    await reloaded.toggleLike('video_1');
    expect(reloaded.isLiked('video_1'), isFalse);
    expect(reloaded.count, 0);

    await reloaded.like('video_2');
    expect(reloaded.isLiked('video_2'), isTrue);
    await reloaded.remove('video_2');
    expect(reloaded.isLiked('video_2'), isFalse);
  });

  testWidgets('PermissionGatePage shows offline video access prompt', (
    WidgetTester tester,
  ) async {
    var requested = false;

    await tester.pumpWidget(
      MaterialApp(
        home: PermissionGatePage(
          isPermanentlyDenied: false,
          onRequestPermission: () => requested = true,
          onOpenSettings: () {},
        ),
      ),
    );

    expect(find.text('Let Reel gallery see your videos'), findsOneWidget);
    expect(find.text('Allow Video Access'), findsOneWidget);

    await tester.tap(find.text('Allow Video Access'));
    expect(requested, isTrue);
  });

  test('SortStore persists selected VideoSortOrder offline', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final store = SortStore();
    await store.load();
    expect(store.sortOrder, VideoSortOrder.date);

    await store.setSortOrder(VideoSortOrder.random);
    expect(store.sortOrder, VideoSortOrder.random);

    final reloaded = SortStore();
    await reloaded.load();
    expect(reloaded.sortOrder, VideoSortOrder.random);

    await reloaded.setSortOrder(VideoSortOrder.size);
    final reloadedAgain = SortStore();
    await reloadedAgain.load();
    expect(reloadedAgain.sortOrder, VideoSortOrder.size);
  });

  test(
    'Feed inherits the legacy sort only once and stays independent',
    () async {
      SharedPreferences.setMockInitialValues({'video_sort_order': 'size'});
      final home = SortStore();
      final feed = SortStore(storageKey: 'feed_sort_order');
      await home.load();
      await feed.load();
      expect(feed.sortOrder, VideoSortOrder.size);
      await home.setSortOrder(VideoSortOrder.name);
      final reopened = SortStore(storageKey: 'feed_sort_order');
      await reopened.load();
      expect(reopened.sortOrder, VideoSortOrder.size);
      await reopened.setSortOrder(VideoSortOrder.random);
      await home.load();
      expect(home.sortOrder, VideoSortOrder.name);
    },
  );

  testWidgets(
    'the viewer sorts its collection and remembers that album alone',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final collections = CollectionsStore();
      final likes = LikesStore();
      await collections.load();
      await likes.load();
      final videos = [
        for (final id in ['1', '2'])
          _FakeVideoAsset(
            id: id,
            title: '$id.mp4',
            createDateSecond: int.parse(id),
            bytes: 1,
          ),
      ];
      for (final name in ['Trips', 'Other']) {
        await collections.addVideosToCollection(name, ['1', '2']);
      }
      final tiles = find.byType(VideoGridTile);
      Future<void> open(String name) async {
        await tester.pumpWidget(
          MaterialApp(
            home: AlbumVideosPage(
              key: ValueKey(name),
              title: name,
              kind: AlbumKind.collection,
              allVideos: videos,
              likesStore: likes,
              collectionsStore: collections,
              sortVideos: VideoLibraryService().sortVideos,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      String firstId() => tester.widget<VideoGridTile>(tiles.first).asset.id;
      await open('Trips');
      expect(firstId(), '2');
      await tester.tap(tiles.first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      final viewer = tester.widget<VideoFeedPage>(find.byType(VideoFeedPage));
      expect(viewer.videos.map((asset) => asset.id), ['1', '2']);
      expect(viewer.sortOrder, VideoSortOrder.name);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(firstId(), '1');
      await open('Other');
      expect(firstId(), '2');
      await open('Trips');
      expect(firstId(), '1');
    },
  );

  test(
    'VideoLibraryService.sortVideos sorts by date, name, size, and random',
    () async {
      final service = VideoLibraryService();
      final videos = <AssetEntity>[
        _FakeVideoAsset(
          id: '1',
          title: 'charlie.mp4',
          createDateSecond: 100,
          bytes: 500,
        ),
        _FakeVideoAsset(
          id: '2',
          title: 'alpha.mp4',
          createDateSecond: 300,
          bytes: 200,
        ),
        _FakeVideoAsset(
          id: '3',
          title: 'bravo.mp4',
          createDateSecond: 200,
          bytes: 900,
        ),
      ];

      final byDate = await service.sortVideos(videos, VideoSortOrder.date);
      expect(byDate.map((v) => v.id).toList(), ['2', '3', '1']);

      final oldest = await service.sortVideos(videos, VideoSortOrder.oldest);
      expect(oldest.map((v) => v.id), ['1', '3', '2']);
      final byName = await service.sortVideos(videos, VideoSortOrder.name);
      expect(byName.map((v) => v.id).toList(), ['2', '3', '1']);

      final bySize = await service.sortVideos(videos, VideoSortOrder.size);
      expect(bySize.map((v) => v.id).toList(), ['3', '1', '2']);

      final byRandom = await service.sortVideos(
        videos,
        VideoSortOrder.random,
        random: Random(42),
      );
      expect(byRandom.length, 3);
      expect(byRandom.map((v) => v.id).toSet(), {'1', '2', '3'});
    },
  );

  testWidgets('VideoFeedPage sort button opens sheet and updates sort order', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final likesStore = LikesStore();
    await likesStore.load();

    VideoSortOrder? selectedOrder;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoFeedPage(
            videos: <AssetEntity>[
              _FakeVideoAsset(
                id: '1',
                title: 'sample.mp4',
                createDateSecond: 100,
                bytes: 100,
              ),
            ],
            likesStore: likesStore,
            sortOrder: VideoSortOrder.date,
            onSelectSortOrder: (order, _) async {
              selectedOrder = order;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Filter & Sort'), findsOneWidget);
    expect(find.text('Newest to oldest'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('Random'), findsOneWidget);

    await tester.tap(find.text('Random'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(selectedOrder, VideoSortOrder.random);
  });

  testWidgets('VideoFeedPage shows title-only caption, Info sheet, and Share', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final likesStore = LikesStore();
    await likesStore.load();

    var shared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoFeedPage(
            videos: <AssetEntity>[
              _FakeVideoAsset(
                id: '1',
                title: 'my_clip.mp4',
                relativePath: 'DCIM/Camera',
                createDateSecond: 1700000000,
                duration: 65,
                bytes: 2048,
              ),
            ],
            likesStore: likesStore,
            onShareVideo: (_) async {
              shared = true;
              return true;
            },
          ),
        ),
      ),
    );

    expect(find.text('my_clip.mp4'), findsOneWidget);
    expect(find.text('DCIM/Camera'), findsNothing);
    expect(find.byTooltip('Share'), findsOneWidget);
    expect(find.byTooltip('More'), findsOneWidget);

    await tester.tap(find.byTooltip('Share'));
    await tester.pump();
    expect(shared, isTrue);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Info'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Video Info'), findsOneWidget);
    expect(find.text('DCIM/Camera'), findsOneWidget);
    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('2.0 KB'), findsOneWidget);
  });

  testWidgets('VideoFeedPage keeps overlays visible indefinitely', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final likesStore = LikesStore();
    await likesStore.load();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoFeedPage(
            videos: <AssetEntity>[
              _FakeVideoAsset(
                id: '1',
                title: 'auto_hide.mp4',
                createDateSecond: 100,
                bytes: 100,
              ),
            ],
            likesStore: likesStore,
          ),
        ),
      ),
    );

    AnimatedOpacity overlayOpacity() =>
        tester.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).first;
    expect(overlayOpacity().opacity, 1.0);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlayOpacity().opacity, 1.0);

    await tester.tap(find.byType(VideoFeedPage));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlayOpacity().opacity, 1.0);
  });

  testWidgets('HomePage long press selects one video with Info', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final likesStore = LikesStore();
    await likesStore.load();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePage(
            videos: <AssetEntity>[
              _FakeVideoAsset(
                id: '1',
                title: 'home_vid.mp4',
                createDateSecond: 100,
                bytes: 512,
              ),
            ],
            likesStore: likesStore,
            sortOrder: VideoSortOrder.date,
            onSelectSortOrder: (_, _, _) async {},
            onShareVideo: (_) async => true,
            onDeleteVideo: (_) async => true,
          ),
        ),
      ),
    );

    expect(find.text('All Videos'), findsOneWidget);
    expect(find.text('1 video on device'), findsOneWidget);

    await tester.longPress(find.text('00:00'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Info'));
    await tester.pumpAndSettle();
    expect(find.text('Video Info'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(VideoGridTile));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close selection'), findsNothing);
  });

  test(
    'CollectionsStore persists custom collections and excludes Liked',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final store = CollectionsStore();
      await store.load();
      expect(store.collectionNames, isEmpty);

      expect(await store.createCollection('Liked'), isNull);
      expect(await store.createCollection('liked'), isNull);
      expect(await store.createCollection('  '), isNull);

      final created = await store.createCollection('Funny Clips');
      expect(created, 'Funny Clips');
      await store.addVideoToCollection('Funny Clips', 'video_1');
      expect(store.isSavedInAnyCollection('video_1'), isTrue);
      expect(store.videoIdsFor('Funny Clips'), ['video_1']);

      final reloaded = CollectionsStore();
      await reloaded.load();
      expect(reloaded.collectionNames, ['Funny Clips']);
      expect(reloaded.isVideoInCollection('Funny Clips', 'video_1'), isTrue);
    },
  );

  testWidgets('Tapping pause icon on VideoFeedItem triggers resume/toggle', (
    WidgetTester tester,
  ) async {
    var toggled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoFeedItem(
            asset: _FakeVideoAsset(
              id: '1',
              title: 'paused.mp4',
              createDateSecond: 100,
              bytes: 100,
            ),
            controller: null,
            isLiked: false,
            isSaved: false,
            isPaused: true,
            hideOverlays: false,
            onTogglePlayPause: () => toggled = true,
            onToggleFullscreen: () {},
            onToggleLike: () {},
            onDoubleTapLike: () {},
          ),
        ),
      ),
    );

    await tester.tap(
      find.byIcon(Icons.play_arrow_rounded),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(toggled, isTrue);
  });

  testWidgets(
    'VideoFeedPage has top-left Sound, Save sheet, and SavedLibraryPage has Liked album with sort',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final likesStore = LikesStore();
      await likesStore.load();
      await likesStore.like('1');

      final collectionsStore = CollectionsStore();
      await collectionsStore.load();
      await collectionsStore.createCollection('Favorites');

      final videos = <AssetEntity>[
        _FakeVideoAsset(
          id: '1',
          title: 'clip1.mp4',
          createDateSecond: 200,
          bytes: 500,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: videos,
              likesStore: likesStore,
              collectionsStore: collectionsStore,
            ),
          ),
        ),
      );

      // Sound icon is top-left (left < 100, top < 100)
      final soundPos = tester.getTopLeft(find.byIcon(Icons.volume_up_rounded));
      expect(soundPos.dx, lessThan(100));
      expect(soundPos.dy, lessThan(100));

      // Save icon opens collection picker excluding "Liked"
      await tester.tap(find.byTooltip('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Save to Collection'), findsOneWidget);
      expect(find.text('New Collection'), findsOneWidget);
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('Liked'), findsNothing);
      await tester.tap(find.text('Favorites'));
      await tester.pump();
      expect(collectionsStore.isVideoInCollection('Favorites', '1'), isTrue);

      Navigator.of(tester.element(find.text('Save to Collection'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // SavedLibraryPage shows Liked album + Favorites, and Liked album has Sort
      final service = VideoLibraryService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SavedLibraryPage(
              allVideos: videos,
              likesStore: likesStore,
              collectionsStore: collectionsStore,
              sortVideos: service.sortVideos,
            ),
          ),
        ),
      );

      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('100% Offline • Albums & Collections'), findsNothing);
      expect(find.text('Liked Videos'), findsAtLeastNWidgets(1));
      expect(find.text('Favorites'), findsOneWidget);

      await tester.tap(find.text('Liked Videos').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byTooltip('Filter & Sort'), findsOneWidget);
    },
  );

  testWidgets(
    'Creating a new collection via Save sheet succeeds without controller error',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final likesStore = LikesStore();
      await likesStore.load();

      final collectionsStore = CollectionsStore();
      await collectionsStore.load();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: <AssetEntity>[
                _FakeVideoAsset(
                  id: 'vid_1',
                  title: 'clip.mp4',
                  createDateSecond: 100,
                  bytes: 200,
                ),
              ],
              likesStore: likesStore,
              collectionsStore: collectionsStore,
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('New Collection'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField), 'Travel');
      await tester.tap(find.text('Create & Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(collectionsStore.collectionNames, ['Travel']);
      expect(collectionsStore.isVideoInCollection('Travel', 'vid_1'), isTrue);
      expect(find.text('Save to Collection'), findsNothing);
    },
  );

  testWidgets('an open album feed reflects the renamed video', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final likes = LikesStore();
    await likes.load();
    await likes.like('clip');
    final collections = CollectionsStore();

    Future<void> show(String title) async {
      await tester.pumpWidget(
        MaterialApp(
          home: AlbumVideosPage(
            title: 'Liked',
            kind: AlbumKind.likedVideos,
            allVideos: [
              _FakeVideoAsset(
                id: 'clip',
                title: title,
                createDateSecond: 100,
                bytes: 200,
              ),
            ],
            likesStore: likes,
            collectionsStore: collections,
            sortVideos: (videos, _) async => videos,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show('original.mp4');
    await tester.tap(find.byType(VideoGridTile));
    await tester.pumpAndSettle();
    expect(find.text('original.mp4'), findsOneWidget);
    await show('رحلة القاهرة.mp4');
    expect(find.text('رحلة القاهرة.mp4'), findsOneWidget);
    expect(find.text('original.mp4'), findsNothing);
  });

  testWidgets(
    'Rename sends Arabic text with the original extension to Android',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final likesStore = LikesStore();
      await likesStore.load();

      const channel = MethodChannel(
        'com.example.tiktok_video_gallery/media_actions',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      String? renamedValue;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'renameVideo');
        renamedValue = (call.arguments as Map)['newName'] as String;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: <AssetEntity>[
                _FakeVideoAsset(
                  id: 'vid_1',
                  title: 'old_name.mp4',
                  createDateSecond: 100,
                  bytes: 200,
                ),
              ],
              likesStore: likesStore,
              onRenameVideo: VideoLibraryService().renameVideo,
            ),
          ),
        ),
      );

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Info'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Rename'), findsOneWidget);
      await tester.tap(find.text('Rename'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final field = find.byType(TextField);
      await tester.enterText(field, 'رحلة.القاهرة ١');
      await tester.pump();
      expect(tester.widget<TextField>(field).textDirection, TextDirection.rtl);
      await tester.tap(find.text('Save').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(renamedValue, 'رحلة.القاهرة ١.mp4');
    },
  );

  testWidgets('HomePage searches by name and filters by date', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final likesStore = LikesStore();
    await likesStore.load();

    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final oldSeconds =
        DateTime.now()
            .subtract(const Duration(days: 40))
            .millisecondsSinceEpoch ~/
        1000;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePage(
            videos: <AssetEntity>[
              _FakeVideoAsset(
                id: '1',
                title: 'beach_trip.mp4',
                createDateSecond: nowSeconds,
                bytes: 100,
              ),
              _FakeVideoAsset(
                id: '2',
                title: 'birthday_party.mp4',
                createDateSecond: oldSeconds,
                bytes: 100,
              ),
            ],
            likesStore: likesStore,
            sortOrder: VideoSortOrder.date,
            onSelectSortOrder: (_, _, _) async {},
          ),
        ),
      ),
    );

    expect(find.text('2 videos on device'), findsOneWidget);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'party');

    await tester.pump(const Duration(milliseconds: 120));
    await tester.enterText(find.byType(TextField), 'beach');
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('2 videos on device'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('1 of 2 videos'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nonexistent');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('No matching videos'), findsOneWidget);

    await tester.tap(find.text('Clear Filters'));
    await tester.pump();
    expect(find.text('2 videos on device'), findsOneWidget);

    await tester.tap(find.byTooltip('Filter & Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filter by date'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Today'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('1 of 2 videos'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets(
    'VideoFeedPage does not hide overlays while pointer is held/moving',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final likesStore = LikesStore();
      await likesStore.load();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: <AssetEntity>[
                _FakeVideoAsset(
                  id: '1',
                  title: 'scrub_hold.mp4',
                  createDateSecond: 100,
                  bytes: 100,
                ),
              ],
              likesStore: likesStore,
            ),
          ),
        ),
      );

      AnimatedOpacity overlayOpacity() => tester
          .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
          .first;
      expect(overlayOpacity().opacity, 1.0);

      final gesture = await tester.startGesture(const Offset(100, 500));
      await tester.pump(const Duration(seconds: 3));
      await gesture.moveBy(const Offset(50, 0));
      await tester.pump(const Duration(seconds: 3));

      // Still touching/moving after 6 seconds total -> overlays remain visible
      expect(overlayOpacity().opacity, 1.0);

      // Release pointer, then wait through another idle period.
      await gesture.up();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(overlayOpacity().opacity, 1.0);
    },
  );
  testWidgets(
    'multi-select saves, shares, cancels and handles partial deletion',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final collections = CollectionsStore();
      await collections.load();
      await collections.addVideoToCollection('Trips', '1');
      final videos = [
        for (final id in ['1', '2', '3'])
          _FakeVideoAsset(
            id: id,
            title: '$id.mp4',
            createDateSecond: 1,
            bytes: 1,
          ),
      ];
      final likes = LikesStore();
      final shared = <String>{};
      final deleted = <String>{};
      late StateSetter update;
      final batch = BatchActions(
        share: (ids) async {
          shared.addAll(ids);
          return true;
        },
        delete: (ids) async {
          deleted.addAll(ids);
          update(() => videos.removeWhere((video) => video.id == '1'));
          return {'1'};
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return HomePage(
                  videos: videos,
                  likesStore: likes,
                  collectionsStore: collections,
                  sortOrder: VideoSortOrder.date,
                  onSelectSortOrder: (_, _, _) async {},
                  batch: batch,
                );
              },
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.longPress(find.byType(VideoGridTile).first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Info'), findsOneWidget);
      await tap(find.byType(VideoGridTile).at(1));
      expect(find.text('2 selected'), findsOneWidget);
      expect(find.byTooltip('Info'), findsNothing);
      await tap(find.byTooltip('Add to collection'));
      await tap(find.text('Trips'));
      expect(collections.videoIdsFor('Trips'), ['1', '2']);
      await tester.longPress(find.byType(VideoGridTile).first);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Select all'));
      await tap(find.byTooltip('Share selected'));
      expect(shared, {'1', '2', '3'});
      await tester.longPress(find.byType(VideoGridTile).first);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Select all'));
      await tap(find.byTooltip('Delete from device'));
      await tap(find.text('Cancel'));
      expect(deleted, isEmpty);
      expect(find.text('3 selected'), findsOneWidget);
      await tap(find.byTooltip('Delete from device'));
      await tap(find.widgetWithText(TextButton, 'Delete').last);
      expect(deleted, {'1', '2', '3'});
      expect(find.text('2 selected'), findsOneWidget);
      await tap(find.byTooltip('Close selection'));
      expect(find.byTooltip('Select videos'), findsNothing);
    },
  );

  testWidgets('collection menu supports pin, unpin and cancelling deletion', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = CollectionsStore();
    await store.load();
    await store.createCollection('First');
    await store.createCollection('Second');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SavedLibraryPage(
            allVideos: const [],
            likesStore: LikesStore(),
            collectionsStore: store,
            sortVideos: VideoLibraryService().sortVideos,
          ),
        ),
      ),
    );
    final target = find.byKey(const ValueKey('Second'));
    for (final label in ['Pin collection', 'Unpin collection']) {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.longPress(target);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      if (label == 'Pin collection') {
        expect(store.collectionNames, ['Second', 'First']);
      }
    }
    expect(store.collectionNames, ['First', 'Second']);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.longPress(target);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete collection'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Collection?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.collectionNames, ['First', 'Second']);
  });
  testWidgets('settings applies speed, custom seeking and folder exclusions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlaybackStore();
    await store.loadPreferences();
    final catalog = ValueNotifier<List<AssetEntity>>([
      for (final path in ['DCIM/Camera/', 'Download/'])
        _FakeVideoAsset(
          id: path,
          title: 'a.mp4',
          createDateSecond: 1,
          bytes: 1,
          relativePath: path,
        ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(store: store, catalog: catalog),
      ),
    );
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pumpAndSettle();
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('Playback');
    await tap('Playback speed');
    for (final label in ['0.5×', '1×', '1.5×', '2×', '3×']) {
      expect(find.text(label), findsWidgets);
    }
    await tap('3×');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap('Gestures');
    for (final seconds in [5, 10]) {
      await tap('Seek duration');
      await tap('$seconds seconds');
      expect(store.seekSeconds, seconds);
    }
    await tap('Seek duration');
    await tap('Custom duration');
    for (final invalid in ['0', '-5', '1.5', '']) {
      await tester.enterText(find.byType(TextFormField), invalid);
      await tap('Save');
      expect(find.text('Enter a positive whole number'), findsOneWidget);
      expect(store.seekSeconds, 10);
    }
    await tester.enterText(find.byType(TextFormField), '17');
    await tap('Save');
    expect(store.seekSeconds, 17);
    expect(find.text('17 sec'), findsOneWidget);
    expect(find.textContaining('left edge to rewind'), findsOneWidget);
    await tap('Double-tap seeking');
    expect(
      find.text('Double-tap anywhere on a video to like it.'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap('Library & Privacy');
    await tap('Hidden folders');
    await tap('DCIM/Camera');
    await tap('Apply');
    expect(store.speed, 3);
    expect(store.edgeSeek, isFalse);
    expect(store.visibleVideos(catalog.value).single.id, 'Download/');
    expect(catalog.value.length, 2);
    expect(find.widgetWithText(ListTile, '1'), findsOneWidget);
  });
  testWidgets(
    'Home resumes the latest video and history shows accessible videos in watch order',
    (tester) async {
      final store = _RecentPlayback();
      final videos = [
        for (final id in ['1', '2', '3'])
          _FakeVideoAsset(
            id: id,
            title: 'clip$id.mp4',
            createDateSecond: 1,
            bytes: 1,
          ),
      ];
      final likes = LikesStore();
      final collections = CollectionsStore();
      final batch = BatchActions(
        share: (_) async => true,
        delete: (_) async => {},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomePage(
              videos: videos,
              likesStore: likes,
              playback: store,
              batch: batch,
              collectionsStore: collections,
              sortOrder: VideoSortOrder.date,
              onSelectSortOrder: (_, _, _) async {},
            ),
          ),
        ),
      );
      expect(find.text('clip3.mp4 · 1:35'), findsOneWidget);
      await tester.tap(find.text('Continue watching'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.widget<VideoFeedPage>(find.byType(VideoFeedPage)).initialIndex,
        2,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pump();
      expect(find.text('Continue watching'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: AlbumVideosPage(
            title: 'Watch history',
            kind: AlbumKind.history,
            allVideos: videos,
            playback: store,
            batch: batch,
            collectionsStore: collections,
            likesStore: likes,
            sortVideos: VideoLibraryService().sortVideos,
          ),
        ),
      );
      expect(
        tester
            .widgetList<VideoGridTile>(find.byType(VideoGridTile))
            .map((tile) => tile.asset.id),
        ['3', '1'],
      );
      await tester.longPress(find.byType(VideoGridTile).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select all'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.byTooltip('Close selection'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('No watch history yet'), findsOneWidget);
      expect(videos.length, 3);
    },
  );
  testWidgets(
    'bulk removal and unlike leave files and other memberships intact',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final collections = CollectionsStore();
      final likes = LikesStore();
      await collections.load();
      await likes.load();
      final videos = [
        for (final id in ['1', '2'])
          _FakeVideoAsset(
            id: id,
            title: '$id.mp4',
            createDateSecond: 1,
            bytes: 1,
          ),
      ];
      for (final video in videos) {
        await likes.like(video.id);
        await collections.addVideoToCollection('Trips', video.id);
        await collections.addVideoToCollection('Other', video.id);
      }
      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      for (final liked in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: AlbumVideosPage(
              key: ValueKey(liked),
              title: liked ? 'Liked' : 'Trips',
              kind: liked ? AlbumKind.likedVideos : AlbumKind.collection,
              allVideos: videos,
              likesStore: likes,
              collectionsStore: collections,
              sortVideos: VideoLibraryService().sortVideos,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tiles = find.byType(VideoGridTile);
        expect(tiles, findsNWidgets(2));
        await tester.longPress(tiles.first);
        await tester.pumpAndSettle();
        await tap(find.byTooltip('Select all'));
        await tap(
          find.byTooltip(liked ? 'Unlike selected' : 'Remove from collection'),
        );
        await tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(liked ? 'Unlike' : 'Remove'),
          ),
        );
        expect(tiles, findsNothing);
        expect(likes.count, liked ? 0 : 2);
        expect(collections.videoIdsFor('Trips'), isEmpty);
        expect(collections.videoIdsFor('Other'), ['1', '2']);
        expect(videos.length, 2);
      }
    },
  );
}

class _RecentPlayback extends PlaybackStore {
  @override
  final List<String> recent = ['3', 'missing', '1'];
  @override
  String? get latest => recent.isEmpty ? null : recent.first;
  @override
  Duration position(String id) => const Duration(seconds: 95);
  @override
  Future<void> clearHistory() async {
    recent.clear();
    history.value++;
  }
}

class _FakeVideoAsset extends AssetEntity {
  _FakeVideoAsset({
    required super.id,
    required super.title,
    required super.createDateSecond,
    required this.bytes,
    super.relativePath,
    super.duration = 0,
  }) : super(typeInt: 2, width: 1080, height: 1920);

  final int bytes;

  @override
  Future<int> get fileSize async => bytes;

  @override
  Future<File?> get file async => null;

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 95,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) async => null;
}
