# BPlayer user guide

## Albums

After verifying a Bilibili account, use **Discover** to add supported content to
your library. Production keeps library, player, settings, and backup navigation
behind this account gate. New local file imports are no longer supported.
Existing local chapters still play from their original files or saved offline
copies. Moving or deleting an original leaves the chapter unavailable if it
has no offline copy.

Albums are editable local snapshots. You can rename albums, reorder or remove
chapters, merge chapters without duplicating source identities, add bookmarks,
and select which chapter starts playing. Closing and reopening BPlayer preserves
albums, track order, bookmarks, and listening position; restoring a session
never starts audio automatically. In the player, open **Saved bookmarks**
(**已存书签**) to jump to a saved position or use a row's **Delete bookmark**
(**删除书签**) button to remove just that bookmark. Deleting a bookmark does not
seek, pause playback, or clear listening progress.
If deletion fails, the sheet keeps the bookmark and shows a localized error
above the scrolling list, so feedback stays visible even in long lists.
Use its delete button again to retry without closing the sheet.

The permanent **like** album (**喜欢** in Chinese) is always first in Library,
even when empty. Hearts on search results, individual preview/album chapters,
and the mini/full player add or remove one audio from it. For an unresolved
search result, BPlayer checks its chapters on demand: a single audio is liked
directly, while a multipart video opens the preview so you can choose individual
chapters. Use **Merge into existing album** in the preview for bulk additions.
Duplicate source chapters are stored only once.

Chapter action icons in import previews and compact album lists align to the
right beneath the chapter details, leaving titles and authors left-aligned.
The layout mirrors for right-to-left text direction.

The like album cannot be renamed, deleted, or source-synchronized. Its chapters
can be reordered or removed, up to the normal 500-chapter limit. It is additional
to the 200 regular albums. Likes persist in the verified account's local
workspace and backups; logout keeps them but another account cannot see them.
These hearts never send likes to Bilibili. Liking does not interrupt playback
or change another album's resume position.

For supported legacy local audio, a chapter's **Save offline** action copies the file
into BPlayer's app-private storage. **Offline** shows saved and pending items and
lets you remove copies. Local video remains referenced in place: audio extraction
and offline video copies are not currently supported.

## Listening history and playback order

**History** offers two views:

- **Albums** contains one recent-listening entry per album. **Resume listening**
  restores that album's last chapter and position using its current local chapter
  order. The same source in two albums has independent resume positions.
- **Timeline** contains successful listening sessions, newest first. Replaying a
  timeline entry resumes its saved track snapshot and position as a single-track
  queue rather than restoring its former album.

Choose **Sequential**, **Repeat album**, or **Shuffle** from album history or the
player. Sequential stops at the end, repeat wraps to the first chapter, and
shuffle visits every chapter before another cycle. Previous follows actual
listening order. Playback modes survive restart.

History is local and bounded to 200 album entries and 1,000 timeline entries.
Removing album history forgets album resume positions while preserving timeline
entries and playback-mode choices. Removing timeline history preserves album
resume. Neither action deletes albums, media, or bookmarks.

Deleting an album is different: it stops playback of that album, clears its queue,
and removes its album-owned resume and timeline records. Other albums remain
independent even when they contain the same source. Original media files are not
deleted.

The player displays the complete, lazily rendered queue and initially positions
it at the current chapter. **Show current chapter** returns to that position.
Conflicting transport controls are disabled during source loading and uncached
seeks. A failed operation stops native audio instead of leaving sound playing
behind a frozen display.

In fullscreen video, controls hide after five seconds without interaction.
Tap the picture or move the mouse to reveal them. Using a button or slider
restarts the timeout; controls stay visible while a gesture or speed menu is
active. Keyboard-focused controls and accessible navigation remain visible.
Selecting or dismissing the speed menu with the keyboard returns focus to its
button and keeps controls visible, even when the menu was opened with the mouse.
Double-tap the left or right side to seek backward or forward 15 seconds.

## Followed creators and local favorites

In **Discover**, submit a keyword, BV ID, or full supported Bilibili URL with
the search icon or Enter. Keywords open **Videos** by default. **Collections**
shows the public collections linked to matching videos. BPlayer keeps loaded
result pages for each keyword and tab for five minutes.

Open **Discover -> Following** to page through the signed-in Bilibili account's
following list. Select a creator to browse videos or playlists, then preview or
import selected chapters into a local album. Public creator pages linked from
search remain available while signed out, and Back restores the previous search
position.

Following shows the saved list immediately when available. It checks the first
page in the background on entry, at most once every five minutes. Scroll to
load and cache more creators, or use the sync icon to refresh immediately. The
name filter searches all creators cached for the signed-in account; Bilibili's
following endpoint does not accept a keyword. Switching accounts hides the old
account's list. BPlayer never changes following relationships unless you choose
**Follow** or confirm **Unfollow**.

Use the **Unfollow** button beside a creator in the following list to unfollow
without opening their page. Confirm the creator's name in the dialog. A
successful request removes that row and updates the count; a failed request
keeps the row and shows an error. Unfollowing does not remove local favorites
or imported albums.

You can browse another creator while a follow/unfollow request is pending.
Their follow status loads without a manual retry, but further relationship
changes stay disabled until the pending request finishes.
A successful change also clears an earlier follow-status read error for that
same creator; errors for another creator remain visible.

