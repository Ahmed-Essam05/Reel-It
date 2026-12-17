import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:tiktok_video_gallery/main.dart';
import 'package:tiktok_video_gallery/pages/video_feed_page.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/media.dart';
import 'package:tiktok_video_gallery/services/sort_store.dart';
import 'package:tiktok_video_gallery/services/video_library_service.dart';
import 'package:tiktok_video_gallery/widgets/video_grid_tile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'independent modes, sources and global folders survive restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = PhotoSettings();
      await settings.load();
      expect(settings.enabled, isFalse);
      expect(settings.seconds, 5);
      await settings.enable(true);
      await settings.home.select(MediaMode.all);
      await settings.home.filter({PhotoSource.camera, PhotoSource.downloads});
      await settings.feed.filter({PhotoSource.telegram});
      settings.setFolders({'DCIM/Camera'});
      settings.interval(9);
      final restored = PhotoSettings();
      await restored.load();
      expect(restored.folders, {'DCIM/Camera'});
      expect(restored.seconds, 9);
      final assets = [
        for (final path in [
          'DCIM/Camera',
          'DOWNLOAD',
          'Downloads',
          'Pictures/Screen Shots',
          'WhatsApp Images',
          'Telegram',
          'unknown',
        ])
          AssetEntity(
            id: path,
            typeInt: 1,
            width: 2,
            height: 2,
            relativePath: path,
          ),
        AssetEntity(id: '1', typeInt: 2, width: 2, height: 2),
      ];
      expect(restored.home.apply(assets).map((a) => a.id), [
        'DCIM/Camera',
        'DOWNLOAD',
        'Downloads',
        '1',
      ]);
      expect(restored.feed.apply(assets).single.id, '1');
      await restored.feed.select(MediaMode.photos);
      expect(restored.feed.apply(assets).single.id, 'Telegram');
      await restored.enable(false);
      expect(restored.home.mode, MediaMode.videos);
      expect(restored.feed.mode, MediaMode.videos);
      expect(restored.feed.sources, {PhotoSource.telegram});
    },
  );

  test('All interleaves both types by size, date and name and keeps shuffle survivors', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
      if (call.method.endsWith('Page')) {
        return [
          {
            'id': '9',
            'title': call.method.startsWith('photo') ? 'a.jpg' : 'Z.mp4',
            'width': 10,
            'height': 12,
            'created': call.method.startsWith('photo') ? 1 : 2,
            'bytes': call.method.startsWith('photo') ? 30 : 10,
            'duration': 0,
            'modified': 2,
          },
        ];
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
    );
    final service = VideoLibraryService();
    final both = [
      for (final photo in [false, true])
        ...await service.loadCatalog(VideoSortOrder.date, (_) {}, photo: photo),
    ];
    for (final order in [
      VideoSortOrder.name,
      VideoSortOrder.size,
      VideoSortOrder.date,
    ]) {
      final sorted = await service.sortVideos(both, order);
      expect(sorted.first.isPhoto, order != VideoSortOrder.date);
      expect(keepShuffle(both, sorted).map((a) => a.mediaKey), ['9', 'p:9']);
    }
  });

  testWidgets(
    'off does zero image work, denies, enables limited, disables mid-scan, reselects and revokes',
    (tester) async {
      databaseFactory = databaseFactorySqflitePlugin;
      SharedPreferences.setMockInitialValues({'prompted_manage_media': true});
      final messenger = tester.binding.defaultBinaryMessenger;
      const sql = MethodChannel('com.tekartik.sqflite');
      const pm = MethodChannel('com.fluttercandies/photo_manager');
      var permission = PermissionState.authorized;
      var imageRequests = 0, photoChecks = 0;
      var scans = 0;
      final waiting = Completer<void>();
      messenger.setMockMethodCallHandler(sql, (call) async {
        if (call.method == 'getDatabasesPath') return '/test';
        if (call.method == 'openDatabase') return {'id': 1};
        if (call.method == 'query') {
          final q = (call.arguments['sql'] as String).toLowerCase();
          if (q.contains('user_version')) {
            return [
              {'user_version': 3},
            ];
          }
          if (q.contains('from likes')) {
            return [
              {'id': '1'},
              {'id': 'p:1'},
            ];
          }
          if (q.contains('from albums')) {
            return [
              {'name': 'Trip', 'pinned': 0},
            ];
          }
          if (q.contains('from members')) {
            return [
              {'album': 'Trip', 'id': '1'},
              {'album': 'Trip', 'id': 'p:1'},
            ];
          }
          return [];
        }
        if (call.method == 'batch') return [];
        return null;
      });
      messenger.setMockMethodCallHandler(pm, (call) async {
        if (call.method.toLowerCase().contains('permission')) {
          if (call.arguments['androidPermission']['type'] ==
              RequestType.image.value) {
            photoChecks++;
            if (call.method == 'requestPermissionExtend') imageRequests++;
            return permission.index;
          }
          return PermissionState.authorized.index;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'photoCatalogPage' || call.method == 'catalogPage') {
          final photo = call.method == 'photoCatalogPage';
          if (photo && ++scans == 1) await waiting.future;
          if (photo && scans == 2) return [];
          return [
            {
              'id': '1',
              'created': photo ? 2 : 1,
              'modified': 1,
              'duration': 1,
              'bytes': 10,
              'title': photo ? 'a.jpg' : 'b.mp4',
              'width': 20,
              'height': 30,
              'folder': 'DCIM/Camera',
            },
          ];
        }
        return null;
      });
      addTearDown(() {
        for (final channel in [sql, pm, CatalogSource.channel]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      Future<void> tap(Finder finder) async {
        await tester.tap(finder.last);
        await tester.pumpAndSettle();
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const OfflineVideoApp());
      await tester.pumpAndSettle();
      expect(scans + photoChecks, 0);
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Photos'));
      final toggle = find.text('Include photos');
      permission = PermissionState.denied;
      await tap(toggle);
      expect(imageRequests, 1);
      expect(find.text('Retry'), findsOneWidget);
      permission = PermissionState.limited;
      await tap(toggle);
      expect(scans, 1);
      await tap(toggle);
      waiting.complete();
      await tester.pumpAndSettle();
      expect(find.text('Home media type'), findsNothing);
      await tap(toggle);
      expect(find.text('No photos selected'), findsOneWidget);
      await tap(find.text('No photos selected'));
      expect(scans, 3);
      await back();
      await back();
      await tap(find.byTooltip('Media type'));
      await tap(find.text('All'));
      final tiles = find.byType(VideoGridTile);
      expect(
        tester.widgetList<VideoGridTile>(tiles).map((t) => t.asset.mediaKey),
        ['p:1', '1'],
      );
      final feed = tester.widget<VideoFeedPage>(
        find.byType(VideoFeedPage, skipOffstage: false),
      );
      expect(feed.videos.single.mediaKey, '1');
      await tap(find.byTooltip('Filter & Sort'));
      await tap(find.text('Photo sources'));
      await tap(find.text('Camera'));
      await tap(find.text('Apply'));
      expect(tester.widget<VideoGridTile>(tiles).asset.mediaKey, '1');
      await tap(find.byTooltip('Filter & Sort'));
      await tap(find.text('Photo sources'));
      await tap(find.text('Reset'));
      await tap(find.text('Apply'));
      await tap(find.byTooltip('Search'));
      await tester.enterText(find.byType(TextField), '.jpg');
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<VideoGridTile>(tiles).asset.mediaKey, 'p:1');
      await tap(tiles);
      expect(
        tester
            .widget<VideoFeedPage>(find.byType(VideoFeedPage))
            .videos
            .single
            .mediaKey,
        'p:1',
      );
      await tap(find.byTooltip('More'));
      expect(find.text('Set as wallpaper'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Playback speed'), findsNothing);
      expect(find.text('Photo sources'), findsNothing);
      await back();
      await back();
      await tap(find.byIcon(Icons.clear_rounded));
      await tap(find.text('Saved'));
      expect(find.text('Liked Photos'), findsOneWidget);
      await tester.ensureVisible(find.text('Trip'));
      await tester.pumpAndSettle();
      expect(find.text('2 items'), findsOneWidget);
      await tap(find.text('Trip'));
      await tap(find.byTooltip('Media type'));
      await tap(find.text('Photos'));
      expect(tester.widget<VideoGridTile>(tiles).asset.isPhoto, isTrue);
      await tap(find.text('Home'));
      permission = PermissionState.denied;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Photos'), findsNothing);
      expect(tester.widget<VideoGridTile>(tiles).asset.isPhoto, isFalse);
      await tap(find.text('Saved'));
      expect(find.text('Liked Photos'), findsNothing);
      expect(find.text('1 video'), findsNWidgets(2));
      expect(imageRequests, 1);
      await tap(find.text('Home'));
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Photos'));
      permission = PermissionState.authorized;
      await tap(toggle);
      await tap(find.text('Saved'));
      expect(find.text('1 photo'), findsOneWidget);
      await tester.ensureVisible(find.text('Trip'));
      await tester.pumpAndSettle();
      expect(find.text('2 items'), findsOneWidget);
      await tap(find.text('Trip'));
      expect(tester.widget<VideoGridTile>(tiles).asset.mediaKey, 'p:1');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
