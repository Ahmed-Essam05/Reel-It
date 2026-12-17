import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:photo_manager/photo_manager.dart';

import 'catalog_source.dart';
import 'media.dart';

typedef _Key = (String, int?, int);

/// LRU budget applies to encoded thumbnails. Flutter manages decoded images.
class ThumbnailCache {
  ThumbnailCache({this.maxBytes = 16 * 1024 * 1024});
  static final shared = ThumbnailCache();

  final int maxBytes;
  final _entries = <_Key, Uint8List>{};
  final _pending = <_Key, Future<Uint8List?>>{};
  int _bytes = 0;
  void evict(bool Function(String) matches) {
    _pending.removeWhere((key, _) => matches(key.$1));
    _entries.removeWhere((key, bytes) {
      if (!matches(key.$1)) return false;
      _bytes -= bytes.length;
      MemoryImage(bytes).evict();
      return true;
    });
  }

  Uint8List? peek(AssetEntity asset, int size) =>
      _entries[(asset.mediaKey, asset.modifiedDateSecond, size)];

  Future<Uint8List?> load(AssetEntity asset, int size) {
    final key = (asset.mediaKey, asset.modifiedDateSecond, size);
    final hit = _entries.remove(key);
    if (hit != null) {
      _entries[key] = hit;
      return Future.value(hit);
    }
    final pending = _pending[key];
    if (pending != null) return pending;
    late final Future<Uint8List?> task;
    bool valid() => identical(_pending[key], task);
    task = _fetch(asset, size, key, valid).whenComplete(() {
      if (valid()) _pending.remove(key);
    });
    _pending[key] = task;
    return task;
  }

  Future<Uint8List?> _fetch(
    AssetEntity asset,
    int size,
    _Key key,
    bool Function() valid,
  ) async {
    Uint8List? bytes;
    if (asset.isPhoto) {
      try {
        bytes = await CatalogSource.channel.invokeMethod<Uint8List>(
          'photoPreview',
          {'id': asset.mediaKey, 'size': size},
        );
      } on MissingPluginException {
        bytes = await asset.thumbnailDataWithSize(ThumbnailSize.square(size));
      }
    } else {
      bytes = await asset.thumbnailDataWithSize(ThumbnailSize.square(size));
    }
    if (!valid()) return null;
    if (size > 2048 ||
        bytes == null ||
        bytes.isEmpty ||
        bytes.length > maxBytes) {
      return bytes;
    }
    while (_bytes + bytes.length > maxBytes) {
      final removed = _entries.remove(_entries.keys.first)!;
      _bytes -= removed.length;
      MemoryImage(removed).evict();
    }
    _entries[key] = bytes;
    _bytes += bytes.length;
    return bytes;
  }
}
