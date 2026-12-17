import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'playback_store.dart';

// External MediaStore uses numeric IDs. Keep v1/v2 video keys unchanged.
// Only raw IDs cross the photo_manager boundary.
extension MediaAsset on AssetEntity {
  bool get isPhoto => type == AssetType.image;
  String get mediaKey => isPhoto ? 'p:$id' : id;
}

bool photoKey(String key) => key.startsWith('p:');
String rawId(String key) => photoKey(key) ? key.substring(2) : key;

enum MediaMode {
  videos('Videos', 'video'),
  photos('Photos', 'photo'),
  all('All', 'item');

  const MediaMode(this.label, this.noun);
  final String label, noun;
  bool accepts(AssetEntity a) => this == all || a.isPhoto == (this == photos);
  String count(int n) => '$n $noun${n == 1 ? "" : "s"}';
  static MediaMode read(String? name, [MediaMode fallback = videos]) =>
      values.where((v) => v.name == name).firstOrNull ?? fallback;
}

enum PhotoSource {
  camera('Camera'),
  screenshots('Screenshots'),
  downloads('Downloads'),
  whatsapp('WhatsApp'),
  telegram('Telegram'),
  other('Other folders');

  const PhotoSource(this.label);
  final String label;
  static PhotoSource of(String path) {
    for (final part in path.toLowerCase().split(RegExp(r'[/\\]')).reversed) {
      final name = part.replaceAll(RegExp('[ _-]'), '');
      if (name == 'camera' || name == 'opencamera') return camera;
      if (name == 'screenshot' ||
          name == 'screenshots' ||
          name == 'screencaptures') {
        return screenshots;
      }
      if (name == 'download' || name == 'downloads') return downloads;
      if (name.startsWith('whatsapp') || name == 'com.whatsapp') {
        return whatsapp;
      }
      if (name.startsWith('telegram') || name == 'org.telegram.messenger') {
        return telegram;
      }
    }
    return other;
  }
}

class MediaView extends ChangeNotifier {
  MediaView(this.prefix);
  final String prefix;
  late SharedPreferences prefs;
  MediaMode mode = MediaMode.videos;
  Set<PhotoSource> sources = PhotoSource.values.toSet();
  void load(SharedPreferences preferences, bool enabled) {
    prefs = preferences;
    mode = MediaMode.read(enabled ? prefs.getString('${prefix}_mode') : null);
    final saved = prefs.getStringList('${prefix}_sources');
    if (saved != null) {
      sources = PhotoSource.values.where((v) => saved.contains(v.name)).toSet();
    }
  }

  Future<void> select(MediaMode next) async {
    mode = next;
    notifyListeners();
    await prefs.setString('${prefix}_mode', next.name);
  }

  Future<void> filter(Set<PhotoSource> next) async {
    sources = Set.unmodifiable(next);
    notifyListeners();
    await prefs.setStringList(
      '${prefix}_sources',
      next.map((v) => v.name).toList(),
    );
  }

  List<AssetEntity> apply(List<AssetEntity> items) => items
      .where(
        (a) =>
            mode.accepts(a) &&
            (!a.isPhoto ||
                sources.length == PhotoSource.values.length ||
                sources.contains(PhotoSource.of(folderOf(a)))),
      )
      .toList();
}

class PhotoSettings extends ChangeNotifier {
  final home = MediaView('home'), feed = MediaView('feed');
  late SharedPreferences _prefs;
  bool checking = false;
  bool enabled = false,
      blurred = true,
      slideshow = false,
      limited = false,
      busy = false,
      loading = false;
  int seconds = 5;
  String? error;
  Set<String>? folders;
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    enabled = _prefs.getBool('include_photos') ?? false;
    blurred = _prefs.getBool('photo_blur') ?? true;
    slideshow = _prefs.getBool('slideshow') ?? false;
    seconds = _prefs.getInt('slide_seconds') ?? 5;
    folders = _prefs.getStringList('photo_folders')?.toSet();
    home.load(_prefs, enabled);
    feed.load(_prefs, enabled);
  }

  void changed() => notifyListeners();
  Future<void> enable(bool value) async {
    enabled = value;
    if (!value) {
      limited = false;
      loading = false;
      home.select(MediaMode.videos);
      feed.select(MediaMode.videos);
    }
    notifyListeners();
    await _prefs.setBool('include_photos', value);
  }

  void setFolders(Set<String>? value) {
    folders = value;
    if (value == null) {
      _prefs.remove('photo_folders');
    } else {
      _prefs.setStringList('photo_folders', value.toList());
    }
    notifyListeners();
  }

  void blur(bool value) {
    blurred = value;
    _prefs.setBool('photo_blur', value);
    notifyListeners();
  }

  void play(bool value) {
    slideshow = value;
    _prefs.setBool('slideshow', value);
    notifyListeners();
  }

  void interval(int value) {
    if (value <= 0) return;
    seconds = value;
    _prefs.setInt('slide_seconds', value);
    notifyListeners();
  }

  @override
  void dispose() {
    home.dispose();
    feed.dispose();
    super.dispose();
  }
}

/// Start with a different visible item, even when filters hide part of the list.
List<AssetEntity> freshShuffle(
  List<AssetEntity> items,
  List<AssetEntity> previous, {
  String? currentId,
}) {
  final result = items.toList()..shuffle();
  if (previous.length < 2) return result;
  final visible = previous.length == items.length
      ? null
      : previous.map((asset) => asset.mediaKey).toSet();
  // With two items, leaving the current one takes priority over changing order.
  final avoid = currentId ?? previous.first.mediaKey;
  var first = -1;
  for (var i = 0; i < result.length; i++) {
    final key = result[i].mediaKey;
    if (visible != null && !visible.contains(key)) continue;
    if (first < 0) first = i;
    if (key == avoid ||
        (previous.length > 2 && key == previous.first.mediaKey)) {
      continue;
    }
    final temp = result[first];
    result[first] = result[i];
    result[i] = temp;
    break;
  }
  return result;
}

List<AssetEntity> keepShuffle(List<AssetEntity> old, List<AssetEntity> next) {
  final byKey = {for (final a in next) a.mediaKey: a};
  final retained = [
    for (final a in old)
      if (byKey.remove(a.mediaKey) case final AssetEntity asset) asset,
  ];
  // Interleave newcomers without changing the relative order of survivors.
  if (byKey.isEmpty) return retained;
  final random = Random();
  final added = byKey.values.toList()..shuffle(random);
  var i = 0;
  return List.generate(next.length, (position) {
    if (random.nextInt(next.length - position) < added.length) {
      return added.removeLast();
    }
    return retained[i++];
  });
}
