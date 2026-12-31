# Proposal

## Why

A session's Made sheet listed `clip.mp4` as a video the session had made, and the session never wrote that file. The report is exact: on 2026-12-31 a herdr-mobile session's own answer read `1. **Toast bilang "Saved to clip.mp4", bukan folder** — …`, quoting a toast string it was reviewing. The scanner reads the agent's words for paths a verb of making stands before (`_say` / `_madeBefore` in `app/lib/data/acp/session_made.dart`), and here the verb — `Saved` — sits *inside the very quotation that holds the path*. So a quoted string, a log line or a build message the agent repeats becomes a row claiming the agent made the file, which is the one thing the Made sheet must not do: it is the trust surface ("what did it do"), and a row for a file that does not exist on the machine is a lie the person cannot check.

The same hole is wide, not one name: measured with the real scanner over single messages, `The build said "Saved to dist/index.html" before failing.` makes a **page** row and `The tool printed `Saved to out/clip.mp4` and nothing else.` makes a **video** row. A second, smaller hole of the same family: `open clip.mp4` makes a video row although opening a file never writes one.

## What Changes

- A path is quoted text when it sits inside a quotation (`"…"`, `'…'`, `“…”`, `‘…’`) or inside an inline code span (`` `…` ``), and text between them does not count as a claim. The path makes a row only when a verb of making stands in the same span or in the words just before it, outside that span:
  - `The toast said "Saved to clip.mp4"` — verb and path in one quotation → no row.
  - ``I wrote `docs/a.html` `` — verb outside the code span → row stays.
  - `I saved "reports/q3.mp4"` — verb outside the quotation → row stays.
- A command that opens a file (`open`, `xdg-open`, `start`, `sensible-browser`) counts as writing a **page** only. Opening a picture, a document or a video views a file that already existed; it is a mention, like naming it in prose.
- `madeScanVersion` is bumped so a `MadeHistory` kept under the old rules is read again instead of serving the phantom rows.
- Tests: the four measured false positives become cases in `app/test/session_made_test.dart`, beside the true positives they must not take with them (an agent's own claim, a claim with the path in code, a command that writes the file).
- Docs: the doc comment of `session_made.dart` states the rule next to the code, and `docs/` gets a line only if this change makes what it says wrong.

Out of scope: the tool-output rules (`_saved`, `_banners`, `_ghLinks`, diffs), servers, links, the sheet's UI, the kept-history format beyond the version bump.

## Capabilities

### New Capabilities

- `session-made`: what a session's transcript may claim the session made — which paths in the agent's own words become rows of the Made sheet, and which are only mentions or quotations.

### Modified Capabilities

None: `chat-pictures` is untouched by this change.

## Impact

- `app/lib/data/acp/session_made.dart`: `_say` (span detection), `_madeBefore` / `_clauseWordsBefore` (the verb's position against the span), `_scanCommand` (`open` restricted to pages), `madeScanVersion`.
- `app/test/session_made_test.dart`: new cases; the existing `videos` group and the "left alone" cases must keep passing.
- Cost: the span scan is over the same 20 KB of prose the scanner already walks; no new request, no new state on the phone.
