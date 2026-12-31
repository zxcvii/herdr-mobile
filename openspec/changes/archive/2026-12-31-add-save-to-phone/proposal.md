# Proposal

## Why

A person who opens a file on a machine has no way to keep it in a folder of their
choosing on the phone. `Share or save…` opens Android's share sheet
(`app/lib/ui/features/files/file_viewer_screen.dart:180`), which lists only apps
that register `ACTION_SEND`; stock Android's Files app registers none, so no
"save to a folder" row exists. The only destination the app can guarantee today
is the gallery, and only for a video. `docs/ENGINEERING.md:789` states the gap:
saving into Downloads would need native code this app does not have.

## What Changes

- **Save to a folder the person picks.** A new `Save to phone…` row in the file
  viewer's `File options` (and next to `Share` on the video/binary card) opens
  Android's own document picker (`ACTION_CREATE_DOCUMENT`), starting at
  Downloads, and writes the file there under its machine name. A narrow new
  platform channel in `MainActivity` does the pick and the write; no new
  dependency.
- **The picker opens onto a complete file.** The copy is staged first with the
  existing `FileCopyModel.copy` / `RemoteFileStaging` path (progress shown, a
  copy of the same size and time reused), so the destination is used only
  immediately after the picker returns and never points at a partial file.
- **The share row stops pretending to save.** `Share or save…` becomes `Share…`
  now that saving has its own row. No wire format or stored data changes.
- **The shared file keeps its identity.** The file is handed to the share sheet
  under its machine name with the MIME type derived from that name (`pdf` →
  `application/pdf`, unknown → `application/octet-stream`); a test pins it.
- Out of scope: the photo viewer (a picture's destination stays
  `Pictures/herdr`), batch saving, remembering a destination folder, iOS.

## Capabilities

### New Capabilities

- `file-export`: what the person can do to keep a file from a machine on the
  phone — choosing a destination folder, the copy that comes first, the name and
  type the file travels with, and what the app says when the phone cannot write.

### Modified Capabilities

None; no capability exists yet (`openspec list --specs` is empty).

## Impact

- `app/lib/ui/features/files/file_copy_model.dart`: a `saveToPhone` path beside
  `share` and `saveVideo`, sharing the one copy and `handing` state.
- `app/lib/data/services/phone_save.dart` (new): a `FileSaver` interface so the
  viewer can be tested without a platform channel.
- `app/android/.../MainActivity.kt`: one more `MethodChannel`
  (`dev.herdrmobile/save`) using an `ActivityResultLauncher` and a writer thread,
  following the `dev.herdrmobile/update` pattern (`apk_installer.dart`).
- `app/lib/ui/features/files/file_viewer_screen.dart`: the options sheet, the
  video/binary card action row, and the toasts.
- Tests: `app/test/file_copy_test.dart`, `app/test/files_screens_test.dart`,
  new `app/test/phone_save_test.dart` (fake channel).
- Docs: `docs/GUIDE.md` ("Viewing"), `docs/ENGINEERING.md:789` (the "no native
  code" claim), the `CHANGELOG.md` Unreleased bullet.
- No new dependencies, no storage permission, no migration.
