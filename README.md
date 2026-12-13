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

### Continue watching and history
- Reel It opens on Home. Tap **Continue watching** to resume the last video at its saved position. The first visit to Feed also resumes the latest video if it belongs to the current feed.
- Open **Watch history** on Home to browse recently played videos, newest first. Rewatching moves a video to the front. Preloading a neighbor does not count as watching it.
- Playback positions are saved locally every five seconds and when playback pauses, the page changes or the viewer closes. Opening a video from a grid resumes its saved position when available. Clearing history also clears these positions and leaves the original videos intact.

### Settings
- Tap the gear on Home to change playback speed, Continue watching and double-tap seeking. Turning off Continue watching disables automatic resume and hides its Home shortcut. History still records videos until you clear it.
- In **Hidden folders**, check folders such as `DCIM/Camera` and tap **Apply**. Videos in those exact folders stay accessible through Home, history, Liked and custom collections. The exclusion applies to the main Feed tab only. Uncheck folders to restore them.

### Feed — TikTok-Style Player
- Full-screen vertical `PageView` feed of local videos.
- Auto-play with looping; the current, previous, and next videos are preloaded through a 3-controller sliding window, and controllers outside that window are disposed to respect Android decoder and memory limits.
- Tap to pause/resume (or to bring back hidden overlays). Swiping away clears a manual pause, so returning to the video resumes playback.
- Double-tap the middle half to like with a heart burst. Double-tap the left or right quarter to seek backward or forward 10 seconds. Turn off edge seeking to double-tap anywhere to like.
- Pinch to zoom up to 5× while playing. Drag to pan and pinch back to fit or tap **Reset zoom** to resume vertical paging.
- Use the speed button beside the speaker or open Settings to select 0.5×, 1×, 1.5×, 2× or 3×. The choice persists across videos and launches.
- Long-press for 2× playback speed while held. Releasing restores the chosen speed and the prior play or pause state.
- Mute/unmute toggle.
- Scrubber with a live seek preview: while dragging, the app shows a generated video frame at the target position plus the current/total time (e.g. `00:14 / 01:02`). Tapping the scrubber seeks directly.
- Overlays (captions, action column, scrubber, navigation bar) auto-hide after 5 seconds of inactivity and return on tap.
- Right-side action column: Like, Save, Share, Info, Delete.
- Sort control is available directly from the feed.
- The screen stays awake during playback. Pausing, leaving the feed or backgrounding the app restores the normal timeout.

### Saved — Likes and Collections
- Built-in **Liked** album backed by the heart button.
- User-created **collections** (albums) with custom names.
- Two-column album cards with cover thumbnails and video counts.
- Tap the pin on a custom collection to keep it just below Liked. Tap it again to unpin.
- Long-press a collection card to delete the collection (videos stay on the device).
- Open any album for a 3-column grid with per-album sorting.
- Long-press a video inside an album to view its options, including **Remove from collection**.
- Collections can be created from the "Save to Collection" sheet on any video.

### Multi-select

Tap the checklist on Home, in Watch history, Liked or a custom collection. Tap videos individually or select all results in the current grid. You can share them together, add them to an existing or new collection, or permanently delete them after confirmation. Adding videos twice keeps one copy of each membership. Android may ask for additional deletion approvals. The app reports how many were deleted and leaves any remaining videos selected. Close selection with × or Back.

### Video Management
- **Info sheet:** filename, creation date, source folder, duration, file size, and resolution.
- **Rename:** supports right-to-left Arabic input and preserves the original file extension, including when the new name contains dots.
- **Delete:** permanently deletes the video after an in-app confirmation. On Android 12+ with Media Management access, the app deletes silently; otherwise it falls back to the system deletion flow.
- **Share:** opens the native Android share sheet (WhatsApp, Discord, Bluetooth, etc.).
- **Media management prompt:** on first setup the app asks once whether to grant Android's Media Management access, so future delete/rename actions don't trigger a system dialog every time.

### Privacy by Design
- **No `INTERNET` permission** is declared. The app cannot access the network.
- No accounts, no analytics, no telemetry, no servers.
- Likes, collections, watch history and cached metadata are stored in SQLite. Preferences hold playback options, folder exclusions, sort order and prompt state.
- Video files are never modified except by explicit Rename/Delete actions initiated by the user.

---

## Gestures at a Glance

