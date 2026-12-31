# Tasks

## 1. A span, and a verb that must stand outside it

- [x] 1.1 Add span detection beside the prose rules in `app/lib/data/acp/session_made.dart` (`_spans(String prose)` → `List<(int, int)>` of `[start, end)` for inline code, `"…"`, `“…”`, `«…»`, `‘…’` and `'…'` under the opener rule of design decision 2; an unclosed span is dropped). Memoize with the item's existing `_mentions` entry so a message is scanned once. Verify with unit cases in `app/test/session_made_test.dart`: `don't`, `agent's` and `it's` open nothing; `"a b"` closes; a two-backtick run closes only with a two-backtick run; a stray `"` with no closer makes no span and leaves the rows after it.
- [x] 1.2 Gate `_say`'s path tokens: for a token inside the innermost span starting at `s`, read the words of making from `prose.substring(0, s)`; outside a span, keep today's `_madeBefore(prose, start)`. Verify in `app/test/session_made_test.dart` against the design's measured table — the four false positives make no row (`1. **Toast bilang "Saved to clip.mp4", bukan folder**`, `The build said "Saved to dist/index.html" before failing.`, ``The tool printed `Saved to out/clip.mp4` and nothing else.``, `The video is in demo/clip.mp4, unchanged.` already correct) and the four prose true positives keep theirs (`I saved demo/walk.mov`, ``I wrote `docs/a.html` for the report.``, `I saved "reports/q3.mp4" from the render.`, the existing `videos` group's cases).

## 2. Opening a file writes a page only

- [x] 2.1 Restrict the `open` / `xdg-open` / `start` / `sensible-browser` branch of `_scanCommand` to `madeFileKindOf(p) == MadeFileKind.page`. Verify: `open clip.mp4` and `open screenshots/a.png` make no row; `open reports/q3.html` is a page row; `cp a.mp4 out/clip.mp4` still a video row.

## 3. kept history

- [x] 3.1 Bump `madeScanVersion` 4 → 5 and keep the existing test that a history of version 0 is discarded, adding a `{"v":4,…}` case. Verify `MadeHistory.fromBytes` returns null for it and reads a fresh history of version 5.

## 4. Prove and write down

- [x] 4.1 Run the whole scanner file: `cd app && flutter test test/session_made_test.dart` (uses `tool/flutter-bin.sh` for the SDK), then `tool/check.sh --tests` for the app's own checks.
- [x] 4.2 Reword the `session_made.dart` doc comment's "what a row needs" list: a path inside a quotation or code span needs the verb outside it, and `open` counts for pages only, next to the reason (the reported `clip.mp4` row). Check `docs/ARCHITECTURE.md`'s `made.verify` line still says what the sheet does; no `CHANGELOG.md` entry — nothing here is a release.