Star a creator to save a **Local favorite** on this device. Local favorites are
separate from Bilibili following relationships, survive logout and account
changes, and are limited to 200 creators. Unstar a creator to remove it.

## Bilibili album source sync

Complete Bilibili imports store a typed source identity and a full upstream
snapshot, including chapters excluded during selection. Older albums without
that provenance remain local-only; BPlayer never guesses their origin from a
chapter.

Use **Preview source sync** from album options to compare additions, missing
chapters, metadata, and source ordering with the last confirmed snapshot.
Canceling changes nothing. Applying a preview can append new chapters and update
metadata that you have not edited locally. Local titles, chapter edits, order,
additions, and exclusions are preserved by default. Removing missing chapters
and adopting source order are explicit choices.

Source sync is never automatic. It does not run at startup or on a timer, and it
does not persist playback URLs. Applying a sync leaves an active playback queue
on its existing snapshot; deliberately start the album again to adopt the new
saved version.

Incomplete, truncated, inaccessible, or ambiguous source reads cannot advance
the baseline or delete chapters. Fetches are bounded to 100 videos and 500
expanded chapters.

## Streaming recovery

Transient Bilibili network failures during loading, seeking, or playback are
retried up to three times, waiting 2, 4, then 8 seconds before requesting a fresh
stream URL. Recovery retains the chapter position and playback mode. After
30 seconds of uninterrupted playback progress, the retry allowance resets so a
later interruption can recover too. Pausing, stopping, or closing the player
cancels a pending retry.

If recovery is exhausted, the player stops with an error; press **Play** to
try again. Login, content access, and Bilibili risk-control errors are not retried
automatically.

## Cache and offline storage

**Offline** measures artwork memory, incomplete downloads, and saved audio on
entry. **Clear cache** evicts artwork and removes incomplete
download files and recovery records after confirmation. It does not remove saved
audio, albums, local favorites, history, credentials, or original imported
files.

Only one offline transfer runs at a time, with a queue of at most 200 items.
Saved audio is bounded by available device storage and can be removed
individually. An active transfer blocks cache cleanup, and the copy selected in
the player cannot be removed until another chapter is selected.

Bilibili offline audio requires a fresh affirmative permission result for the
exact chapter. Playability alone never grants offline rights. Protected, paid,
preview, region-restricted, or ambiguous cases remain unsupported. BPlayer does
not bypass provider restrictions.

## Appearance, navigation, and car mode

**Settings -> Appearance** lets you use the system brightness or choose light
or dark for Still Current. Choose **Sunset Tide** for a separate dark theme
with midnight blue surfaces and coral controls, independent of system brightness.
Existing brightness preferences are kept; saved
selections for the retired color palettes are no longer used.

Navigation is Library, Discover, Offline, History, then Settings in compact and
desktop layouts. BPlayer starts in Library. Compact layouts use an immersive
player page and a separate full-length queue; desktop uses bounded browsing,
player, and queue panes. Resizing preserves playback navigation and the active
browsing destination.

The car icon opens **Simple car mode** immediately. This mode provides a static
cover, title, progress, and large play/pause, previous/next, and 15-second
controls. It contains no library editing or video. It does not detect driving,
keep the screen awake, or provide Android Auto or CarPlay certification. Set it
up while parked and prefer headset or vehicle controls while driving.

## Backup and restore

Open **Settings -> Backup and restore** to export a versioned JSON archive or
import one through the platform file picker. Older `.bplayer-backup` files remain
readable.

Backups contain albums and chapter order, source-sync baselines and exclusions,
creator favorites, bookmarks, album resume positions, playback modes, and
bounded listening history. They exclude credentials, cookies, cloud tokens,
offline files, cached artwork, local media paths, and device preferences.

Archives are not password-encrypted and contain personal listening history.
Store them privately and restore only files you trust. SHA-256 detects accidental
corruption but does not authenticate an untrusted archive. Exports and imports
are limited to 32 MB.

Restore is replace-on-next-launch rather than a live database swap. The current
player continues uninterrupted, and you can cancel before restarting. Startup
validates the complete archive and replaces allowed tables in one transaction
while retaining one pre-restore recovery copy. Original media is never deleted,
and restored libraries do not inherit old download-path associations.

## Account continuity and privacy

BPlayer validates its saved Bilibili session before opening an account workspace.
A network failure on cold startup leaves the login gate closed with an explicit
retry action. Maintenance runs on foreground resume and before authenticated
provider use; it does not use periodic background keepalive timers.

Provider revocation, security policy, or long inactivity can require QR login
again. Each verified account owns a separate local directory for its library,
history, preferences, offline state, and staged restore. Logout stops playback
and transfers and unloads that workspace without deleting it. Signing back into
the same account restores it; another account cannot browse it. Older unowned
root-level application data is not automatically attached, migrated, or deleted.
An explicitly selected backup can be imported into the active account.

Each device stores credentials independently in platform secure storage. Backups
never transfer credentials. Logout clears BPlayer's local session rather than
signing out every device.

## Language

English is the default, including on Chinese-language systems. Use
**Settings -> Language** to choose English or Simplified Chinese. The explicit
choice is saved and restored before the main screen appears. User-created titles,
imported source metadata, and original media are not translated.