| Screen | Gesture | Action |
| --- | --- | --- |
| Feed | Swipe up / down | Next / previous video |
| Feed | Tap | Pause / resume (or reveal hidden overlays) |
| Feed | Double-tap center | Like with heart burst |
| Feed | Double-tap left / right edge | Back / forward 10 seconds |
| Feed | Pinch, then drag | Zoom and pan |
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
  - [`shared_preferences`](https://pub.dev/packages/shared_preferences) — local settings
  - `sqflite` — SQLite storage for likes, collections and the video catalog
  - [`material_ui`](https://pub.dev/packages/material_ui) — Material widgets
  - [`cupertino_icons`](https://pub.dev/packages/cupertino_icons) — icon font
- **Native bridge:** a Kotlin `MethodChannel` (`com.example.tiktok_video_gallery/media_actions`) implements MediaStore delete/rename, native sharing, Media Management permission checks, and on-demand video frame extraction.

UI state is held in `ChangeNotifier` stores and `setState`.

---

## Project Structure

```
lib/
├── main.dart                        # App entry point, tab shell, permission flow, global video list
├── pages/
│   ├── settings_page.dart           # Playback options and hidden folders
│   ├── home_page.dart               # "All Videos" grid, search, date filter, sort, video actions
│   ├── video_feed_page.dart         # Vertical feed, controller window, overlays, playback controls
│   ├── saved_library_page.dart      # Liked album + user collections overview
│   ├── album_videos_page.dart       # Videos inside a single album/collection
│   └── permission_gate_page.dart    # Friendly permission request screen
├── services/
│   ├── video_library_service.dart   # Permissions, video loading, sorting, delete/share/rename bridge
│   ├── playback_store.dart          # Watch history, positions, playback settings and Feed exclusions
│   ├── likes_store.dart             # Persisted liked-video IDs
│   ├── collections_store.dart       # Persisted named collections
│   └── sort_store.dart              # Persisted sort order
└── widgets/
    ├── zoomable_video.dart         # Pinch and pan around the video
    ├── video_selection.dart        # Shared grid selection and bulk actions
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
| Liked videos | SQLite | `likes` |
| Collections and pins | SQLite | `albums`, `members` |
| Recent video IDs and positions in milliseconds | SQLite | `history` |
| Playback and Feed settings | `SharedPreferences` | `playback_speed`, `continue_watching`, `edge_seek`, `hidden_folders` |
| Video metadata and MediaStore revision | SQLite | `videos`, `snapshot` |
| Sort order | `SharedPreferences` | `video_sort_order` |
| Media-management prompt shown | `SharedPreferences` | `prompted_manage_media` |

Schema version 2 adds the history table and the pin flag to existing databases in place. On first database creation, Reel It imports `liked_video_ids` and `saved_video_collections` in the same transaction as the schema. The original preferences remain as a backup. Subsequent edits update individual SQLite rows. Missing videos are hidden from saved albums.

## Library and playback performance

- The Android reader opens one MediaStore cursor, reads 60 videos first, then reads batches of 512. Date, name and size views publish progressively. Random order waits for the complete list. The final sort applies filename case folding and date tie breaks, so positions can change as loading finishes.
- With full access on Android 11 or later, the app checks volume versions and generations on launch and resume. A matching snapshot avoids scanning MediaStore. On a single volume, changes trigger a generation query plus an ID check for deletions. The app rescans if a volume changes on a multi-volume device, the volume set changes or MediaStore resets. Limited access and older Android versions bypass the persistent metadata cache.
- Playback tries a MediaStore content URI first and falls back to a file if initialization fails. The current video loads before its neighbors. Swipe direction determines which neighbor loads first. Grid thumbnails share a 16 MiB encoded-byte cache.
- To measure on a phone, run `flutter run --profile` and record a cold launch, a warm launch, a sequence of fast swipes, and a return from the background. Compare time to first frame, frame timings and memory after repeated swipes. Automated tests use simulated player and MediaStore responses.

---

## Notes and Limitations

- Android only. There is no iOS, web, or desktop target.
- Only videos indexed by Android's MediaStore are shown; the app does not crawl arbitrary folders.
- If Android requires permission to edit a video, Reel It requests access for that video on Android 10+ and retries after approval.
- The application ID is still `com.example.tiktok_video_gallery`; change it before publishing to a store.
- Release builds currently use the debug signing config from `android/app/build.gradle.kts`. Configure a proper release keystore before distributing builds.
- No license file has been added to this project yet.
