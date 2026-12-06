import 'dart:math';

import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import 'sort_store.dart';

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
        <String, Object?>{'id': asset.id, 'title': asset.title},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Renames [asset] on the device while preserving its file extension if omitted.
  Future<bool> renameVideo(AssetEntity asset, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return false;

    var finalName = trimmed;
    final currentTitle = asset.title ?? '';
    final dotIndex = currentTitle.lastIndexOf('.');
    if (dotIndex > 0 && !trimmed.contains('.')) {
      final ext = currentTitle.substring(dotIndex);
      finalName = '$trimmed$ext';
    }

    try {
      final result = await _mediaActionsChannel.invokeMethod<bool>(
        'renameVideo',
        <String, Object?>{'id': asset.id, 'newName': finalName},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reloads the latest metadata for [assetId] from the device.
  Future<AssetEntity?> refreshAsset(String assetId) {
    return AssetEntity.fromId(assetId);
  }

  /// Extracts a scaled JPEG frame for [assetId] at [positionMs] without
  /// interrupting the active video player.
  static Future<Uint8List?> getVideoFrame(
    String assetId,
    int positionMs,
  ) async {
    try {
      return await _mediaActionsChannel.invokeMethod<Uint8List>(
        'getVideoFrame',
        <String, Object?>{'id': assetId, 'positionMs': positionMs},
      );
    } on MissingPluginException {
      return null;
    }
  }

  /// Loads all local videos on the device, newest first.
  Future<List<AssetEntity>> loadAllVideos() async {
    final albums = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      hasAll: true,
      onlyAll: true,
      filterOption: FilterOptionGroup(
        videoOption: const FilterOption(needTitle: true),
        orders: const [
          OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );

    if (albums.isEmpty) {
      return const <AssetEntity>[];
    }

    final allVideosAlbum = albums.first;
    final total = await allVideosAlbum.assetCountAsync;
    if (total == 0) {
      return const <AssetEntity>[];
    }

    return allVideosAlbum.getAssetListRange(start: 0, end: total);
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
    switch (sortOrder) {
      case VideoSortOrder.date:
        sorted.sort((a, b) {
          final byDate = (b.createDateSecond ?? 0).compareTo(
            a.createDateSecond ?? 0,
          );
          if (byDate != 0) return byDate;
          return (a.title ?? '').toLowerCase().compareTo(
            (b.title ?? '').toLowerCase(),
          );
        });
      case VideoSortOrder.name:
        sorted.sort((a, b) {
          final byName = (a.title ?? '').toLowerCase().compareTo(
            (b.title ?? '').toLowerCase(),
          );
          if (byName != 0) return byName;
          return (b.createDateSecond ?? 0).compareTo(a.createDateSecond ?? 0);
        });
      case VideoSortOrder.size:
        await _populateFileSizes(sorted);
        sorted.sort((a, b) {
          final sizeA = _fileSizeCache[a.id] ?? 0;
          final sizeB = _fileSizeCache[b.id] ?? 0;
          final bySize = sizeB.compareTo(sizeA);
          if (bySize != 0) return bySize;
          return (b.createDateSecond ?? 0).compareTo(a.createDateSecond ?? 0);
        });
      case VideoSortOrder.random:
        sorted.shuffle(random ?? Random());
    }

    return List<AssetEntity>.unmodifiable(sorted);
  }

  Future<void> _populateFileSizes(List<AssetEntity> videos) async {
    final uncached = videos
        .where((v) => !_fileSizeCache.containsKey(v.id))
        .toList(growable: false);
    if (uncached.isEmpty) return;

    const batchSize = 32;
    for (var i = 0; i < uncached.length; i += batchSize) {
      final end = min(i + batchSize, uncached.length);
      final batch = uncached.sublist(i, end);
      final sizes = await Future.wait(batch.map((asset) => asset.fileSize));
      for (var j = 0; j < batch.length; j++) {
        _fileSizeCache[batch[j].id] = sizes[j];
      }
    }
  }

  /// Permanently deletes a local video by [assetId] from the device.
  /// Returns `true` if the OS confirmed deletion.
  Future<bool> deleteVideo(String assetId) async {
    var deleted = false;
    try {
      deleted =
          await _mediaActionsChannel.invokeMethod<bool>(
            'deleteVideo',
            <String, Object?>{'id': assetId},
          ) ??
          false;
    } on MissingPluginException {
      deleted = false;
    }

    if (!deleted) {
      final deletedIds = await PhotoManager.editor.deleteWithIds([assetId]);
      deleted = deletedIds.contains(assetId);
    }

    if (deleted) {
      _fileSizeCache.remove(assetId);
    }
    return deleted;
  }
}
