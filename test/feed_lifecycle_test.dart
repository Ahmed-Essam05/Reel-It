import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiktok_video_gallery/pages/video_feed_page.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/likes_store.dart';
import 'package:tiktok_video_gallery/services/comments_store.dart';
import 'package:tiktok_video_gallery/services/media.dart';
import 'package:tiktok_video_gallery/services/playback_store.dart';
import 'package:tiktok_video_gallery/services/sort_store.dart';
import 'package:tiktok_video_gallery/widgets/video_feed_item.dart';
import 'package:tiktok_video_gallery/widgets/photo_view.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _Video extends AssetEntity {
  _Video(String id, String title)
    : super(id: id, title: title, typeInt: 2, width: 320, height: 240);

  @override
  Future<File?> get file async => File('/$id.mp4');
}

class _Players extends VideoPlayerPlatform {
  final created = <String>[];
  final released = <int>[];
  final events = <StreamController<VideoEvent>>[];
  final seeks = <Duration>[];
  final rates = <double>[];

  @override
  Future<void> init() async {}
  @override
  Future<int> createWithOptions(VideoCreationOptions options) async {
    created.add(options.dataSource.uri!);
    events.add(StreamController<VideoEvent>.broadcast());
    return events.length - 1;
  }

  void ready(int id) {
    events[id].add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        size: const Size(320, 240),
        duration: const Duration(minutes: 1),
      ),
    );
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events[playerId].stream;
  @override
  Future<void> dispose(int playerId) async {
    released.add(playerId);
    await events[playerId].close();
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async =>
      rates.add(speed);
  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      seeks.add(position);
  @override
  Future<Duration> getPosition(int playerId) async =>
      const Duration(seconds: 3);
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

class _Notes extends ChangeNotifier implements CommentsStore {
  _Notes([this.expectedKey = '41']);
  final String expectedKey;
  final rows = <int, Map<String, Object?>>{};
  bool fail = false;
  @override
  Future<void> load() async {}
  @override
  int count(String video) => rows.length;
  @override
  Future<List<MediaComment>> thread(String video) async =>
      rows.values.map(MediaComment.fromRow).toList();
  @override
  Future<int> save(String video, String text, {int? id, int? position}) async {
    if (fail) throw StateError('Write failed');
    expect(video, expectedKey);
    final key = id ?? rows.length + 1;
    rows[key] = {
      'id': key,
      'body': text,
      'created': DateTime.now().millisecondsSinceEpoch,
      'position': position,
      'pinned': 0,
      'edited': id,
    };
    notifyListeners();
    return key;
  }

  @override
  Future<void> pin(String video, int id, bool pinned) async {
    rows[id]!['pinned'] = pinned ? 1 : 0;
  }

  @override
  Future<void> delete(String video, int id) async {
    rows.remove(id);
    notifyListeners();
  }
}

void main() {
  testWidgets('photo comments pause slideshows and omit timestamp actions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'include_photos': true,
      'slideshow': true,
      'slide_seconds': 2,
    });
    final photos = PhotoSettings();
    await photos.load();
    final store = _Notes('p:41');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      CatalogSource.channel,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommentsScope(
            notifier: store,
            child: VideoFeedPage(
              videos: [
                for (final id in ['41', '42'])
                  AssetEntity(id: id, typeInt: 1, width: 300, height: 400),
              ],
              mode: MediaMode.photos,
              photos: photos,
              likesStore: LikesStore(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final page = tester.widget<PageView>(find.byType(PageView)).controller!;
    tester
        .widget<VideoFeedItem>(find.byKey(const ValueKey('p:41')))
        .onPhotoReady!();
    await tester.pump();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Add the first comment'));
    expect(find.text('Leave a private note on this photo.'), findsOneWidget);
    expect(find.byTooltip('Attach timestamp'), findsNothing);
    expect(
      tester
          .widget<PhotoView>(find.byType(PhotoView).hitTestable().first)
          .asset
          .mediaKey,
      'p:41',
    );
    await tester.pump(const Duration(seconds: 5));
    expect(page.page, 0);
    await tester.enterText(find.byType(TextField), 'Photo note');
    await tester.pump();
    await tap(find.byTooltip('Send'));
    expect(store.rows.values.single['position'], isNull);
    await tester.longPress(find.text('Photo note'));
    await tester.pumpAndSettle();
    expect(find.text('Jump to timestamp'), findsNothing);
    await tap(find.text('Pin'));
    expect(find.text('Pinned'), findsOneWidget);
    await tap(find.byTooltip('Close comments'));
    await tap(find.byTooltip('Comments, 1 comment'));
    expect(find.text('Photo note'), findsOneWidget);
    await tap(find.byTooltip('Close comments'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(page.page, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'private notes keep timestamps and playback state across menu actions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      final store = _Notes();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CommentsScope(
              notifier: store,
              child: VideoFeedPage(
                videos: [_Video('41', 'clip')],
                likesStore: LikesStore(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pumpAndSettle();
      final controller = tester
          .widget<VideoFeedItem>(find.byType(VideoFeedItem))
          .controller!;
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Future<void> menu(String text, String label) async {
        await tester.longPress(find.text(text));
        await tester.pumpAndSettle();
        await tap(find.text(label));
      }

      await tap(find.byTooltip('Add the first comment'));
      expect(controller.value.isPlaying, isTrue);
      expect(find.text('No comments yet'), findsOneWidget);
      await tap(find.byTooltip('Close comments'));
      await tester.tap(find.byType(VideoFeedItem));
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.value.isPlaying, isFalse);
      await controller.seekTo(const Duration(seconds: 34));
      await tap(find.byTooltip('Add the first comment'));
      await tap(find.byTooltip('Attach timestamp'));
      await controller.seekTo(const Duration(seconds: 42));
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextField), 'مرحبا 💬');
      await tester.pump();
      store.fail = true;
      await tap(find.byTooltip('Send'));
      expect(find.text('مرحبا 💬'), findsOneWidget);
      store.fail = false;
      await tap(find.textContaining('Retry'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('1 comment'), findsOneWidget);
      await tap(find.text('00:34'));
      expect(players.seeks.last, const Duration(seconds: 34));
      expect(controller.value.isPlaying, isFalse);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await menu('مرحبا 💬', 'Copy text');
      expect(copied, 'مرحبا 💬');
      await menu('مرحبا 💬', 'Pin');
      expect(find.text('Pinned'), findsOneWidget);
      await menu('مرحبا 💬', 'Unpin');
      await menu('مرحبا 💬', 'Edit');
      await tap(find.byTooltip('Remove timestamp'));
      await tester.enterText(find.byType(TextField), 'Edited note');
      await tester.pump();
      await tap(find.byTooltip('Save changes'));
      expect(find.text('00:34'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Comments, 1 comment'));
      await menu('Edited note', 'Delete');
      await tap(find.text('Cancel'));
      await menu('Edited note', 'Delete');
      await tap(find.text('Delete'));
      expect(find.text('0 comments'), findsOneWidget);
      await tester.drag(find.text('0 comments'), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(
        find.byTooltip('Add the first comment').hitTestable(),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'photo video photo shares fullscreen, pauses the outgoing player and isolates likes',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      SharedPreferences.setMockInitialValues({
        'include_photos': true,
        'slideshow': true,
      });
      final settings = PhotoSettings();
      await settings.load();
      final likes = LikesStore();
      final visibility = <bool>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        CatalogSource.channel,
        (call) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      AssetEntity photo(String id) => AssetEntity(
        id: id,
        typeInt: 1,
        title: '$id.jpg',
        width: 5000,
        height: 3000,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [photo('41'), _Video('41', 'clip'), photo('42')],
              photos: settings,
              mode: MediaMode.all,
              likesStore: likes,
              onOverlaysVisibilityChanged: visibility.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      VideoFeedItem tile(String key) =>
          tester.widget<VideoFeedItem>(find.byKey(ValueKey(key)));
      expect(players.created, isEmpty);
      expect(find.text('Photo unavailable. Retry'), findsOneWidget);
      tile('p:41').onPhotoReady!();
      await tester.pump();
      players.ready(0);
      await tester.pump();
      await tester.tapAt(const Offset(150, 240));
      await tester.pump(const Duration(milliseconds: 400));
      expect(visibility, [true]);
      await tester.pump(const Duration(seconds: 6));
      expect(tile('p:41').hideOverlays, isTrue);
      await tester.fling(find.byType(PageView), const Offset(0, -480), 1200);
      await tester.pumpAndSettle();
      final clip = tile('41');
      expect(clip.hideOverlays, isTrue);
      expect(clip.controller!.value.isPlaying, isTrue);
      await tester.fling(find.byType(PageView), const Offset(0, -480), 1200);
      await tester.pumpAndSettle();
      expect(clip.controller!.value.isPlaying, isFalse);
      expect(players.created, hasLength(1));
      expect(tile('p:42').hideOverlays, isTrue);
      await tester.tapAt(const Offset(85, 250));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(85, 250));
      await tester.pump(const Duration(milliseconds: 600));
      expect(likes.likedIds, {'p:42'});
      expect(visibility, [true]);
      await tester.tapAt(const Offset(150, 240));
      await tester.pump(const Duration(milliseconds: 400));
      expect(visibility, [true, false]);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'photo-only slideshow waits for ready, pauses under touch and zoom and stops at end',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'include_photos': true,
        'slideshow': true,
        'slide_seconds': 2,
      });
      final settings = PhotoSettings();
      await settings.load();
      final screen = <bool>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'setKeepScreenOn') {
          screen.add(call.arguments as bool);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [
                for (final i in [1, 2])
                  AssetEntity(id: '$i', typeInt: 1, width: 100, height: 200),
              ],
              mode: MediaMode.photos,
              photos: settings,
              likesStore: LikesStore(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      final first = tester.widget<VideoFeedItem>(
        find.byKey(const ValueKey('p:1')),
      );
      expect(screen, isEmpty);
      first.onPhotoReady!();
      await tester.pump();
      expect(screen.last, isTrue);
      first.onZoomChanged!(true);
      await tester.pump(const Duration(seconds: 3));
      expect(screen.last, isFalse);
      first.onZoomChanged!(false);
      final touch = await tester.startGesture(const Offset(70, 320));
      await tester.pump(const Duration(milliseconds: 250));
      expect(screen.last, isFalse);
      await touch.up();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey('p:1')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final last = tester.widget<VideoFeedItem>(
        find.byKey(const ValueKey('p:2')),
      );
      last.onPhotoReady!();
      await tester.pump(const Duration(seconds: 4));
      expect(screen.last, isFalse);
      expect(last.hideOverlays, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );
  group('player recovery', () {
    late _Players players;
    late _MemoryPlayback store;
    final item = find.byType(VideoFeedItem);
    setUp(() {
      final previous = VideoPlayerPlatform.instance;
      players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      store = _MemoryPlayback();
    });

    Future<void> open(
      WidgetTester tester, {
      Future<bool> Function(AssetEntity)? onDelete,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [_Video('1', 'clip')],
              playback: store,
              likesStore: LikesStore(),
              onDeleteVideo: onDelete,
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pump();
    }

    for (final paused in [false, true]) {
      testWidgets(
        'canceling Android deletion preserves paused=$paused on the replacement player',
        (tester) async {
          final result = Completer<bool>();
          await open(tester, onDelete: (_) => result.future);
          if (paused) {
            await tester.tap(item);
            await tester.pump(const Duration(milliseconds: 400));
          }
          await tester.tap(find.byTooltip('More'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Delete'));

          await tester.pumpAndSettle();
          await tester.tap(find.text('Delete').last);
          await tester.pumpAndSettle();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
          expect(players.released, [0]);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pump();
          players.ready(1);
          await tester.pump();
          final replacement = tester.widget<VideoFeedItem>(item).controller!;
          expect(replacement.value.isPlaying, isFalse);
          result.complete(false);
          await tester.pump();
          expect(replacement.value.isPlaying, !paused);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }

    testWidgets(
      'decoder error keeps the checkpoint and retry resumes playback',
      (tester) async {
        await open(tester);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 5));
        const position = Duration(seconds: 3);
        expect(store.position('1'), position);
        players.events.first.addError(
          PlatformException(code: 'VideoError', message: 'decoder failed'),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 6));
        expect(store.position('1'), position);
        await tester.tap(find.text('Video unavailable. Retry'));
        await tester.pump(const Duration(milliseconds: 400));
        players.ready(1);
        await tester.pump();
        expect(players.seeks.last, position);
        expect(
          tester.widget<VideoFeedItem>(item).controller!.value.isPlaying,
          isTrue,
        );
        expect(find.textContaining('Retry'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  testWidgets(
    'every boost reaches the player and restores playing and paused state',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _MemoryPlayback();
      await store.loadPreferences();
      final players = _Players();
      final previous = VideoPlayerPlatform.instance;
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      final likes = LikesStore();
      final rates = <double, double>{0.5: 2, 1: 2, 1.5: 2, 2: 3, 3: 4};
      for (final entry in rates.entries) {
        store.speed = entry.key;
        final id = players.created.length;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VideoFeedPage(
                key: ValueKey(entry.key),
                videos: [_Video('81', 'speed')],
                playback: store,
                likesStore: likes,
              ),
            ),
          ),
        );
        await tester.pump();
        players.ready(id);
        await tester.pump();
        final item = find.byType(VideoFeedItem);
        final controller = tester.widget<VideoFeedItem>(item).controller!;
        for (final playing in [true, false]) {
          if (!playing) {
            await tester.tap(item);
            await tester.pump(const Duration(milliseconds: 400));
          }
          expect(controller.value.isPlaying, playing);
          expect(controller.value.playbackSpeed, entry.key);
          final press = await tester.startGesture(tester.getCenter(item));
          await tester.pump(const Duration(milliseconds: 600));
          expect(controller.value.isPlaying, isTrue);
          expect(players.rates.last, entry.value);
          expect(find.text('${speedLabel(entry.value)} Speed'), findsOneWidget);
          expect(find.text(speedLabel(entry.key)), findsNothing);
          await press.up();
          await tester.pump();
          expect(controller.value.isPlaying, playing);
          expect(controller.value.playbackSpeed, entry.key);
          expect(find.byTooltip('More'), findsOneWidget);
          if (playing) expect(players.rates.last, entry.key);
        }
      }
      await store.setAdaptiveBoost(false);
      await tester.pump();
      await tester.longPress(find.byType(VideoFeedItem));
      await tester.pump();
      final current = tester.widget<VideoFeedItem>(find.byType(VideoFeedItem));
      expect(current.controller!.value.isPlaying, isFalse);
      expect(current.controller!.value.playbackSpeed, 3);
      expect(current.boosting, isFalse);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'edge gestures use the chosen duration and feedback in both directions',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      SharedPreferences.setMockInitialValues({});
      final store = _MemoryPlayback();
      await store.loadPreferences();
      final likes = LikesStore();
      await likes.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [_Video('90', 'seek')],
              playback: store,
              likesStore: likes,
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pump();
      final item = find.byType(VideoFeedItem);
      final controller = tester.widget<VideoFeedItem>(item).controller!;
      await tester.tap(item);
      await tester.pump(const Duration(milliseconds: 400));
      await controller.seekTo(const Duration(seconds: 20));
      Future<void> twice(double x) async {
        final target = Offset(x, 140);
        await tester.tapAt(target);
        await tester.pump(const Duration(milliseconds: 70));
        await tester.tapAt(target);
        await tester.pump();
      }

      for (final seconds in [5, 10, 17]) {
        await store.setSeekSeconds(seconds);
        await tester.pump();
        await twice(740);
        expect(find.text('+$seconds s'), findsOneWidget);
        expect(players.seeks.last, Duration(seconds: 20 + seconds));
        await tester.pump(const Duration(milliseconds: 600));
        await twice(55);
        expect(find.text('−$seconds s'), findsOneWidget);
        expect(players.seeks.last, const Duration(seconds: 20));
        await tester.pump(const Duration(milliseconds: 600));
      }
      final seeks = players.seeks.length;
      expect(likes.count, 0);
      await twice(400);
      expect(likes.isLiked('90'), isTrue);
      await likes.remove('90');
      await store.setEdgeSeek(false);
      await tester.pump(const Duration(milliseconds: 600));
      await twice(55);
      expect(likes.isLiked('90'), isTrue);
      expect(players.seeks, hasLength(seeks));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'swiping a long feed keeps only the current and adjacent players',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      const count = 20;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [for (var i = 0; i < count; i++) _Video('$i', 'clip$i')],
              likesStore: LikesStore(),
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pump();
      players.ready(1);
      await tester.pump();
      Future<void> finishReleases() async {
        // The platform dispose call follows asynchronous stream cancellation.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      }

      for (var i = 1; i < count; i++) {
        await tester.drag(find.byType(PageView), const Offset(0, -460));
        await tester.pumpAndSettle();
        if (i + 1 < count) {
          players.ready(i + 1);
          await tester.pump();
        }
        await finishReleases();
        expect(
          players.created.length - players.released.length,
          lessThanOrEqualTo(3),
        );
        expect(
          tester
              .widget<VideoFeedItem>(find.byKey(ValueKey('$i')))
              .controller!
              .value
              .isPlaying,
          isTrue,
        );
      }
      expect(players.created, hasLength(count));
      await tester.pumpWidget(const SizedBox());
      await finishReleases();
      expect(players.released.toSet(), hasLength(count));
    },
  );

  testWidgets(
    'a pause lasts only until the next swipe and 2x temporarily plays',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      final screen = <bool>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        expect(call.method, 'setKeepScreenOn');
        screen.add(call.arguments as bool);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [_Video('1', 'first'), _Video('2', 'second')],
              likesStore: LikesStore(),
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pump();
      players.ready(1);
      await tester.pump();
      expect(screen, [true]);

      final item = find.byKey(const ValueKey('1'));
      final player = tester.widget<VideoFeedItem>(item).controller!;
      final icon = find.byIcon(Icons.play_arrow_rounded);
      await tester.tap(item);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(player.value.isPlaying, isFalse);
      expect(icon, findsOneWidget);
      expect(screen.last, isFalse);

      final press = await tester.startGesture(tester.getCenter(item));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('2× Speed'), findsOneWidget);
      expect(icon, findsNothing);
      expect(player.value.isPlaying, isTrue);
      expect(player.value.playbackSpeed, 2);
      expect(screen.last, isTrue);
      await press.up();
      await tester.pump();
      expect(icon, findsOneWidget);
      expect(player.value.isPlaying, isFalse);
      expect(player.value.playbackSpeed, 1);
      expect(screen.last, isFalse);

      await tester.drag(item, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(screen.last, isTrue);
      await tester.drag(find.byKey(const ValueKey('2')), const Offset(0, 450));
      await tester.pumpAndSettle();
      expect(player.value.isPlaying, isTrue);
      expect(icon, findsNothing);
      await tester.pump(const Duration(seconds: 11));
      expect(screen.last, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(screen.last, isFalse);
    },
  );

  testWidgets('numeric IDs use content URIs with a file fallback', (
    tester,
  ) async {
    final previous = VideoPlayerPlatform.instance;
    final players = _Players();
    VideoPlayerPlatform.instance = players;
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoFeedPage(
            videos: [_Video('42', 'clip')],
            likesStore: LikesStore(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(players.created, ['content://media/external/video/media/42']);
    players.events.first.addError(
      PlatformException(code: 'unsupported', message: 'Unsupported source'),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(players.released, [0]);
    expect(players.created.last, 'file:///42.mp4');
    players.ready(1);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('players follow the visible feed and survive metadata updates', (
    tester,
  ) async {
    final previous = VideoPlayerPlatform.instance;
    final players = _Players();
    VideoPlayerPlatform.instance = players;
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    final likes = LikesStore();
    final a = _Video('a', 'first');
    final b = _Video('b', 'next');
    Future<void> show(bool active, List<AssetEntity> videos) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: videos,
              likesStore: likes,
              isActive: active,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await show(false, [a, b]);
    expect(players.created, isEmpty);
    await show(true, [a, b]);
    expect(players.created, ['file:///a.mp4']);
    players.ready(0);
    await tester.pump();
    expect(players.created, ['file:///a.mp4', 'file:///b.mp4']);
    final current = tester
        .widget<VideoFeedItem>(find.byType(VideoFeedItem).first)
        .controller!;
    await current.seekTo(const Duration(seconds: 8));
    await show(true, [_Video('a', 'renamed'), b]);
    expect(
      tester.widget<VideoFeedItem>(find.byType(VideoFeedItem).first).controller,
      same(current),
    );
    // The neighbor is still initializing when its feed disappears.
    await show(false, [a, b]);
    await tester.pump();
    expect(
      tester.widget<VideoFeedPage>(find.byType(VideoFeedPage)).isActive,
      false,
    );
    expect(
      tester.widget<VideoFeedItem>(find.byType(VideoFeedItem).first).controller,
      isNull,
    );
    // Let the platform stream subscriptions finish their asynchronous cancellation.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 1));
    expect(players.released, unorderedEquals([0, 1]));
    await show(true, [a, b]);
    players.ready(2);
    await tester.pump();
    expect(players.seeks.last, const Duration(seconds: 8));
    players.ready(3);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
  testWidgets(
    'edge seeks clamp, middle likes, pinch blocks paging until reset',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      final store = _MemoryPlayback();
      final likes = LikesStore();
      SharedPreferences.setMockInitialValues({});
      await likes.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              likesStore: likes,
              playback: store,
              videos: [_Video('11', 'one'), _Video('12', 'two')],
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pump();
      players.ready(1);
      await tester.pump();
      final first = find.byKey(const ValueKey('11'));
      final player = tester.widget<VideoFeedItem>(first).controller!;
      expect(store.log.keys, ['11']);
      await player.pause();
      await player.seekTo(const Duration(seconds: 54));
      Future<void> twice(double x) async {
        final point = Offset(x, 150);
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 75));
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 600));
      }

      await twice(740);
      expect(players.seeks.last, const Duration(minutes: 1));
      await twice(55);
      expect(players.seeks.last, const Duration(seconds: 50));
      await player.seekTo(const Duration(seconds: 5));
      await twice(55);
      expect(players.seeks.last, Duration.zero);
      expect(likes.count, 0);
      await twice(400);
      expect(likes.isLiked('11'), isTrue);

      await player.play();
      final a = await tester.startGesture(const Offset(300, 300), pointer: 1);
      final b = await tester.startGesture(const Offset(500, 300), pointer: 2);
      await tester.pump();
      await a.moveBy(const Offset(-110, 0));
      await b.moveBy(const Offset(110, 0));
      await tester.pump();
      await a.up();
      await b.up();
      await tester.pump();
      expect(find.textContaining('Reset zoom'), findsOneWidget);
      expect(player.value.isPlaying, isTrue);
      await tester.drag(first, const Offset(0, -420));
      await tester.pumpAndSettle();
      expect(store.log.keys, ['11']);
      await tester.tap(find.textContaining('Reset zoom'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reset zoom'), findsNothing);
      await tester.drag(first, const Offset(0, -420));
      await tester.pumpAndSettle();
      expect(store.log.keys, ['11', '12']);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );

  testWidgets(
    'restores the last visible item, checkpoints, and returns to chosen speed after holding',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      final store = _MemoryPlayback()..log['22'] = const Duration(seconds: 19);
      final videos = [_Video('21', 'one'), _Video('22', 'two')];
      final likes = LikesStore();
      Future<void> show(bool active) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: VideoFeedPage(
                likesStore: likes,
                playback: store,
                videos: videos,
                isActive: active,
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await show(false);
      await show(true);
      expect(players.created.first, endsWith('/22'));
      players.ready(0);
      await tester.pump();
      players.ready(1);
      await tester.pump();
      expect(players.seeks, [const Duration(seconds: 19)]);
      final item = find.byKey(const ValueKey('22'));
      final player = tester.widget<VideoFeedItem>(item).controller!;
      expect(player.value.playbackSpeed, 1.5);
      final hold = await tester.startGesture(tester.getCenter(item));
      await tester.pump(const Duration(milliseconds: 600));
      expect(player.value.playbackSpeed, 2);
      await hold.up();
      await tester.pump();
      expect(player.value.playbackSpeed, 1.5);
      await player.seekTo(const Duration(seconds: 38));
      await show(false);
      expect(store.log, {'22': const Duration(seconds: 38)});
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'two fingers toggle persistent fullscreen without pausing, seeking or liking',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final players = _Players();
      VideoPlayerPlatform.instance = players;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      SharedPreferences.setMockInitialValues({'seek_seconds': 17});
      final store = _MemoryPlayback()..speed = 3;
      await store.loadPreferences();
      final likes = LikesStore();
      final visibility = <bool>[];
      final systemBars = <bool>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'fullscreen') systemBars.add(call.arguments as bool);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: [_Video('31', 'test'), _Video('32', 'next')],
              playback: store,
              likesStore: likes,
              onOverlaysVisibilityChanged: visibility.add,
            ),
          ),
        ),
      );
      await tester.pump();
      players.ready(0);
      await tester.pump();
      players.ready(1);
      await tester.pump();
      final first = find.byKey(const ValueKey('31'));
      final player = tester.widget<VideoFeedItem>(first).controller!;
      final hold = await tester.startGesture(tester.getCenter(first));
      await tester.pump(const Duration(milliseconds: 600));
      expect(player.value.playbackSpeed, 4);
      expect(find.text('4× Speed'), findsOneWidget);
      expect(find.text('3×'), findsNothing);
      await hold.up();
      await tester.pump();
      expect(player.value.playbackSpeed, 3);
      Future<void> twoFingers({bool pinch = false}) async {
        final a = await tester.startGesture(const Offset(260, 300), pointer: 1);
        final b = await tester.startGesture(const Offset(470, 300), pointer: 2);
        if (pinch) {
          await a.moveBy(const Offset(7, 0));
          await b.moveBy(const Offset(-7, 0));
        }
        await a.up();
        await b.up();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await twoFingers(pinch: true);
      expect(visibility, isEmpty);
      await twoFingers();
      expect(visibility, [true]);
      expect(systemBars, [true]);
      await tester.pump(const Duration(seconds: 7));
      expect(tester.widget<VideoFeedItem>(first).hideOverlays, isTrue);
      expect(find.byTooltip('Mute').hitTestable(), findsNothing);
      expect(find.byTooltip('More').hitTestable(), findsNothing);
      expect(player.value.isPlaying, isTrue);
      expect(likes.count, 0);
      expect(players.seeks, isEmpty);
      await tester.tap(first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.value.isPlaying, isFalse);
      await player.seekTo(const Duration(seconds: 5));
      await tester.tapAt(const Offset(742, 170));
      await tester.pump(const Duration(milliseconds: 70));
      await tester.tapAt(const Offset(742, 170));
      await tester.pump();
      expect(players.seeks.last, const Duration(seconds: 22));
      await tester.drag(first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<VideoFeedItem>(find.byKey(const ValueKey('32')))
            .hideOverlays,
        isTrue,
      );
      await twoFingers();
      expect(visibility, [true, false]);
      expect(systemBars, [true, false]);
      await twoFingers();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(systemBars, [true, false, true, false]);
    },
  );

  testWidgets('sorting retains current controller, position and manual pause', (
    tester,
  ) async {
    final previous = VideoPlayerPlatform.instance;
    final players = _Players();
    VideoPlayerPlatform.instance = players;
    addTearDown(() => VideoPlayerPlatform.instance = previous);
    final likes = LikesStore();
    final a = _Video('41', 'two');
    final b = _Video('42', 'one');
    Future<void> show(bool sorted) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoFeedPage(
              videos: sorted ? [b, a] : [a, b],
              likesStore: likes,
              sortOrder: sorted ? VideoSortOrder.name : VideoSortOrder.date,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await show(false);
    players.ready(0);
    await tester.pump();
    players.ready(1);
    await tester.pump();
    final first = find.byKey(const ValueKey('41'));
    final player = tester.widget<VideoFeedItem>(first).controller!;
    await tester.tap(first);
    await tester.pump(const Duration(milliseconds: 400));
    await player.seekTo(const Duration(seconds: 15));
    await show(true);
    await tester.pumpAndSettle();
    expect(tester.widget<VideoFeedItem>(first).controller, same(player));
    expect(tester.getCenter(first), const Offset(400, 300));
    expect(player.value.position, const Duration(seconds: 15));
    expect(player.value.isPlaying, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}

class _MemoryPlayback extends PlaybackStore {
  final log = <String, Duration>{};
  @override
  double speed = 1.5;

  @override
  String? get latest => log.isEmpty ? null : log.keys.last;
  @override
  Duration position(String id) => log[id] ?? Duration.zero;
  @override
  Future<void> record(String id, Duration value, {bool started = false}) async {
    log[id] = value;
  }
}
