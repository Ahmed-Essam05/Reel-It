# Reel gallery

Reel gallery is an offline, TikTok-style video gallery for Android. It turns the videos already stored on your phone into a full-screen, swipeable feed that you can like, sort, search, save into collections, rename, share, and delete — with no account, no cloud, and no internet.

Photos are optional and start **off** on both fresh installs and upgrades. Reel gallery reads indexed Android MediaStore items. It never crawls arbitrary folders.

## Using photos

1. Open **Home → Settings → Photos → Include photos**. Only this opt-in starts image discovery. If access is denied, choose **Retry** or **Open App Settings**. Videos remain available. With limited access, tap **Change selected photos** or **No photos selected** to adjust the selection.
2. Choose **Videos**, **Photos** or **All** independently on Home and Feed. Both start on Videos. Each page remembers its own dropdown selection and sort order. All interleaves media by Date, Name, Size or Random. A grid opens its own viewer with exactly its current search, date range, filters and order.
3. In Photos or All, open **Filter & Sort** on Home or **More** in Feed, then tap **Photo sources**. Choose any combination of Camera, Screenshots, Downloads, WhatsApp, Telegram and Other folders. **Reset** selects all categories and **Apply** saves the page's choices. These filters leave videos and Saved alone. **Included photo folders** in Settings → Library & Privacy limits photos everywhere. Hidden folders and their Saved exception still apply.
4. **Saved** opens with Liked Videos and, when enabled, Liked Photos. A collection can mix photos and clips. Its own media filter defaults to All and its sort is saved separately. Existing custom albums named like a built-in album keep their contents and display a collection suffix.
5. Turn off **Include photos** to hide photos, reset Home and Feed to Videos and clear app photo previews and catalog data. Likes, memberships, folder preferences, sort and slideshow settings survive. This switch leaves Android permissions and the original files alone.

### Photo gestures and actions

- Swipe vertically between individual items. Tap a photo once to hide or restore controls and system bars. Fullscreen survives swipes across media types. On videos, one finger still pauses or resumes and a two-finger tap toggles fullscreen.
- Double-tap anywhere on a photo to like it. Long-press it for quick actions. Pinch to zoom, drag to pan and pinch back to fit or tap **Reset zoom** to page again.
- Landscape photos use a dark blurred background by default. Choose **Black** in Settings → Photos for a plain background. The foreground stays fitted and sharp.
- **Auto slideshow** starts off. The default interval is five seconds. A positive whole number of seconds is accepted. Only photo-only viewers advance automatically. Timing starts when the image is ready and pauses during touch, zoom, sheets and backgrounding. The slideshow stops on the last photo. Mixed viewers advance manually.
- **Info** shows photo metadata, Rename and **Set as wallpaper**. Android opens the system crop and preview screen when available. Applying or cancelling happens there. The app leaves the original intact.
- Grid selection supports mixed sharing, saving, removal, unliking and deletion. Removing from a collection or unliking preserves the original. Deleting from the device asks for confirmation and may require Android approval. Only confirmed items are removed.

---

## Features

### Home and video controls
- 3-column grid of visible media indexed in the device gallery, with thumbnails, duration badges, and liked indicators.
- Tap **Search** to search by filename. Open **Filter & Sort** for date and ordering options. Only videos have duration badges.
- Filter by date: **Any Date**, **Today**, **Last 7 Days**, **Last 30 Days**, or a **custom date range**.
- Sort by **Newest to oldest**, **Oldest to newest**, **Name** (A–Z), **Size** (largest first), or **Random**. Choose **Shuffle again** while Random is active to get a fresh order. Shuffling starts at the top with a different item when at least two are available.
- Tap a video to open it in the full-screen feed at that position.
- Long-press a video to select it. **Info** is available when exactly one video is selected.

### Continue watching and history
- Reel gallery opens on Home. Tap **Continue watching** to resume the last video at its saved position. The first visit to Feed also resumes the latest video if it belongs to the current feed.
- Dismiss the Home card with × to hide it for that video during this session. Your position and history stay intact.
- Open **Watch history** in Saved to browse recently played videos, newest first. Rewatching moves a video to the front. Preloading a neighbor does not count as watching it.
- Playback positions are saved locally every five seconds and when playback pauses, the page changes or the viewer closes. Opening a video from a grid resumes its saved position when available. Clearing history also clears these positions and leaves the original videos intact.

