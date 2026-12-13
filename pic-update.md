# Reel gallery • Optional photo support

## Assignment

Implement this update end to end in the existing Android Flutter app. Use this document as the product brief, including the acceptance checks at the end. Read the working tree and README first. Preserve existing work, including untracked source and tests. Implement the feature, update the README, run the checks, and report the results and any remaining device limitations.

**Reel gallery stays video-first.** A new or upgrading user gets the existing offline video experience until they turn on **Include photos**. Keep the Home, Feed and Saved tabs, dark styling, pink accents, existing animations and local storage. Keep network access, accounts, analytics and cloud services out of scope. Use indexed device media only.

A user should be able to browse **All** by newest on Home, watch **Videos** in random order on Feed, and save a picture and a clip to the same trip collection. Liking them puts each in its own built-in album. Switching off photos hides the picture everywhere. Switching photos back on makes that picture available in both its collection and Liked Photos again.

## 1. Settings and permission flow

Add a gear button on Home that opens Settings. Persist preferences locally. Settings and the controls on each page edit the same values, so changing either updates the other immediately.

| Setting | Initial value | Behavior |
| --- | --- | --- |
| Include photos | Off | Master switch for photo discovery and display |
| Home media type | Videos | Videos, Photos or All |
| Feed media type | Videos | Videos, Photos or All |
| Home sort and Feed sort | Date on fresh install | Independent choices. Seed both from the legacy sort on upgrade |
| Included photo folders | All | Global selection of actual device folders |
| Photo background | Blurred | Blurred or Black for landscape photos |
| Auto slideshow | Off | Optional timed advance in photo feeds |
| Slideshow duration | 5 seconds | User-adjustable positive interval |

Hide photo-only settings and all media-type selectors while the switch is off. Keep the gear, the master switch and the independent sort controls accessible.

- **Off at launch** — Keep the existing video permission flow. Never request image access, query image rows, start photo decoding or warm photo caches, even if Android already grants access. Keep Saved, counts, covers, empty states and actions video-only.
- **Turn on** — Check image access and request it only if needed, from the explicit user action. On success, load accessible photos progressively. Keep Home and Feed on Videos until the user selects otherwise. A photo loading error must leave videos usable and offer a retry.
- **Denied or cancelled** — Leave the switch off if no image access was granted. Explain briefly and offer an appropriate retry or Open App Settings action. Avoid repeated automatic prompts. Never block accessible videos on photo access.
- **Limited access** — Display only accessible items. Indicate limited access in Settings and let the user change the selection. Distinguish a selection with no photos from a permission failure.
- **Turn off** — Immediately return media selectors to Videos. Stop photo loads, slideshow and prefetch. Ignore stale async results, invalidate photo catalog caches and evict app-held photo previews. Refresh open routes, including inactive tabs, covers and counts. Exit a photo-only viewer safely. Preserve user files, likes, collection membership, sort and photo preferences. Turning off this app feature does not revoke Android permissions.
- **Resume or permission change** — Recheck actual access by type before showing cached content. On loss of photo access apply the same visibility and cleanup rules, offer recovery and keep accessible videos working. Avoid treating missing or unselected items as deleted. Where only one type remains available, do not show inaccessible files.

