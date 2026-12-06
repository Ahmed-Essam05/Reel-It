# Reel It

Reel It is an offline, TikTok-style video gallery for Android. It turns the videos already stored on your phone into a full-screen, swipeable feed that you can like, sort, search, save into collections, rename, share, and delete — with no account, no cloud, and no internet.

The app is video-only by design: it is a focused gallery experience, not a general-purpose file manager.

---

## Features

### Home — All Videos
- 3-column grid of every video indexed in the device gallery, with thumbnails, duration badges, and liked indicators.
- Search videos by filename.
- Filter by date: **Any Date**, **Today**, **Last 7 Days**, **Last 30 Days**, or a **custom date range**.
- Sort by **Date** (newest first), **Name** (A–Z), **Size** (largest first), or **Random**.
- Tap a video to open it in the full-screen feed at that position.
- Long-press a video for quick actions: Info, Share, Save to Collection, Like/Unlike, Delete.

### Feed — TikTok-Style Player
- Full-screen vertical `PageView` feed of local videos.
- Auto-play with looping; the current, previous, and next videos are preloaded through a 3-controller sliding window, and controllers outside that window are disposed to respect Android decoder and memory limits.
- Tap to pause/resume (or to bring back hidden overlays).
- Double-tap to like, with a heart-burst animation.
- Long-press for 2× playback speed while held.
- Mute/unmute toggle.
- Scrubber with a live seek preview: while dragging, the app shows a generated video frame at the target position plus the current/total time (e.g. `00:14 / 01:02`). Tapping the scrubber seeks directly.
- Overlays (captions, action column, scrubber, navigation bar) auto-hide after 5 seconds of inactivity and return on tap.
- Right-side action column: Like, Save, Share, Info, Delete.
- Sort control is available directly from the feed.
- Playback pauses when the app goes to the background or the Feed tab is inactive.

### Saved — Likes and Collections
- Built-in **Liked** album backed by the heart button.
- User-created **collections** (albums) with custom names.
- Two-column album cards with cover thumbnails and video counts.
- Long-press a collection card to delete the collection (videos stay on the device).
- Open any album for a 3-column grid with per-album sorting.
- Long-press a video inside an album to view its options, including **Remove from collection**.
- Collections can be created from the "Save to Collection" sheet on any video.

### Video Management
- **Info sheet:** filename, creation date, source folder, duration, file size, and resolution.
- **Rename:** renames the file through Android's MediaStore while preserving the original extension.
- **Delete:** permanently deletes the video after an in-app confirmation. On Android 12+ with Media Management access, the app deletes silently; otherwise it falls back to the system deletion flow.
- **Share:** opens the native Android share sheet (WhatsApp, Discord, Bluetooth, etc.).
- **Media management prompt:** on first setup the app asks once whether to grant Android's Media Management access, so future delete/rename actions don't trigger a system dialog every time.

### Privacy by Design
- **No `INTERNET` permission** is declared. The app cannot access the network.
- No accounts, no analytics, no telemetry, no servers.
- Likes, collections, and sort preference are stored locally with `SharedPreferences`.
- Video files are never modified except by explicit Rename/Delete actions initiated by the user.

---

## Gestures at a Glance

| Screen | Gesture | Action |
| --- | --- | --- |
| Feed | Swipe up / down | Next / previous video |
| Feed | Tap | Pause / resume (or reveal hidden overlays) |
| Feed | Double-tap | Like with heart burst |
| Feed | Long-press and hold | Play at 2× speed |
| Feed | Drag scrubber | Preview frame + time, release to seek |
| Feed | Tap scrubber | Seek to position |
| Grid / album | Tap | Open video in feed |
| Grid / album | Long-press | Open video action sheet |
| Saved | Long-press collection | Delete collection |

---

## Tech Stack

