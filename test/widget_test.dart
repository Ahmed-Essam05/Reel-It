import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiktok_video_gallery/pages/home_page.dart';
import 'package:tiktok_video_gallery/pages/permission_gate_page.dart';
import 'package:tiktok_video_gallery/pages/saved_library_page.dart';
import 'package:tiktok_video_gallery/pages/video_feed_page.dart';
import 'package:tiktok_video_gallery/services/collections_store.dart';
import 'package:tiktok_video_gallery/services/likes_store.dart';
import 'package:tiktok_video_gallery/services/sort_store.dart';
import 'package:tiktok_video_gallery/services/video_library_service.dart';
import 'package:tiktok_video_gallery/widgets/video_feed_item.dart';

void main() {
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

    expect(find.text('Let Reel It see your videos'), findsOneWidget);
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

  test('VideoLibraryService.sortVideos sorts by date, name, size, and random', () async {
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
  });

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
            onSelectSortOrder: (order) async {
              selectedOrder = order;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.sort_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Sort Feed By'), findsOneWidget);
    expect(find.text('Date'), findsOneWidget);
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
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Info'), findsOneWidget);

    await tester.tap(find.text('Share'));
    await tester.pump();
    expect(shared, isTrue);

    await tester.tap(find.text('Info'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Video Info'), findsOneWidget);
    expect(find.text('DCIM/Camera'), findsOneWidget);
    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('2.0 KB'), findsOneWidget);
  });

  testWidgets('VideoFeedPage hides overlays after inactivity and restores on tap', (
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
            inactivityHideDuration: const Duration(seconds: 5),
          ),
        ),
      ),
    );

    AnimatedOpacity overlayOpacity() => tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .first;
    expect(overlayOpacity().opacity, 1.0);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlayOpacity().opacity, 0.0);

    await tester.tap(find.byType(VideoFeedPage));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlayOpacity().opacity, 1.0);
  });

  testWidgets('HomePage shows videos and long-press action menu', (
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
            onSelectSortOrder: (_) async {},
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

    expect(find.text('Info'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Like'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  test('CollectionsStore persists custom collections and excludes Liked', () async {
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
  });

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
            onRevealOverlays: () {},
            onToggleLike: () {},
            onDoubleTapLike: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.play_arrow_rounded), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 350));
    expect(toggled, isTrue);
  });

  testWidgets('VideoFeedPage has top-left Sound, Save sheet, and SavedLibraryPage has Liked album with sort', (
    WidgetTester tester,
  ) async {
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
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Save to Collection'), findsOneWidget);
    expect(find.text('New Collection'), findsOneWidget);
    expect(find.text('Favorites'), findsOneWidget);
    expect(find.text('Liked'), findsOneWidget); // Only the feed's Like button, not in collection list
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
    expect(find.text('1 collection'), findsOneWidget);
    expect(find.text('100% Offline • Albums & Collections'), findsNothing);
    expect(find.text('Liked'), findsAtLeastNWidgets(1));
    expect(find.text('Favorites'), findsOneWidget);

    await tester.tap(find.text('Liked').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(ActionChip), findsOneWidget);
  });

  testWidgets('Creating a new collection via Save sheet succeeds without controller error', (
    WidgetTester tester,
  ) async {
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

    await tester.tap(find.text('Save'));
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
  });

  testWidgets('Video Info sheet Rename option invokes onRenameVideo', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final likesStore = LikesStore();
    await likesStore.load();

    String? renamedValue;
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
            onRenameVideo: (asset, newName) async {
              renamedValue = newName;
              return true;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Info'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Rename'), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.enterText(find.byType(TextField), 'new_name');
    await tester.tap(find.text('Save').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(renamedValue, 'new_name');
  });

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
            onSelectSortOrder: (_) async {},
          ),
        ),
      ),
    );

    expect(find.text('2 videos on device'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'beach');
    await tester.pump();
    expect(find.text('1 of 2 videos'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nonexistent');
    await tester.pump();
    expect(find.text('No matching videos'), findsOneWidget);

    await tester.tap(find.text('Clear Filters'));
    await tester.pump();
    expect(find.text('2 videos on device'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.date_range_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Today'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('1 of 2 videos'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('VideoFeedPage does not hide overlays while pointer is held/moving', (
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
                title: 'scrub_hold.mp4',
                createDateSecond: 100,
                bytes: 100,
              ),
            ],
            likesStore: likesStore,
            inactivityHideDuration: const Duration(seconds: 5),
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

    // Release pointer, then wait 5 seconds of true idleness -> overlays hide
    await gesture.up();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(overlayOpacity().opacity, 0.0);
  });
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