Keep legacy storage access for API 32 and below. On API 33+ add `READ_MEDIA_IMAGES` alongside the existing `READ_MEDIA_VIDEO` declaration. Scope runtime requests to the user action. Handle API 34+ selected media and reselection with `READ_MEDIA_VISUAL_USER_SELECTED`. Verify the installed `photo_manager` behavior for each scope. Use the Kotlin bridge where needed. See [Android's partial photo and video access guide](https://developer.android.com/about/versions/14/changes/partial-photo-video-access).

## 2. Home, Feed and sorting

- Keep the three-column Home grid. Show **Videos / Photos / All** as tap targets on Home and at the top of the main Feed when enabled. Keep controls clear of sound, sort, back and system insets. Use vertical scrolling for grids and vertical paging for every viewer, including albums. No horizontal paging, grouped photo posts or swipe-to-change-mode gestures.
- **All** interleaves both types according to one sort across the selected items. Date sorts newest first, Name sorts A–Z case-insensitively, Size sorts largest first and Random shuffles. Keep existing tie breaks and stable item identity. A like, rebuild, rename or refresh must not reshuffle the feed. Retain surviving items in shuffle order and insert new ones without disturbing them.
- Persist Home and main Feed mode, sort and photo source selections independently across launches. Remember the position for each mode within each page during the session. Restore by asset identity when possible. Use a nearby valid item if the original disappears. Changing sort on one page must not reorder another.
- Keep filename search and existing Home date filters for both types, including Today, Last 7 Days, Last 30 Days and custom range. Update headings, counts, search hints, loading, errors and empty states to match the selection. Offer to clear active filters when there are no matches.
- A grid tap opens a vertical viewer at the tapped item using **exactly that grid's filtered, sorted results**. Home and album viewers must leave the main Feed's mode, sort and position alone. Back returns to the same grid and scroll position. Keep open viewers synchronized after edits, removals and permission changes.

### Photo sources

Provide a multi-select filter on Home and Feed in Photos and All modes, with Apply and Reset. Include **Camera, Screenshots, Downloads, WhatsApp, Telegram and Other folders**. Start with all selected. Match normalized, case-insensitive folder segments or bucket names, including common variants such as `DCIM/Camera`, `Pictures/Screenshots`, `Download` and `Downloads`. Use folder metadata where relative paths are unavailable. Put unknown sources in Other. Provide actual folder names in Settings so unusual device layouts remain usable.

Apply the global included-folder selection to photos throughout the app. Within that selection, combine checked categories by union, then intersect with the current page's other filters. Photo filters never remove videos from All. A page's local filters never hide entries from Saved. Excluding a folder preserves its likes and memberships.

## 3. Viewer behavior

Use one vertical feed shell with separate photo and video renderers. Reuse the heart animation, action column, save sheet and shared metadata UI. Each photo occupies one page and stays there until a swipe or enabled slideshow advances it.

| Input | Photo | Video |
| --- | --- | --- |
| Single tap with controls visible | Enter persistent fullscreen | Pause or resume |
| Single tap with controls hidden | Restore controls | Pause or resume while keeping controls hidden |
| Two-finger tap | Keep the single-tap photo gesture | Toggle fullscreen |
| Double tap | Like once with heart burst | Like in the center, seek by the configured interval at the edges when enabled |
| Heart button | Toggle like | Toggle like |
| Vertical swipe at normal scale | Previous or next item | Previous or next item |
| Pinch and drag | Zoom and pan | Preserve current behavior |
| Long press | Open quick actions | Use the existing adaptive speed boost when enabled, then restore prior state |

### Persistent fullscreen

Share the existing manual fullscreen state across both media types. A photo tap hides the header, media selector, caption, buttons, back button, bottom navigation and Android status and navigation bars. Only the media and its background remain. Hidden controls must not intercept gestures.

**The state survives every swipe**, including photo → video → photo, slideshow advances, loading, list refreshes and like updates. Restore controls with a single tap on a photo or a two-finger tap on a video. A double tap may briefly animate the heart. A requested sheet may appear temporarily. Neither exits fullscreen. Do not let a timer, page change or completed player initialization reveal controls. Keep Android's normal transient edge gestures available. Restore normal system UI when leaving the viewer and reapply the active viewer's state on return. See [Android immersive mode](https://developer.android.com/develop/ui/views/layout/immersive).

Keep visibility manual for photos and videos. Preserve playback looping, swipe-away pause reset, mute, scrubber and frame preview, hold-for-speed, retry and foreground handling. Pause the outgoing video immediately when a photo becomes current. Never play audio behind a photo. Show sound, speed, duration, seek and pause controls only for videos.

### Rendering and zoom

- Fit the complete, correctly oriented image without cropping or stretching. For landscape images, fill the remaining area with a darkened, blurred, low-resolution copy behind the sharp image, or black per Settings. Keep the foreground sharp and the background stationary during zoom.
- Pinch around the focal point, pan smoothly within bounds and settle smoothly back to fit at minimum scale. While pinching or zoomed, pan the image without paging. At fit scale allow one-finger vertical paging again. Prevent accidental taps, likes and page jumps during gesture transitions. Reset zoom per item.
- Decode near screen resolution first. Request finer detail on zoom within a memory budget. Keep a small window of nearby previews, cancel or ignore obsolete requests and release large images offscreen. Handle corrupt or missing media with a retry or skip path.

### Slideshow

Keep the screen awake during active slideshow playback as well as active video playback. Coordinate both through the existing screen-on bridge. Release it when neither is active. Pause the slideshow while touching, zoomed, showing a sheet, off-tab or backgrounded. Resume with a fresh interval when eligible. Cancel timers on disposal, disabling photos or changing the list. Never reveal manually hidden controls.

The **proposed default** limits automatic advance to photo-only viewers, including Liked Photos and collections filtered to Photos. Start timing when the image is ready. Advance vertically and stop at the end. Leave All on manual paging so videos retain their normal looping behavior.

## 4. Saved and file actions

- Pin **Liked Videos** and **Liked Photos** before user-created collections, each with its own cover, visible count, empty state and persisted sort. Hide Liked Photos when photos are off. Neither built-in album can be deleted. Use stable internal album identities independent of display names.
- Use one heart interaction. Route likes by actual asset type even in All or a mixed collection. Unliking removes only the like. The save sheet manages custom collections independently.
- Every custom collection, including existing ones, accepts both types together without a creation-time type choice. Give each its own persisted Videos / Photos / All filter and sort. Default to All when photos are available. Use neutral item counts for mixed albums. Derive covers and counts from visible, accessible members. Keep empty collections usable.
- Preserve create, save to multiple collections, remove from this collection and delete collection. Deleting a collection leaves device files and likes intact. Reserve built-in names for new collections case-insensitively. Preserve and distinguish any preexisting custom album with a colliding name.
- Keep long-press selection on grids, with Info for one item and bulk actions for Share, Save, Delete, Remove from collection or Unlike where applicable. Keep Info, Share, Save, Like/Unlike and Delete available in the viewer. Preserve hidden-folder filtering and the Saved exception. Keep liked badges on grid thumbnails and duration badges only on videos.
- Photo Info shows filename, date, folder, resolution, size and format, with Rename and **Set as wallpaper**. Preserve the original extension, dotted names and Arabic/RTL input. Refresh metadata, affected sort order and open viewers after rename.
- Use Android's [WallpaperManager.getCropAndSetWallpaperIntent](https://developer.android.com/reference/android/app/WallpaperManager#getCropAndSetWallpaperIntent(android.net.Uri)) with a readable photo content URI. Let the user preview, crop, apply or cancel in the system UI. Handle unsupported devices and unavailable images gracefully. Never overwrite the original or claim success on cancellation.
- Use the correct image or video URI and MIME type for native sharing and edits. Preserve the current media-management flow. Require in-app confirmation for device deletion and honor Android approval or cancellation. Do not retry a cancelled operation through a different deletion path. Only after confirmed success, remove that exact asset from the catalog, caches, likes, memberships and open views. Advance safely or close an empty nested viewer.

## 5. Implementation map

This brief assumes the working tree with the SQLite and catalog performance update, including files that may still be untracked. If you receive a different revision, check which pieces already exist and adapt the plan to that revision. The paths below describe the starting code. Names may change during the refactor.

| Area | Files and changes |
| --- | --- |
| Shell and settings | `lib/main.dart`, `lib/services/sort_store.dart`, `lib/pages/permission_gate_page.dart`. Extend the existing catalog, independent Home and Feed views, Settings page and playback preferences. Keep nested navigation and tab lifecycle intact. |
| Catalog | `lib/services/video_library_service.dart`, `catalog_source.dart`, `video_index.dart`, `thumbnail_cache.dart` in the same directory. Generalize the native and fallback paths. Remove the hardcoded video `typeInt: 2` in row conversion. Carry kind, raw ID, URI or volume where applicable, MIME, folder, dimensions, dates and bytes. |
| Persistence | `lib/services/library_database.dart`, `likes_store.dart`, `collections_store.dart`. Upgrade SQLite safely and retain incremental writes. |
| Home and Saved | `lib/pages/home_page.dart`, `saved_library_page.dart`, `album_videos_page.dart`. Replace the single liked-album boolean with explicit album identities. Pass the correct list into nested viewers. |
| Feed | `lib/pages/video_feed_page.dart`, `lib/widgets/video_feed_item.dart`. Add a photo renderer, share actions and preserve manual visibility. Review `_onPageChanged`, `_toggleFullscreen`, lifecycle callbacks and `_syncControllersAround`. |
| Widgets | Under `lib/widgets/`, adapt `video_grid_tile.dart`, `video_info_sheet.dart`, `save_collection_sheet.dart` and `sort_order_sheet.dart`. Update user-facing video-only wording where needed. |
| Android | `android/app/src/main/AndroidManifest.xml` and `android/app/src/main/kotlin/com/example/tiktok_video_gallery/` containing `CatalogReader.kt` and `MainActivity.kt`. Update discovery, ID reconciliation, sizes, rename, delete, share and wallpaper. Keep frame extraction video-only. |

### Data integrity and performance

1. Use a stable media key that distinguishes photo and video IDs. Include volume identity if necessary for the chosen query scheme. Keep raw platform IDs separate. Use the same key in indexes, caches, pending requests, widget keys, likes, album members, current positions and action callbacks. A photo and video with the same numeric ID must remain independent.
2. Migrate the current version 2 `reel_it.db` transactionally, supporting upgrades from version 1 as well. Preserve history and pins. Treat old likes and members as videos. Preserve albums, order and empty albums. Rebuild disposable metadata if needed. Handle fresh installs and the existing one-time import from `liked_video_ids` and `saved_video_collections`. Never re-import old preferences over SQLite edits. Seed missing Home and Feed sort preferences once from `video_sort_order`.
3. Scope catalog snapshots and delta reconciliation to the accessible media types. A video-only snapshot cannot satisfy a newly enabled photo query. Never reuse a full-access snapshot for limited access. A video ID check must never prune photos. Handle volume resets, permission changes and in-flight refreshes without reintroducing hidden media. Guard against stale results when switching modes rapidly.
4. Preserve progressive loading, the first 60 items then batches of 512, cached size sorting, generation checks, the 16 MiB encoded thumbnail cache and lazy Saved covers. Avoid rescanning the library for each view. Keep the native cursor serialized or isolate concurrent scans. Preserve the `photo_manager` fallback for each allowed type.
5. Keep the previous/current/next player window bounded to three pages. Only video pages may create controllers. Prioritize visible media, preload neighbors by swipe direction and release stale resources. Preserve content URI playback with file fallback. Never pass a photo into the video player or frame extractor.

## 6. Acceptance and handoff

Extend the current tests in `test/widget_test.dart`, `test/feed_lifecycle_test.dart`, `test/library_database_test.dart`, `test/library_loading_test.dart` and `test/performance_test.dart`. Add focused suites as needed. Keep existing regression coverage, updating assertions for deliberate UI changes.

- [ ] Fresh install and upgrade both start video-only. Verify zero image requests or indexing while off, including after restart with Android image access already granted.
- [ ] Test opt-in, denial, partial selection, reselection, revocation, disable during scanning and re-enable. Check inactive routes, thumbnails, counts and covers for stale photos.
- [ ] Upgrade populated v1 and v2 databases and test legacy import separately. Reopen twice. Verify likes, names, memberships, sort migration, colliding album names and equal numeric photo/video IDs.
- [ ] Set Home to All by Date, Feed to Videos by Random and a collection to Photos by Name. Change sources, search, open a filtered item and return. Check isolation, position restoration, stable shuffle and persisted settings.
- [ ] Like one photo and one video, save both to one album, disable photos and re-enable. Verify both Liked albums and the mixed album. Test unlike, remove, rename, cancelled deletion and successful deletion separately.
- [ ] Hide controls on a photo, swipe across video and photo pages, wait beyond five seconds, double tap and swipe again. Controls remain hidden until a single tap on a photo or a two-finger tap on a video. Verify normal video tap behavior afterward and restored system bars on exit.
- [ ] Test zoom versus paging, both backgrounds, landscape and portrait images, very large files, unavailable files, slideshow timing, interruptions and screen timeout restoration.
- [ ] Exercise true Android permission, sharing, wallpaper, rename and delete flows on available devices or emulators, covering legacy storage, API 33 and API 34+ where possible. Use disposable test files. Check cancellation and unsupported handlers.
- [ ] Profile cold and warm startup, fast mixed swipes, repeated zoom and tab/background transitions. Compare with the video-only baseline. Check memory, dropped frames, controller count, audio leakage and cache isolation.

Run from the repository root with the Flutter and Android toolchains configured. Format changed Dart files before the checks.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

Update `README.md` with opt-in behavior, permissions, gestures, settings, storage migration and tests. Report changed areas, commands and outcomes, device coverage, any unverified behavior and the APK path if built. Distinguish simulated checks from on-device results.
