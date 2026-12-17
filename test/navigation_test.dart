import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:tiktok_video_gallery/main.dart';
import 'package:tiktok_video_gallery/pages/video_feed_page.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/widgets/video_grid_tile.dart';

void main() {
  testWidgets(
    'Settings grant opens the library, tabs reset and hidden folder exceptions only affect Saved',
    (tester) async {
      databaseFactory = databaseFactorySqflitePlugin;
      SharedPreferences.setMockInitialValues({
        'prompted_manage_media': true,
        'hidden_folders': ['DCIM/Camera'],
      });
      final messenger = tester.binding.defaultBinaryMessenger;
      const sqlite = MethodChannel('com.tekartik.sqflite');
      const photo = MethodChannel('com.fluttercandies/photo_manager');
      messenger.setMockMethodCallHandler(sqlite, (call) async {
        switch (call.method) {
          case 'getDatabasesPath':
            return '/test';
          case 'openDatabase':
            return {'id': 1};
          case 'query':
            final sql = (call.arguments['sql'] as String).toLowerCase();
            if (sql.contains('user_version')) {
              return [
                {'user_version': 2},
              ];
            }
            if (sql.contains('from likes')) {
              return [
                {'id': '1'},
                {'id': '2'},
              ];
            }
            if (sql.contains('from albums')) {
              return [
                {'name': 'Trips', 'pinned': 0},
              ];
            }
            if (sql.contains('from members')) {
              return [
                {'album': 'Trips', 'id': '1'},
                {'album': 'Trips', 'id': '2'},
              ];
            }
            if (sql.contains('from history')) {
              return [
                {'id': '2', 'position': 1234},
              ];
            }
            return [];
          default:
            return null;
        }
      });
      var permission = PermissionState.denied;
      var permissionRequests = 0;
      messenger.setMockMethodCallHandler(photo, (call) async {
        if (call.method == 'requestPermissionExtend') permissionRequests++;
        if (call.method.toLowerCase().contains('permission')) {
          return permission.index;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'catalogPage') {
          return [
            for (final i in [1, 2])
              {
                'id': '$i',
                'title': 'test$i.mp4',
                'created': i,
                'modified': 0,
                'duration': 10,
                'width': 320,
                'height': 240,
                'bytes': 55,
                'folder': i == 2 ? 'DCIM/Camera/' : 'Download/',
              },
          ];
        }
        return null;
      });
      addTearDown(() {
        for (final channel in [sqlite, photo, CatalogSource.channel]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      await tester.pumpWidget(const OfflineVideoApp());
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.tap(finder.last);
        await tester.pumpAndSettle();
      }

      final settings = find.text('Open App Settings');
      for (final result in [
        PermissionState.denied,
        PermissionState.authorized,
      ]) {
        await tap(settings);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        permission = result;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      }
      expect(permissionRequests, 1);
      expect(settings, findsNothing);
      final tiles = find.byType(VideoGridTile);
      final home = find.text('Home');
      final saved = find.text('Saved');
      expect(tiles, findsOneWidget);
      expect(find.text('Continue watching'), findsNothing);
      expect(
        tester
            .widget<VideoFeedPage>(
              find.byType(VideoFeedPage, skipOffstage: false),
            )
            .videos
            .length,
        1,
      );
      await tester.longPress(tiles.first);
      await tester.pumpAndSettle();
      await tap(saved);
      expect(find.text('1 video'), findsNWidgets(2));
      await tap(find.text('Trips'));
      expect(tiles, findsOneWidget);
      await tap(home);
      expect(find.byTooltip('Close selection'), findsNothing);
      await tap(saved);
      expect(find.text('Liked Videos'), findsOneWidget);
      await tap(home);
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Library & Privacy'));
      final toggle = find.text('Apply to likes and collections');
      await tester.scrollUntilVisible(
        toggle,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tap(toggle);
      await tap(saved);
      expect(find.text('2 videos'), findsNWidgets(2));
      await tap(find.text('Liked Videos'));
      expect(tiles, findsNWidgets(2));
      await tester.longPress(tiles.first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unlike selected'), findsOneWidget);
      await tap(home);
      expect(tiles, findsOneWidget);
      await tap(saved);
      expect(find.byTooltip('Close selection'), findsNothing);
      await tap(find.text('Liked Videos'));
      await tap(tiles.first);
      await tap(find.byTooltip('More'));
      await tap(find.text('Sort'));
      await tap(find.text('Name'));
      expect(
        tester.widget<VideoFeedPage>(find.byType(VideoFeedPage)).sortOrder?.name,
        'name',
      );
      await tap(home);
      await tap(saved);
      expect(find.text('Trips'), findsOneWidget);
      await tap(find.text('Liked Videos'));
      await tap(find.byTooltip('Filter & Sort'));
      expect(find.text('Name'), findsOneWidget);
      await tap(find.text('Name'));
      await tap(home);
      await tap(find.byTooltip('Search'));
      await tester.enterText(find.byType(TextField), 'test2');
      await tester.pump(const Duration(milliseconds: 250));
      expect(tiles, findsNothing);
      await tap(saved);
      await tap(home);
      expect(find.text('test2'), findsOneWidget);
      expect(tiles, findsNothing);
      await tap(find.byIcon(Icons.clear_rounded));
      await tester.drag(tiles.first, const Offset(0, -180));
      await tester.pumpAndSettle();
      final scrolled = tester.getTopLeft(tiles.first);
      await tap(saved);
      await tap(home);
      expect(tester.getTopLeft(tiles.first), scrolled);
      await tester.drag(tiles.first, const Offset(0, 180));
      await tester.pumpAndSettle();
      await tap(saved);
      await tap(find.text('Watch history'));
      expect(find.text('No watch history yet'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(home);
      await tap(find.byTooltip('Settings'));
      await tap(find.text('Library & Privacy'));
      await tester.scrollUntilVisible(
        find.text('Hidden folders'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tap(find.text('Hidden folders'));
      await tap(toggle);
      await tap(find.text('DCIM/Camera'));
      await tap(find.text('Apply'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tiles, findsNWidgets(2));
      expect(find.text('Continue watching'), findsOneWidget);
      await tap(saved);
      await tap(find.text('Watch history'));
      expect(tiles, findsOneWidget);
      await tap(saved);
      expect(find.text('2 videos'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
