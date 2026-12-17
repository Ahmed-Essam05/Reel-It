# Reel gallery UI simplification

**Status** — Implemented. Manual checks on Android 11 and newer are pending.

## Goal

Give photos and videos more screen space and make controls easier to find. Keep frequent actions visible, put occasional actions in menus, and group lasting preferences in Settings. Preserve all existing features and user data.

## 1. Settings

Replace the long settings list with four categories. Each row opens a separate page and uses a recognizable icon, a short label and a trailing chevron.

| Category | Controls |
| --- | --- |
| Playback | Playback speed, Continue watching |
| Gestures | Double-tap seeking, seek duration, adaptive speed boost |
| Photos | Include photos, photo background, auto slideshow, slideshow duration |
| Library & Privacy | Hidden folders, included photo folders, Apply to likes and collections |

Keep **Include photos** easy to find. While it is off, hide the remaining photo-specific preferences and media-type selectors.

Remove the duplicate Home and Feed sort and media-type controls from Settings. Keep those choices on their respective pages and preserve each page’s saved preferences.

## 2. Feed

Keep four actions in the right-hand column, in this order.

1. Like
2. Save
3. Share
4. More (⋯)

Keep mute at the top for videos. Replace the three media-type buttons with one compact dropdown showing the current choice, **All ▾**, **Videos ▾** or **Photos ▾**.

Open a bottom sheet from **More** with the following actions.

- Info
- Rename
- Delete
- Playback speed for videos
- Set as wallpaper for photos
- Sort
- Photo source filters in Photos and All modes

Show only actions that apply to the current item and viewer. Keep deletion confirmation in place. Preserve existing gestures, playback controls, zoom and manual fullscreen behavior across swipes.

## 3. Home

- Keep the gallery title, Search icon and Settings gear in the header.
- Expand the search field when the user taps Search.
- Combine sorting, date filters and photo sources in one **Filter & Sort** bottom sheet.
- Use the same compact media-type dropdown as Feed.
- Move Watch History to Saved.
- Keep Continue Watching as a small, dismissible card. Dismissing it should leave history and playback positions intact.

Keep the three-column grid. Tapping an item should open the current filtered and sorted results. Returning should restore the grid’s scroll position.

## 4. Saved

- Keep Liked Videos and Liked Photos above custom collections. Hide Liked Photos when photos are off.
- Add a Watch History shortcut that opens the existing history view.
- Keep the collection grid and pinned collection ordering.
- Move Pin, Unpin and Delete Collection into a long-press menu on custom collection cards. Preserve the confirmation step and keep device files intact.
- Reuse Home’s dropdown and **Filter & Sort** design inside albums where applicable. Preserve independent album preferences and keep Home and Feed source filters separate from Saved.

## 5. Visual consistency

- Use consistent icon sizes, spacing and alignment across all three tabs.
- Use softer dark surfaces and rounded bottom sheets for menus.
- Reserve pink accents for active selections and important actions.
- Remove redundant captions beneath familiar icons. Retain accessible labels and tooltips for icon-only controls.

## Scope and checks

Focus on UI and navigation. Leave the playback engine, database and media indexing unchanged wherever possible. Preserve offline operation, existing media permissions, likes, collections, history and saved settings.

Before shipping, verify that every relocated action is reachable with photos both enabled and disabled. Check that users can still sort Home and Feed independently, return to the same grid position, access history from Saved and use fullscreen without hidden controls intercepting gestures.