### Settings
- Tap the gear on Home to open Settings. **Playback** contains playback speed and Continue watching. Turning off Continue watching disables automatic resume and hides its Home shortcut. History still records videos until you clear it.
- **Gestures** contains Double-tap seeking, Seek duration and Adaptive speed boost. **Photos** contains the opt-in, background and slideshow preferences. **Library & Privacy** contains folder filters and Apply to likes and collections.
- In **Hidden folders**, check folders such as `DCIM/Camera` and tap **Apply**. Videos in those exact folders disappear from Home, Feed, search, Continue watching, watch history, Liked and collections. Uncheck a folder to restore its videos. Hiding preserves likes, membership and watch positions.
- **Apply to likes and collections** is on by default. Change it in Settings or inside Hidden folders. Both switches update the same preference immediately. Turn it off to show hidden videos in Liked and custom collections, including their counts and covers. All other views keep the filter.
- **Seek duration** accepts 5 seconds, 10 seconds (default) or a custom positive whole number of seconds.

### Feed — TikTok-Style Player
- Full-screen vertical `PageView` feed of local videos.
- Auto-play with looping; the current, previous, and next videos are preloaded through a 3-controller sliding window, and controllers outside that window are disposed to respect Android decoder and memory limits.
- Tap with one finger to pause or resume, even in fullscreen. Swiping away clears a manual pause, so returning to the video resumes playback.
- Double-tap the middle half to like with a heart burst. Double-tap the left or right quarter to seek backward or forward by the configured duration. Turn off edge seeking to double-tap anywhere to like.
- Pinch to zoom up to 5× while playing. Drag to pan and pinch back to fit or tap **Reset zoom** to resume vertical paging.
- Use **More → Playback speed** or open **Settings → Playback** to select 0.5×, 1×, 1.5×, 2× or 3×. The choice persists across videos and launches.
- With **Adaptive speed boost** enabled, hold to play at 2× from slower speeds, 3× from 2× or 4× from 3×. Release to restore your chosen speed and prior play or pause state.
- Mute/unmute toggle.
- Scrubber with a live seek preview: while dragging, the app shows a generated video frame at the target position plus the current/total time (e.g. `00:14 / 01:02`). Tapping the scrubber seeks directly.
- Tap with two fingers together to hide the controls and Android system bars. Swipe through videos in fullscreen. Repeat the two-finger tap to restore controls. Idle time never hides them.
- The right side has Like, Comments, Save, Share and **More**. Open **More** for Info, Rename, Delete and actions specific to the current media.
- Choose **More → Sort** in the viewer. Changing the sort order returns the viewer or grid to the first item. Home, Feed, Liked and each collection remember their own orders. Search and date results use a temporary order. **Watch order** restores the sequence from when you opened the history viewer. Returning to the history grid shows the latest plays first.
- The screen stays awake during playback. Pausing, leaving the feed or backgrounding the app restores the normal timeout.

### Private photo and video comments

Tap the speech bubble below Like on a photo or video. The current item stays visible above the white sheet. Slideshows pause while comments are open and resume after closing. Videos keep their play or pause state. Drag the sheet up to expand it or down to close it.

- Type a private note and tap the arrow to save it. On videos, tap the clock before sending to attach the moment you tapped it. Tap the saved time to jump back.
- Long-press a note to edit, copy, pin, unpin or delete it. Pinned notes appear first. The same thread follows the item across Feed, Home, Liked, collections and video history.
- Notes stay in the local app database. Sharing a photo or video shares only the file. Renaming works while Android keeps the same media ID. A new media ID can break the link. Clearing app data or uninstalling the app can erase your notes.

### Saved — Likes and Collections
- The heart button saves to the built-in album for the current media type.
- User-created **collections** (albums) with custom names.
- Two-column album cards with cover thumbnails and video counts.
- Long-press a custom collection to pin it below the Liked albums, unpin it or delete it. Deletion requires confirmation and keeps device files intact.
- Open any album for a 3-column grid with per-album sorting.
- Long-press a video and select more to **Remove** them from just that album. In Liked, use **Unlike**. Both keep the files on the device and preserve other memberships.
- Leaving Saved closes the current album and viewer. Returning opens the collection list. Leaving Home closes its nested pages too.
- Collections can be created from the "Save to Collection" sheet on any video.

### Multi-select

Long-press a video on Home, in Watch history, Liked or a custom collection. The first video is already selected. Tap videos individually or select all results in the current grid. You can share them together, add them to an existing or new collection, or permanently delete them after confirmation. Adding videos twice keeps one copy of each membership. Android may ask for additional deletion approvals. The app reports how many were deleted and leaves any remaining videos selected. Exit selection with ×, Back, Clear selection or by deselecting the last video.

### Video Management
- **Info sheet:** filename, creation date, source folder, duration, file size, and resolution.
- **Rename:** supports right-to-left Arabic input and preserves the original file extension, including when the new name contains dots.
- **Delete:** permanently deletes the video after an in-app confirmation. On Android 12+ with Media Management access, the app deletes silently; otherwise it falls back to the system deletion flow.
- **Share:** opens the native Android share sheet (WhatsApp, Discord, Bluetooth, etc.).
- **Media management prompt:** on first setup the app asks once whether to grant Android's Media Management access, so future delete/rename actions don't trigger a system dialog every time.

