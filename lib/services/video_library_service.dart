import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:sqflite/sqflite.dart';

import 'catalog_source.dart';
import 'media.dart';
import 'sort_store.dart';
import 'video_index.dart';

/// Handles Android video permission requests and local-only video discovery.
class VideoLibraryService {
  static const MethodChannel _mediaActionsChannel = MethodChannel(
    'com.example.tiktok_video_gallery/media_actions',
  );

  static const PermissionRequestOption _videoPermissionOption =
      PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.video,
          mediaLocation: false,
        ),
      );

  final Map<String, int> _fileSizeCache = <String, int>{};

  static const _photoOption = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: false,
    ),
  );
  Future<PermissionState> photoPermission({
    bool request = false,
    bool reselect = false,
  }) async {
    final state = await PhotoManager.getPermissionState(
      requestOption: _photoOption,
    );
    if (reselect && state == PermissionState.limited) {
      await PhotoManager.presentLimited(type: RequestType.image);
    } else if (request && !state.hasAccess) {
      await PhotoManager.requestPermissionExtend(requestOption: _photoOption);
    } else {
      return state;
    }
    return PhotoManager.getPermissionState(requestOption: _photoOption);
  }

  int _photoGeneration = 0;
  void clearPhotos() {
    _photoGeneration++;
    _fileSizeCache.removeWhere((key, _) => photoKey(key));
  }

  Future<PermissionState> currentPermission() =>
      PhotoManager.getPermissionState(requestOption: _videoPermissionOption);

  Future<PermissionState> requestVideoPermission() {
    return PhotoManager.requestPermissionExtend(
      requestOption: _videoPermissionOption,
    );
  }

  Future<void> openAppSettings() {
    return PhotoManager.openSetting();
  }

  /// Returns `true` if the app can delete media without per-file OS prompts.
  Future<bool> canManageMedia() async {
    try {
      final result = await _mediaActionsChannel.invokeMethod<bool>(
        'canManageMedia',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Opens the Android Media Management permission screen (Android 12+).
  Future<bool> requestManageMedia() async {
    try {
      final result = await _mediaActionsChannel.invokeMethod<bool>(
        'requestManageMedia',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shares [asset] via Android's native share sheet (WhatsApp, Discord, Bluetooth, etc.).
  Future<bool> shareVideo(AssetEntity asset) async {
    try {
      final result = await _mediaActionsChannel.invokeMethod<bool>(
        'shareVideo',
        <String, Object?>{'id': asset.mediaKey, 'title': asset.title},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> shareVideos(Set<String> ids) async {
    if (ids.isEmpty) return false;
    return await _mediaActionsChannel.invokeMethod<bool>('shareVideos', {
          'ids': ids.toList(),
        }) ??
        false;
  }

  /// Request one system approval per batch. Stop on cancellation or error,
  /// and only reconcile the IDs that Android reported as deleted.
  Future<Set<String>> deleteVideos(Set<String> ids) async {
    final deleted = <String>{};
    final requested = ids.toList();
    for (var i = 0; i < requested.length; i += 500) {
      final batch = requested.sublist(i, min(i + 500, requested.length));
      try {
        List<String> removed;
        try {
          removed =
              await _mediaActionsChannel.invokeListMethod<String>(
                'deleteMedia',
                {'ids': batch},
              ) ??
              [];
        } on MissingPluginException {
          if (batch.any(photoKey)) break;
          removed = await PhotoManager.editor.deleteWithIds(batch);
        }
        final confirmed = removed.toSet().intersection(batch.toSet());
        deleted.addAll(confirmed);
        if (confirmed.length != batch.length) break;
      } on PlatformException catch (error) {
        debugPrint('Batch delete stopped: $error');
        break;
      }
    }
    deleted.forEach(_fileSizeCache.remove);
    return deleted;
  }

  static String fileName(AssetEntity asset, String newName) {
    final trimmed = newName.trim();
    var finalName = trimmed;
    final currentTitle = asset.title ?? '';
    final dotIndex = currentTitle.lastIndexOf('.');
    if (dotIndex > 0) {
      final ext = currentTitle.substring(dotIndex);
      if (!trimmed.toLowerCase().endsWith(ext.toLowerCase())) {
        finalName = '$trimmed$ext';
      }
    }

    return finalName;
  }

  Future<bool> renameVideo(AssetEntity asset, String newName) async {
    if (newName.trim().isEmpty) return false;
    final finalName = fileName(asset, newName);
    try {
      final result = await _mediaActionsChannel.invokeMethod<bool>(
        'renameVideo',
        <String, Object?>{'id': asset.mediaKey, 'newName': finalName},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reloads the latest metadata for [assetId] from the device.
  Future<AssetEntity?> refreshAsset(String assetId) async {
    try {
      final row = await _mediaActionsChannel.invokeMapMethod<String, Object?>(
        'mediaInfo',
        assetId,
      );
      if (row == null) return null;
      _fileSizeCache[assetId] = row['bytes'] as int;
      return catalogAsset(row, photo: photoKey(assetId));
    } on MissingPluginException {
      final asset = await AssetEntity.fromId(rawId(assetId));
      return asset?.mediaKey == assetId ? asset : null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _mediaActionsChannel.invokeMethod<void>('setKeepScreenOn', enabled);
    } on MissingPluginException {
      return;
    } on PlatformException catch (error) {
      debugPrint('Could not change screen timeout: $error');
    }
  }

  /// Extracts a scaled JPEG frame for [assetId] at [positionMs] without
  /// interrupting the active video player.
  static Future<Uint8List?> getVideoFrame(
    String assetId,
    int positionMs,
    int session,
  ) async {
    try {
      return await _mediaActionsChannel.invokeMethod<Uint8List>(
        'getVideoFrame',
        <String, Object?>{
          'id': assetId,
          'positionMs': positionMs,
          'session': session,
        },
      );
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> endFrameSession(int session) async {
    try {
      await _mediaActionsChannel.invokeMethod<void>('endFrameSession', session);
    } on MissingPluginException {
      return;
    }
  }

  Future<List<AssetEntity>> loadCatalog(
    VideoSortOrder order,
    void Function(List<AssetEntity>) publish, {
    Database? database,
    bool photo = false,
    bool Function()? valid,
  }) async {
    final source = CatalogSource(photo: photo, valid: valid);
    final videos = <AssetEntity>[];
    final elapsed = Stopwatch()..start();
    var published = 0;
    try {
      await for (final rows in source.pages(order, database: database)) {
        if (!source.active) return [];
        for (final row in rows) {
          final video = catalogAsset(row, photo: photo);
          _fileSizeCache[video.mediaKey] = row['bytes'] as int;
          videos.add(video);
        }
        // Avoid copying the whole growing list on every fast cursor read.
        if (order != VideoSortOrder.random &&
            (published == 0 ||
                videos.length >= published * 2 ||
                elapsed.elapsedMilliseconds >= 200)) {
          publish(List.unmodifiable(videos));
          published = videos.length;
          elapsed.reset();
        }
      }
    } on DatabaseException {
      if (database == null) rethrow;
      return loadCatalog(order, publish, photo: photo, valid: valid);
    } on PlatformException {
      return _fallbackCatalog(order, publish, source);
    } on MissingPluginException {
      return _fallbackCatalog(order, publish, source);
    }
    if (!source.active) return [];
    // Apply exact case folding and date tie breaks once the scan completes.
    return sortVideos(videos, order);
  }

  Future<List<AssetEntity>> _fallbackCatalog(
    VideoSortOrder order,
    void Function(List<AssetEntity>) publish,
    CatalogSource source,
  ) async {
    final size = order == VideoSortOrder.size;
    final videos = await loadAllVideos(
      largestFirst: size,
      photo: source.photo,
      valid: source.valid,
      onFirstPage: size || order == VideoSortOrder.date ? publish : null,
    );
    return size ? videos : sortVideos(videos, order);
  }

  /// Publish the first screen while the rest of the catalog is loading.
  Future<List<AssetEntity>> loadAllVideos({
    bool largestFirst = false,
    bool photo = false,
    bool Function()? valid,
    void Function(List<AssetEntity>)? onFirstPage,
  }) async {
    final filter = largestFirst
        ? (CustomFilter.sql(
            where: '',
            orderBy: [
              OrderByItem.desc(CustomColumns.android.size),
              OrderByItem.desc(CustomColumns.android.dateTaken),
              OrderByItem.desc(CustomColumns.android.id),
            ],
          )..needTitle = true)
        : FilterOptionGroup(
            imageOption: const FilterOption(needTitle: true),
            videoOption: const FilterOption(needTitle: true),
            orders: const [
              OrderOption(type: OrderOptionType.createDate, asc: false),
            ],
          );
    const batchSize = 512;
    var start = 0;
    var size = onFirstPage == null ? batchSize : 60;
    final byId = <String, AssetEntity>{};
    while (valid?.call() ?? true) {
      final page = await PhotoManager.getAssetListRange(
        type: photo ? RequestType.image : RequestType.video,
        filterOption: filter,
        start: start,
        end: start + size,
      );
      if (!(valid?.call() ?? true)) return [];
      for (final video in page) {
        byId[video.mediaKey] = video;
      }
      if (page.length < size) break;
      if (start == 0) onFirstPage?.call(page);
      start += size;
      size = batchSize;
    }
    return byId.values.toList(growable: false);
  }

  /// Returns a new list of [videos] ordered according to [sortOrder].
  Future<List<AssetEntity>> sortVideos(
    List<AssetEntity> videos,
    VideoSortOrder sortOrder, {
    Random? random,
  }) async {
    if (videos.length <= 1) {
      return List<AssetEntity>.of(videos, growable: false);
    }

    final sorted = List<AssetEntity>.of(videos);
    int byRecent(AssetEntity a, AssetEntity b) {
      final date = (b.createDateSecond ?? 0).compareTo(a.createDateSecond ?? 0);
      return date != 0 ? date : a.mediaKey.compareTo(b.mediaKey);
    }

    switch (sortOrder) {
      case VideoSortOrder.history:
        break;
      case VideoSortOrder.date:
      case VideoSortOrder.oldest:
        sorted.sort((a, b) {
          final byDate = (b.createDateSecond ?? 0).compareTo(
            a.createDateSecond ?? 0,
          );
          if (byDate != 0) {
            return sortOrder == VideoSortOrder.oldest ? -byDate : byDate;
          }
          final name = normalizedTitle(a).compareTo(normalizedTitle(b));
          return name != 0 ? name : a.mediaKey.compareTo(b.mediaKey);
        });
      case VideoSortOrder.name:
        sorted.sort((a, b) {
          final byName = normalizedTitle(a).compareTo(normalizedTitle(b));
          if (byName != 0) return byName;
          return byRecent(a, b);
        });
      case VideoSortOrder.size:
        await _populateFileSizes(sorted);
        sorted.sort((a, b) {
          final sizeA = _fileSizeCache[a.mediaKey] ?? 0;
          final sizeB = _fileSizeCache[b.mediaKey] ?? 0;
          final bySize = sizeB.compareTo(sizeA);
          if (bySize != 0) return bySize;
          return byRecent(a, b);
        });
      case VideoSortOrder.random:
        sorted.shuffle(random ?? Random());
    }

    return List<AssetEntity>.unmodifiable(sorted);
  }

  Future<void> _populateFileSizes(List<AssetEntity> videos) async {
    final generation = _photoGeneration;
    final uncached = videos
        .where((v) => !_fileSizeCache.containsKey(v.mediaKey))
        .toList();
    if (uncached.isEmpty) return;

    try {
      for (final photo in uncached.map((v) => v.isPhoto).toSet()) {
        final sizes = await _mediaActionsChannel.invokeMapMethod<String, int>(
          photo ? 'photoSizes' : 'videoSizes',
        );
        if (photo && generation != _photoGeneration) return;
        if (sizes != null) _fileSizeCache.addAll(sizes);
      }
      uncached.removeWhere((a) => _fileSizeCache.containsKey(a.mediaKey));
      if (uncached.isEmpty) return;
    } on PlatformException {
      // Some providers reject bulk queries. Fall back to individual sizes.
    } on MissingPluginException {
      // Alternate platform implementations can still supply individual sizes.
    }
    const batchSize = 32;
    for (var i = 0; i < uncached.length; i += batchSize) {
      final end = min(i + batchSize, uncached.length);
      final batch = uncached.sublist(i, end);
      final sizes = await Future.wait(batch.map(mediaSize));
      if (generation != _photoGeneration) return;
      for (var j = 0; j < batch.length; j++) {
        _fileSizeCache[batch[j].mediaKey] = sizes[j];
      }
    }
  }

  /// Permanently deletes a local video by [assetId] from the device.
  /// Returns `true` if the OS confirmed deletion.
  Future<bool> deleteVideo(String assetId) async =>
      (await deleteVideos({assetId})).contains(assetId);

  static Future<bool> wallpaper(AssetEntity asset) async {
    if (!asset.isPhoto) return false;
    try {
      return await _mediaActionsChannel.invokeMethod<bool>(
            'wallpaper',
            asset.mediaKey,
          ) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
