# Tasks

## 1. The platform edge

- [x] 1.1 Add channel `dev.herdrmobile/save` in `MainActivity.configureFlutterEngine`
      with `pick` (`name`): opens `ACTION_CREATE_DOCUMENT` (Downloads first,
      `CATEGORY_OPENABLE`, type from the name's extension) and answers through
      `onActivityResult` with the destination and its display name, `cancelled`,
      or `noPicker`; verified by
      `JAVA_HOME=… ./gradlew :app:compileDebugKotlin` (BUILD SUCCESSFUL).
- [x] 1.2 Add `write` on the same channel: copy the staged path into the granted
      URI on a background thread, delete the partial destination on any failure,
      and reply `saved`, `noSpace` (ENOSPC) or `failed`; verified by
      `./gradlew :app:compileDebugKotlin` (BUILD SUCCESSFUL). The write itself is
      a disk-to-disk copy behind one method, so nothing of it is reachable from a
      Dart test without a device.
- [x] 1.3 Add `app/lib/data/services/phone_save.dart`: a `FileSaver` interface
      (`Future<SaveResult> saveToFolder(File staged, {required String name})`) and
      the Android implementation mapping method names, `PlatformException` and
      `MissingPluginException` to words for the person; verified by
      `app/test/phone_save_test.dart` (fake `MethodChannel`): saved, cancelled,
      noPicker, noSpace, an unknown message, a non-`saved` answer, a missing
      channel and another platform.

## 2. The viewer's save path

- [x] 2.1 Add `FileCopyModel.saveToPhone(RemoteStat)` beside `share`/`saveVideo`,
      reusing `copy(stat)` for the staged copy and the one `handing` state, and
      returning `SaveResult` (save, folder, or why not); verified by
      `app/test/file_copy_test.dart`: the copy is reused, a cancelled copy never
      reaches the saver, a failed copy keeps its words and the picker stays shut,
      a failed write keeps the copy, and the folder is named back.
- [x] 2.2 Put `Save to phone…` in `File options` and in the video/binary card's
      action row (dimmed with its reason when the size is unknown or the entry is
      not a file), rename `Share or save…` to `Share…`, and show the toast naming
      the returned folder or the failure; verify
      `cd app && flutter test test/files_screens_test.dart` covers the row's
      presence, its dimmed reason, and the success and failure toasts.
- [x] 2.3 Pin the file identity on the share path: assert the file reaches
      `share_plus` named as on the machine with a type from `lookupMimeType`
      (`application/pdf` for `.pdf`, `application/octet-stream` for an unknown
      extension); verify with the new assertions in `app/test/file_copy_test.dart`.

## 3. Documentation

- [x] 3.1 Update the "Viewing" section of `docs/GUIDE.md` (the `File options`
      list around line 680): `Save to gallery`, `Save to phone…`, `Share…`, and
      what a cancelled picker or a failed write leaves behind; verify the words
      match the shipped rows and the toast behaviour.
- [x] 3.2 Rewrite the last sentences of `docs/ENGINEERING.md:789` ("Saving into
      the Downloads folder would need native MediaStore code, which this app has
      none of"): the app now asks Android's document picker through one channel,
      the copy comes first and why, and the second disk pass with its free-space
      cost; verify the doc names `phone_save.dart`, the channel and
      `remote_file_staging.dart` consistently with the code.
- [x] 3.3 Add the `## [Unreleased]` bullet for the feature following the
      `herdr-changelog` skill (what the person notices, no commit speak); verify
      `openspec validate add-save-to-phone --strict` and the changelog's own
      section rules still pass.

## 4. Integration check

- [x] 4.1 Run `flutter analyze` and the viewer/save tests, then the whole suite.
      Ran: `tool/check.sh --quick` (format, analyze, design lint) green;
      `flutter test test/phone_save_test.dart test/file_copy_test.dart
      test/files_screens_test.dart test/files_video_test.dart` green (51 + 44 tests);
      `herdr_flutter` full suite (`HERDR_TEST_JOBS=6 tool/check.sh --tests`, nproc is
      absent on macOS) ran 8,786 tests with 4 failures, all in files this change
      never touched, reproduced on clean HEAD (keeper_history, log_follower) or
      green on rerun (web_bridge_static) — see the change's final report.
- [x] 4.2 Run the full check once on a phone: pick a folder from `File options`, save a
      video and a PDF, cancel a pick, and fill the phone so a write fails; record
      what was and was not observed. Observed by the owner on a phone (2026-12-31):
      the check passes. Ran by the owner, not by the agent; `adb devices` stayed
      empty on this machine, so how out-of-space and an SD card behave was not
      watched here — the code path is covered only by the fake-channel test.

## Workflow follow-up

- Archive the change with `openspec archive add-save-to-phone` after the checks above pass.
- Release notes media (stills and walkthrough) go through `herdr-changelog` when the version ships.