### Privacy by Design
- **network service** is used. The main manifest omits `INTERNET`. Flutter debug and profile builds declare it for development tooling.
- No accounts, no analytics, no telemetry, no servers.
- Likes, collections, watch history and cached metadata are stored in SQLite. Preferences hold playback options, folder exclusions, sort order and prompt state.
- Device media is never modified except by explicit Rename/Delete actions initiated by the user.

---

## Gestures at a Glance

| Screen | Gesture | Action |
| --- | --- | --- |
| Feed | Swipe up / down | Next / previous video |
| Feed | Tap | Pause / resume |
| Feed | Tap with two fingers together | Toggle fullscreen across swipes |
| Feed | Double-tap center | Like with heart burst |
| Feed | Double-tap left / right edge | Back / forward by the configured duration |
| Feed | Pinch, then drag | Zoom and pan |
| Feed | Long-press and hold | Temporarily boost to 2×, 3× or 4× |
| Feed | Drag scrubber | Preview frame + time, release to seek |
| Feed | Tap scrubber | Seek to position |
| Grid / album | Tap | Open video in feed |
| Grid / album | Long-press | Select this video and enter multi-select |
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
│   ├── media.dart                   # Media identity, modes, source filters and photo settings
│   ├── catalog_source.dart          # Per-type snapshots and generation queries
│   ├── library_database.dart        # SQLite schema, upgrades and legacy import
│   ├── thumbnail_cache.dart         # Bounded previews and pending requests
│   ├── video_index.dart             # Shared catalog lookups
│   ├── video_library_service.dart   # Permissions, video loading, sorting, delete/share/rename bridge
│   ├── playback_store.dart          # Watch history, positions, playback settings and Feed exclusions
│   ├── likes_store.dart             # Persisted liked-video IDs
│   ├── collections_store.dart       # Persisted named collections
│   └── sort_store.dart              # Persisted sort order
└── widgets/
    ├── photo_view.dart             # Fitted photo, landscape blur and zoom detail
    ├── media_controls.dart          # Mode selector and source filter
    ├── zoomable_video.dart         # Pinch and pan around the video
    ├── video_selection.dart        # Shared grid selection and bulk actions
    ├── video_feed_item.dart         # Single feed page: playback, gestures, action column, scrubber + frame preview
    ├── video_grid_tile.dart         # Grid thumbnail tile with duration and liked marker
    ├── video_info_sheet.dart        # Info sheet, rename dialog, delete confirmation
    ├── save_collection_sheet.dart   # Save-to-collection sheet and new-collection dialog
    └── sort_order_sheet.dart        # Sort order picker

android/app/src/main/kotlin/com/example/tiktok_video_gallery/
├── CatalogReader.kt                 # Separate MediaStore cursors for videos and photos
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

### Manual update checks

1. Install the APK over your previous local build with the same signing key. Check the **Reel gallery** name and verify existing likes and collections.
2. Leave a video playing for over five seconds. Controls should stay visible. Tap with two fingers, swipe, pause, resume, zoom and pinch back to fit. The controls and system bars should return on another two-finger tap.
3. Choose 3× and hold the video. Check the 4× indicator and playback, then release. Repeat from a paused clip and with **Adaptive speed boost** off.
4. Try 5, 10 and a custom 17 seconds. Double-tap each edge on a long video and check the time. Double-tap the center to like.
5. Like a video, save it to two collections and hide its folder. Check Home, Feed, search, history and both album covers and counts. Disable **Apply to likes and collections** and verify it returns only in Saved. Unhide the folder.
6. Long-press a grid tile. Open **Info**, go back and select a second tile. Check that **Info** disappears. Choose **Remove** in one album and verify the files and other album are intact. Test **Unlike** in Liked.
7. Open an album, switch to Home, then return to Saved. The collection list should appear.
8. Pause halfway through a clip and choose **More → Sort**. Check that each sort change starts at the top in Home, filtered results, Feed, history, Liked and a collection. Reopen the app and check your saved settings.

### Photo checks on a device

Use disposable media. Check Android 11 shared storage, Android 13 separate permissions and Android 14+ limited selection where available. Try denying access, selecting only a few photos, changing the selection and revoking it while viewing a photo. Verify mixed sharing, wallpaper preview, dotted and Arabic filenames, and both cancellation and completion of deletion. Check fullscreen across a photo, a playing video and another photo. Check that audio stops and that the screen timeout returns at the end of a slideshow.

### Run Tests