- **Framework:** Flutter (stable channel, Dart SDK `^3.14.0`)
- **Platform:** Android only (min SDK 24 / Android 7.0, compiled against SDK 36)
- **Language:** Dart + Kotlin (native bridge)
- **Packages:**
  - [`photo_manager`](https://pub.dev/packages/photo_manager) — permission handling, video discovery, thumbnails, fallback deletion
  - [`video_player`](https://pub.dev/packages/video_player) — playback
  - [`shared_preferences`](https://pub.dev/packages/shared_preferences) — local likes, collections, and settings
  - [`material_ui`](https://pub.dev/packages/material_ui) — Material widgets
  - [`cupertino_icons`](https://pub.dev/packages/cupertino_icons) — icon font
- **Native bridge:** a Kotlin `MethodChannel` (`com.example.tiktok_video_gallery/media_actions`) implements MediaStore delete/rename, native sharing, Media Management permission checks, and on-demand video frame extraction.

No state-management or database package is used; state is held in `ChangeNotifier` stores and `setState`.

---

## Project Structure

```
lib/
├── main.dart                        # App entry point, tab shell, permission flow, global video list
├── pages/
│   ├── home_page.dart               # "All Videos" grid, search, date filter, sort, video actions
│   ├── video_feed_page.dart         # Vertical feed, controller window, overlays, playback controls
│   ├── saved_library_page.dart      # Liked album + user collections overview
│   ├── album_videos_page.dart       # Videos inside a single album/collection
│   └── permission_gate_page.dart    # Friendly permission request screen
├── services/
│   ├── video_library_service.dart   # Permissions, video loading, sorting, delete/share/rename bridge
│   ├── likes_store.dart             # Persisted liked-video IDs
│   ├── collections_store.dart       # Persisted named collections
│   └── sort_store.dart              # Persisted sort order
└── widgets/
    ├── video_feed_item.dart         # Single feed page: playback, gestures, action column, scrubber + frame preview
    ├── video_grid_tile.dart         # Grid thumbnail tile with duration and liked marker
    ├── video_info_sheet.dart        # Info sheet, rename dialog, delete confirmation
    ├── save_collection_sheet.dart   # Save-to-collection sheet and new-collection dialog
    └── sort_order_sheet.dart        # Sort order picker

android/app/src/main/kotlin/com/example/tiktok_video_gallery/
└── MainActivity.kt                  # MediaStore operations exposed to Dart via MethodChannel
```

---

## Getting Started

### Prerequisites

- Flutter SDK (stable) with the Android toolchain configured
- Android SDK with platform 36 / build-tools 36
- Java 17
- An Android device or emulator running Android 7.0 (API 24) or newer

Verify your environment with:

```bash
flutter doctor
```

### Install and Run

```bash
flutter pub get
flutter run -d <device-id>
```

List connected devices with `flutter devices`. For a physical phone, enable Developer Options and USB debugging (and, for wireless debugging, use `adb pair` / `adb connect` as applicable).

### Build an APK

```bash
flutter build apk --release
```

The output is written to `build/app/outputs/flutter-apk/app-release.apk`.

### Run Tests

```bash
flutter test
```

---

## Android Permissions

| Permission | Why |
| --- | --- |
| `READ_MEDIA_VIDEO` | Read local videos on Android 13+ |
| `READ_EXTERNAL_STORAGE` (max SDK 32) | Read local videos on Android 12 and below |
| `WRITE_EXTERNAL_STORAGE` (max SDK 29) | Legacy storage access on Android 10 and below |
| `MANAGE_MEDIA` | Optional; allows delete/rename without repeated system prompts on Android 12+ |

Access is requested on first launch. If permission is permanently denied, the permission screen switches to an "Open App Settings" action.

---

## How Data Is Stored

| Data | Storage | Key |
| --- | --- | --- |
| Liked videos | `SharedPreferences` (string list of asset IDs) | `liked_video_ids` |
| Collections | `SharedPreferences` (JSON map of name → asset IDs) | `saved_video_collections` |
| Sort order | `SharedPreferences` | `video_sort_order` |
| Media-management prompt shown | `SharedPreferences` | `prompted_manage_media` |

Videos themselves are never copied; the app references them through Android's MediaStore asset IDs. If a video is removed outside the app, its stale entry is simply hidden (and can be cleaned up by liking/removing it again or deleting the app data).

---

## Notes and Limitations

- Android only. There is no iOS, web, or desktop target.
- Only videos indexed by Android's MediaStore are shown; the app does not crawl arbitrary folders.
- Rename without a system dialog requires Media Management access (Android 12+). Otherwise the OS may reject the rename.
- The application ID is still `com.example.tiktok_video_gallery`; change it before publishing to a store.
- Release builds currently use the debug signing config from `android/app/build.gradle.kts`. Configure a proper release keystore before distributing builds.
- No license file has been added to this project yet.
