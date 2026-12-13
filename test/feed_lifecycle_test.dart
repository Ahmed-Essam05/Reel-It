import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tiktok_video_gallery/services/playback_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:tiktok_video_gallery/pages/video_feed_page.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/likes_store.dart';
import 'package:tiktok_video_gallery/widgets/video_feed_item.dart';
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
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async =>
      seeks.add(position);
  @override
  Future<Duration> getPosition(int playerId) async =>
      const Duration(seconds: 3);
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

void main() {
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
      expect(find.text('2x Speed'), findsOneWidget);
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
}

class _MemoryPlayback extends PlaybackStore {
  final log = <String, Duration>{};
  @override
  double get speed => 1.5;
  @override
  String? get latest => log.isEmpty ? null : log.keys.last;
  @override
  Duration position(String id) => log[id] ?? Duration.zero;
  @override
  Future<void> record(String id, Duration value, {bool started = false}) async {
    log[id] = value;
  }
}
