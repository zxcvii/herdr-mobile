# Design

## Context

See `proposal.md` for why. Current state that shapes the approach:

- `File options` (`app/lib/ui/features/files/file_viewer_screen.dart:172`) offers
  `Save to gallery` (video, `Gal.putVideo` → Pictures/herdr), `Share or save…`
  (any file), `Copy contents`, `Copy path`. The video/binary card repeats `Save`
  and `Share` (`file_viewer_screen.dart:429`, `BinaryView`).
- Sharing goes `FileCopyModel.share` → `PhotoExport.shareFile` →
  `share_plus` (`app/lib/data/services/photo_export.dart:96-157`), and
  `share_plus` already derives the MIME type from the staged path
  (`share_plus_platform_interface/method_channel_share.dart:63`,
  `lookupMimeType` from the `mime` package) — the sheet does not receive `*/*`
  for a named file, so no change is needed for the type, only a test that pins it.
- Copying goes `FileCopyModel.copy` → `RemoteFileStaging.fetch`
  (`app/lib/data/services/remote_file_staging.dart:44-131`): `remote_files/<sha1>`
  in the cache directory, 2 MB reads, `.part` renamed when whole, one file at a
  time, reused when machine, path, size and mtime match. It is also what the
  video player plays, so a save after playback copies nothing.
- Android platform channels live in `MainActivity.configureFlutterEngine`
  (`dev.herdrmobile/task`, `dev.herdrmobile/update`) and are wrapped in a
  fake-able Dart interface (`app/lib/data/services/apk_installer.dart:24-46`).
- `docs/ENGINEERING.md:789` records that this app has no native storage code and
  that the share sheet is the only way out.

## Goals / Non-Goals

**Goals:**

- Any file the viewer can copy can be kept wherever the person wants, with the
  pick going through Android's own UI, and with the same staged copy the share
  and the player already use.
- The new behaviour is testable without a device: the platform edge is one
  interface with a fake.

**Non-Goals:**

- Photos: the photo viewer keeps `Save to phone` = gallery (`Pictures/herdr`,
  `app/lib/ui/features/photos/photo_viewer.dart:191`).
- Remembering a destination folder across saves, multi-file saves, and iOS
  behaviour (its share sheet already offers "Save to Files").
- Writing through MediaStore so that a file lands in `Downloads` without a pick;
  that loses the explicit destination the principle "safe by construction"
  requires.

## Decisions

1. **`ACTION_CREATE_DOCUMENT` (Storage Access Framework), not MediaStore.**
   The picker is Android's own, works from Android 4.4 up with no storage
   permission, reaches every folder the person can write including SD cards, and
   `MediaStore`/`gal` cannot: `gal` writes only gallery albums.
   *Alternative:* `ACTION_OPEN_DOCUMENT_TREE` once, remember the tree with
   `takePersistableUriPermission`, then `DocumentsContract.createDocument` on
   later saves. Fewer taps on the second save, rejected for now: an unpicked
   destination on a new phone would be a silent save into a folder the person
   never confirmed, and the first landing should be the plain pick.

2. **Copy first, pick second, write third.** `FileCopyModel.saveToPhone` reuses
   `copy(stat)`, then asks the saver for a destination and writes the staged file
   into it.
   *Alternative A:* open the picker first and stream the download straight into
   the granted URI (no second disk pass, no download wasted by a cancel). Rejected
   because the picker would be held open for the whole download, the grant must
   outlive a link that may drop, and a failed download leaves a destination chosen
   for a file that never arrives.
   *Alternative B:* download first, then pick, then copy — chosen. The staged
   copy is usually already there (playback, an earlier share), a second save of
   the same file costs nothing, and the URI grant is used within one frame of the
   picker returning.

3. **A new channel `dev.herdrmobile/save` with two methods**, `pick` (suggested
   name → `ok`/`cancelled`/`noPicker`, plus the picked folder's display name; the
   type is `MimeTypeMap`'s answer for that name, so no Dart table is needed) and
   `write` (staged path + picked destination → `saved` or an error kind
   `noSpace`/`failed`), written on a background thread from the copied file. One
   round trip per method; no byte pump. `FlutterActivity` is a plain `Activity`,
   not a `ComponentActivity` (checked in the embedding jar), so the answer comes
   through `onActivityResult` with a private request code; the newer result
   registry is out of reach here.
   *Alternative:* an `EventChannel` streaming 2 MB pieces into the URI to avoid
   the second disk pass. Rejected for the first landing: a per-chunk protocol,
   main-thread writes, and cancel plumbing, for one disk→disk copy of the size
   the cache already tolerates. Revisit only if a 500 MB video's ~1 GB of free
   space proves to be a real complaint.

4. **The staged file outlives the save.** After a save, `remote_files` is not
   cleared; the next copy clears it, exactly as after a share
   (`remote_file_staging.dart:12-19`). A failed write deletes only the partial
   destination, so another try needs no download.

5. **Type and name come from the machine's file name.** The name is the staged
   file's name (`RemoteFileStaging._safe` already strip-separated it); the type
   is `MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)` in
   `MainActivity`, falling back to `application/octet-stream`, and the same
   `lookupMimeType` result `share_plus` computes on the share path. No new Dart
   dependency and no second mapping table beside `web_bridge.dart:494`'s
   server-side `_mime` (which types responses, not files sent out).

6. **One place to ask, two places to tap.** `FileSaver` (`phone_save.dart`) is
   the only platform edge; `file_viewer_screen.dart` puts the row in
   `File options` and in the video/binary card's action row, the same rows that
   already hold `Share`, so the two surfaces cannot drift. The labels become
   `Save to phone…` (new) and `Share…` (renamed), with a
   toast that names the folder the picked document sits in (a code-review finding:
   the picker answers with the document, not its folder) or nothing when the
   provider's ids do not name one. The photo viewer's gallery action becomes `Save
   to gallery`, because it said `Save to phone` while saving somewhere else: two
   words for two destinations, which "one of each, everywhere" forbids.

## Risks / Trade-offs

- [A ROM ships no document picker (`noPicker`)] → the saver maps it to words for
  the person and the staged copy stays; covered by a fake-channel test, since no
  such phone is at hand.
- [The URI grant must not be stale] → the write happens immediately after the
  picker returns, in the same activity, and a failure is reported rather than
  assumed done.
- [A big file needs its size free twice] (staged copy plus destination) → the
  out-of-space error names it, the partial destination is deleted, and the staged
  copy is reused on retry.
- [Cancelling the disk→disk write] → not offered in the first landing: it is a
  local copy with no radio involved, and a cancel in the middle would need
  partial-delete plumbing on top of the delete the failure path already does.
  If it is slow on a real phone, add it as its own change.
- [The activity result door] → `FlutterActivity extends android.app.Activity`, so
  `onActivityResult` (deprecated) is the only one, with a single pending result
  and a request code no plugin uses; `super` runs first so the embedding's own
  plugins still see theirs.
- [Hardware] → the owner ran the save path on a phone (2026-12-31) and it passes:
  picker, write and toast. Not watched on a device from here (`adb devices`
  empty): out-of-space, a second SD card, and a ROM without a file manager, which
  the fake-channel test covers instead.

## Migration Plan

No stored data, wire format or existing screen changes meaning: the new row is
additive. Rollback is deleting the row, the channel and `phone_save.dart`.

## Open Questions

- Should the picked folder's display name be shown in the toast, or is "Saved"
  enough when the picker already named the place? Answer during implementation
  from what `DocumentsContract` returns; either way the spec's "confirms the save"
  holds.
