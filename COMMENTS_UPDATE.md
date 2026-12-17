# Reel-It photo and video comments

**Status** — First version implemented. Manual Android checks pending.

## Goal

Let me leave private notes on a photo or video and find them again wherever I open that item. A note can describe the whole clip or link to a specific moment. Everything works offline on Android 11 and newer, with no account, server or extra permissions.

## Opening comments

Add a speech bubble between Like and Save in the viewer. The action order is **Like → Comments → Save → Share → More**. Show the count under the bubble only when there are comments. Give the button an accessible label such as “Comments, 3 comments” or “Add the first comment”.

Use the same thread in Feed and in viewers opened from Home, search, date results, Watch history, Liked Videos, Liked Photos and custom collections. Show the button on both photos and videos, including in mixed feeds. It hides with the other controls in fullscreen.

## A TikTok-style comment sheet

Keep the current photo or video visible above a **white bottom sheet** that opens to roughly 65% of the screen. Fit the media into the remaining space without stretching it. Keep it playing if it was playing and paused if it was paused. Pause photo slideshows while comments are open and resume with a fresh interval after closing. Hide the viewer action column while the sheet is open.

```text
│             Video playing              │
│                                        │
╭────────────────────────────────────────╮
│                  ━━━━                  │
│              3 comments             ×  │
│                                        │
│  ◉  You   Pinned                       │
│     Try this recipe on Friday.         │
│     2 days ago                         │
│                                        │
│  ◉  You                                │
│     00:34  This is how he folds it.    │
│     10 min ago                         │
│                                        │
│  ◉  You                                │
│     Use less salt next time.           │
│     Yesterday                          │
│                                        │
│────────────────────────────────────────│
│  ◉  [ Add a comment…          ◷ ]  ↑   │
╰────────────────────────────────────────╯
```

- **Header** — Rounded top corners, a subtle drag handle, a centered count and a close button on the right. Use “1 comment” for a single note.
- **Rows** — Use a small circular local avatar, a muted “You” label, dark comment text and a smaller gray relative date. Keep rows on one continuous white surface with spacing between them. Use a small pin label for pinned notes and a distinct tappable color for timestamps.
- **Order** — Show pinned comments first, then the rest. Within each group, show newest first. Editing a comment keeps its original position.
- **Empty state** — Show “No comments yet” and “Leave a private note on this video.” Use “photo” on photos. Keep the composer available without automatically opening the keyboard.
- **Composer** — Anchor a light gray rounded text field to the bottom with the avatar, a clock button and a pink send arrow. Keep the header and composer in place while the comments scroll. Respect the keyboard and Android navigation area.
- **Gestures** — Drag up to expand. Drag down from the handle or the top of the list to dismiss. The × button closes the sheet. Android Back hides the keyboard first, then closes the sheet. Scrolling comments must never swipe to another video.

## Writing a note

1. Tap **Add a comment…** and type. Support multiline text, emoji, Arabic and right-to-left input. Disable Send for blank text and while saving.
2. On videos only, optionally tap the clock to capture the current playback position. Show it as a removable chip in the composer. Freeze that time even if the video keeps playing.
3. Tap Send. Once the local save succeeds, clear the composer, reveal the new comment and update both counts immediately. On failure, keep the draft and offer Retry.
4. Tap a saved timestamp such as **00:34** to seek directly to that moment. Use **1:02:03** for longer videos. Keep the sheet open so the note stays visible alongside the video. Preserve the play or pause state.

## Managing comments

Long-press a comment to open its action menu. Make the same actions available to screen readers.

| Action | Behavior |
| --- | --- |
| Edit | Load the text and optional timestamp into the composer. Allow changing or removing the timestamp. Cancel leaves the saved note untouched. |
| Copy text | Copy the comment text to the clipboard. |
| Pin / Unpin | Move the note into or out of the pinned group without changing its original date. |
| Jump to timestamp | Show only for timed notes. Use the same behavior as tapping the timestamp. |
| Delete | Ask for confirmation. Remove only that comment and update the count. |

## Keeping notes attached

Use the existing local SQLite database. Add a comments table through a version 4 migration and include it in fresh installs. Store a unique comment ID, the existing media key (numeric for video and `p:`-prefixed for photos), text, creation and edit times, optional playback position in milliseconds and pin state. Index by media key for fast counts and thread loading.

- Bind the sheet and every write to the media key captured when the sheet opened. Never use a filename, grid position or collection name as the identity.
- Keep notes across restarts, app updates, sorting, hiding and unhiding folders, clearing watch history, unliking and changing collection membership. A rename that preserves the media key keeps the thread.
- Keep comments independent of the disposable media catalog. Rescanning, losing permission or temporarily losing access to a file must never delete notes. Never attach them to a different file just because its name matches.
- Store notes privately in the app. Sharing the item shares only the original file.

**Persistence limit** — This version relies on the device's media identity and local app data. A move or reimport that changes the media key can break the link. Clearing app data, uninstalling or moving to another phone can lose the notes. The comments are not embedded in the file.

## Acceptance checks

- Write a note in Feed, reopen the same video from a collection, restart the app and verify the same text and count. Check that a different video with the same filename has a separate thread.
- Confirm a photo and video with the same ID have separate threads. Check that photos have no clock or timestamp actions.
- Capture a timestamp while playing, wait before sending, then tap the saved time. Verify it seeks to the captured moment. Repeat while paused.
- Exercise edit, copy, pin, unpin and both cancellation and confirmation of deletion. Check counts at zero, one and multiple comments.
- Verify a database upgrade preserves existing likes, albums, history and settings. Check that a catalog rebuild leaves comments intact.
- Check the sheet on a small phone with the keyboard open, large text, long comments and Arabic input. Verify dragging, Back, fullscreen and switching between videos and photos.

## Scope boundary

Keep this release focused on private photo and video notes. Comment search, smart albums, custom profiles, backup and transfer, replies and comment reactions are outside this update.
