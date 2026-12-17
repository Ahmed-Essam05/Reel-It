import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:tiktok_video_gallery/services/catalog_source.dart';
import 'package:tiktok_video_gallery/services/media.dart';
import 'package:tiktok_video_gallery/services/sort_store.dart';
import 'package:tiktok_video_gallery/services/video_library_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'size-sorted startup publishes 60 assets before the rest arrive',
    () async {
      const channel = MethodChannel('com.fluttercandies/photo_manager');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final finish = Completer<void>();
      final firstPage = Completer<List<AssetEntity>>();
      final offsets = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getAssetsByRange');
        final args = call.arguments as Map;
        expect(args['type'], RequestType.video.value);
        final start = args['start'] as int;
        offsets.add(start);
        final order = args['option']['child']['orderBy'] as List;
        expect(order.first, {'column': '_size', 'isAsc': false});
        if (start > 0) await finish.future;
        return {
          'data': [
            for (var i = start; i < (args['end'] as int).clamp(0, 578); i++)
              {'id': '$i', 'type': 2, 'width': 320, 'height': 240},
          ],
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final all = VideoLibraryService().loadAllVideos(
        largestFirst: true,
        onFirstPage: firstPage.complete,
      );
      expect((await firstPage.future).length, 60);
      finish.complete();
      final ids = (await all).map((asset) => asset.id);
      expect(ids, List.generate(578, (i) => '$i'));
      expect(offsets, [0, 60, 572]);
    },
  );

  test('one cursor delivers progressive snapshots and sizes without a second query', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var offset = 0;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
      calls.add(call.method);
      if (call.method == 'closeCatalog') return null;
      expect(call.arguments, offset == 0 ? 'size' : null);
      final count = offset == 0
          ? 60
          : offset == 60
          ? 512
          : 2;
      return List.generate(
        count,
        (_) => {
          'id': '${offset++}',
          'bytes': 1000 - offset,
          'created': 0,
          'modified': 0,
          'width': 320,
          'height': 240,
          'duration': 10,
        },
      );
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
    );
    final snapshots = <List<AssetEntity>>[];
    final all = await VideoLibraryService().loadCatalog(
      VideoSortOrder.size,
      snapshots.add,
    );
    expect(snapshots.map((v) => v.length), [60, 572]);
    expect(all.length, 574);
    expect(all.first.id, '0');
    expect(calls, [
      'catalogPage',
      'catalogPage',
      'catalogPage',
      'closeCatalog',
    ]);
  });

  test(
    'batch sharing sends one request, deletion stops on partial consent',
    () async {
      const plugin = MethodChannel('com.fluttercandies/photo_manager');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final service = VideoLibraryService();
      final requests = <List<String>>[];
      messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
        if (call.method == 'deleteMedia') throw MissingPluginException();
        expect(call.method, 'shareVideos');
        expect(call.arguments, {
          'ids': ['42', '43'],
        });
        return true;
      });
      messenger.setMockMethodCallHandler(plugin, (call) async {
        expect(call.method, 'deleteWithIds');
        final batch = List<String>.from(call.arguments['ids'] as List);
        requests.add(batch);
        return requests.length == 1 ? batch : ['500', 'not-selected'];
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(plugin, null);
        messenger.setMockMethodCallHandler(CatalogSource.channel, null);
      });
      expect(await service.shareVideos({'42', '43'}), isTrue);
      final deleted = await service.deleteVideos({
        for (var i = 0; i < 1100; i++) '$i',
      });
      expect(requests.map((batch) => batch.length), [500, 500]);
      expect(deleted, {for (var i = 0; i <= 500; i++) '$i'});
    },
  );

  test('photo and video keys use distinct native actions and cancellation is final', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(CatalogSource.channel, (call) async {
      calls.add(call);
      if (call.method == 'deleteMedia') return calls.length == 1 ? [] : ['p:9'];
      return true;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(CatalogSource.channel, null),
    );
    final api = VideoLibraryService();
    final image = AssetEntity(
      id: '9',
      typeInt: 1,
      title: 'old.jpg',
      width: 600,
      height: 800,
    );
    expect(await api.deleteVideo(image.mediaKey), isFalse);
    expect(calls, hasLength(1));
    expect(await api.deleteVideos({'9', 'p:9'}), {'p:9'});
    expect(await api.renameVideo(image, 'رحلة.١'), isTrue);
    expect(calls.last.arguments, {'id': 'p:9', 'newName': 'رحلة.١.jpg'});
    await api.shareVideos({'9', 'p:9'});
    expect(calls.last.arguments, {
      'ids': ['9', 'p:9'],
    });
    expect(await VideoLibraryService.wallpaper(image), isTrue);
    expect(calls.last.arguments, 'p:9');
  });
}