The Flutter tests use simulated platform channels and player events, plus temporary SQLite databases. They cover migration, scoped loading, overlapping IDs, cancellation, source filters, mixed navigation, zoom, slideshow timing and playback recovery. Android permission dialogs, wallpaper handlers, codecs and hardware performance require a device.

```bash
flutter test
```

---

## Android Permissions

| Permission | Why |
| --- | --- |
| `READ_MEDIA_IMAGES` | Optional photo access on Android 13+ |
| `READ_MEDIA_VISUAL_USER_SELECTED` | Selected media and reselection on Android 14+ |
| `READ_MEDIA_VIDEO` | Read local videos on Android 13+ |
| `READ_EXTERNAL_STORAGE` (max SDK 32) | Read indexed device media on Android 12 and below, including Android 11 |
| `WRITE_EXTERNAL_STORAGE` (max SDK 29) | Legacy storage access on Android 10 and below |
| `MANAGE_MEDIA` | Optional; allows delete/rename without repeated system prompts on Android 12+ |

Video access is requested on first launch. Android 11 and 12 use shared storage permission, but the app still skips image discovery until opt-in. Android 13+ requests image and video scopes separately. Android 14+ selections can contain zero photos. Access is checked again on resume. If permission is permanently denied, the permission screen switches to an "Open App Settings" action.

---

## How Data Is Stored

| Data | Storage | Key |
| --- | --- | --- |
| Private media notes, video timestamps and pins | SQLite | `comments` |
| Liked videos | SQLite | `likes` |
| Collections and pins | SQLite | `albums`, `members` |
| Recent video IDs and positions in milliseconds | SQLite | `history` |
| Playback and Feed settings | `SharedPreferences` | `playback_speed`, `continue_watching`, `edge_seek`, `seek_seconds`, `adaptive_boost`, `hidden_folders`, `filter_saved` |
| Per-type metadata and revisions | SQLite | `videos`, `snapshot`, `photos`, `photo_snapshot` |
| Photo settings | SharedPreferences | `include_photos`, `photo_folders`, `photo_blur`, `slideshow`, `slide_seconds` |
| Page modes and sources | SharedPreferences | `home_mode`, `feed_mode`, `home_sources`, `feed_sources`, `album_mode_<name>` |
| Sort order | `SharedPreferences` | `video_sort_order`, `feed_sort_order`, `liked_sort`, `liked_photo_sort`, `album_sort_<name>` |
| Media-management prompt shown | `SharedPreferences` | `prompted_manage_media` |

Schema version 4 adds private comments with an index by media key independent of catalog cleanup.

Schema version 3 adds a separate photo table, indices and revision. Upgrades from v1 and v2 run in the SQLite upgrade transaction. Numeric video keys remain unchanged. Photo keys use a `p:` prefix, keeping equal numeric IDs independent across likes, membership, caches and actions. The app uses the aggregate external video and image collections. Limited access bypasses persistent catalog snapshots.

Schema version 2 adds the history table and the pin flag to existing databases in place. On first database creation, Reel gallery imports `liked_video_ids` and `saved_video_collections` in the same transaction as the schema. The original preferences remain as a backup. Subsequent edits update individual SQLite rows. Missing videos are hidden from saved albums.

## Library and playback performance

- Each Android reader opens one MediaStore cursor per type, reads 60 items first, then reads batches of 512. Date, name and size views publish progressively. Random order waits for the complete list. The final sort applies filename case folding and date tie breaks, so positions can change as loading finishes.
- With full access on Android 11 or later, the app checks volume versions and generations on launch and resume. A matching snapshot avoids scanning MediaStore. On a single volume, changes trigger a generation query plus an ID check for deletions. The app rescans if a volume changes on a multi-volume device, the volume set changes or MediaStore resets. Limited access and older Android versions bypass the persistent metadata cache.
- Playback tries a MediaStore content URI first and falls back to a file if initialization fails. The current video loads before its neighbors. Swipe direction determines which neighbor loads first. Grid thumbnails share a 16 MiB encoded-byte cache.
- To measure on a phone, run `flutter run --profile` and record a cold launch, a warm launch, a sequence of fast swipes, and a return from the background. Compare time to first frame, frame timings and memory after repeated swipes. Automated tests use simulated player and MediaStore responses.

---

## Notes and Limitations

- Android only. There is no iOS, web, or desktop target.
- Only videos and opted-in photos indexed by Android's MediaStore are shown; the app does not crawl arbitrary folders.
- If Android requires permission to edit a video, Reel gallery requests access for that video on Android 10+ and retries after approval.
- The application ID is still `com.example.tiktok_video_gallery`; change it before publishing to a store.
- Release builds currently use the debug signing config from `android/app/build.gradle.kts`. Configure a proper release keystore before distributing builds.
- No license file has been added to this project yet.
