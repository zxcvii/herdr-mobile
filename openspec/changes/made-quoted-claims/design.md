# Design

## Context

See `proposal.md` — Why. The scanner is `MadeFold`/`_scan` in `app/lib/data/acp/session_made.dart`: per transcript item it turns the agent's words (`_say`), a command's words (`_scanCommand`) and a command's output (`_saved`, `_banners`) into `_Mention`s, and `_madeBefore` is the only gate between "the agent named a file" and "the agent made a file".

The prose rule is deliberately narrow: a page with a folder in it counts on its name alone, and a picture, document or video needs a word of making (`created`, `wrote`, `saved`, `generated`, …) in the clause's last four words before the path. `_madeBefore` therefore looks only *backwards*, in the clause, and cannot tell the agent's own sentence from a string it is repeating — which is where the phantom rows come from.

Measured with the real scanner (single-message probe, `app/test/session_made_test.dart` helpers, `cwd: /w`), before any change:

| Message / command | Row made | Truth |
|---|---|---|
| `1. **Toast bilang "Saved to clip.mp4", bukan folder** — …` (the reported session's own answer) | `video:/w/clip.mp4` | never made |
| `The build said "Saved to dist/index.html" before failing.` | `page:/w/dist/index.html` | never made |
| ``The tool printed `Saved to out/clip.mp4` and nothing else.`` | `video:/w/out/clip.mp4` | never made |
| `open clip.mp4` | `video:/w/clip.mp4` | never made (opened) |
| `I saved demo/walk.mov` | `video:/w/demo/walk.mov` | made — must stay |
| ``I wrote `docs/a.html` for the report.`` | `page:/w/docs/a.html` | made — must stay |
| `I saved "reports/q3.mp4" from the render.` | `video:/w/reports/q3.mp4` | made — must stay |
| `cp a.mp4 out/clip.mp4` | `video:/w/out/clip.mp4` | made — must stay |
| `The video is in demo/clip.mp4, unchanged.` | none | correct today |

## Goals / Non-Goals

**Goals:**

- A path inside a quotation or code span is a quotation until a verb of making stands outside it; the four measured false positives disappear.
- The five measured true positives keep their rows.
- One pass over the same 20 KB of text the scanner already reads; nothing new on the wire.

**Non-Goals:**

- Bold or italic emphasis (`**Saved to clip.mp4**`) argues the same way a real claim does; not told apart in this change (see Risks).
- The tool-output rules (`_saved`, `_banners`, `_ghLinks`) and the diff rules: a completed command that prints "Saved to …" did write the file.
- Fenced code blocks are already dropped (`_fence`) and stay dropped.

## Decisions

### 1. A span, and a verb allowed outside it — not stripped text

`_say` computes, once per prose, the spans that quote (`"…"`, `“…”`, `«…»`, `‘…’`) or code (a backtick run closed by an equal run) hold text: a list of `[start, end)` offsets. For a path token at `[i, j)`:

- not inside a span → today's rule, unchanged (`_madeBefore(prose, i)`);
- inside the innermost span starting at `s` → the words of making are read from `prose.substring(0, s)` instead, so the verb must stand outside the span, immediately before it.

That single rule gives both directions above: `Toast bilang "Saved to clip.mp4"` has no verb before the quote, `I saved "reports/q3.mp4"` has one, and ``I wrote `docs/a.html` `` keeps its page while `` `Saved to out/clip.mp4` `` loses its row.

Alternatives rejected:

- **Strip quoted text before scanning.** It removes `I saved "reports/q3.mp4"` and ``I wrote `docs/a.html` `` — rows for files the agent really made, which is the worse error: the sheet's job is to show what happened.
- **A phrase blacklist (`Saved to`, `Wrote`, `Generated`).** It fixes the reported string and nothing else; the next quoted log line defeats it.
- **Drop every token that is not a bare word.** Agents put paths in code spans constantly; that is how they name a file.
- **Require the path to be unquoted and the verb adjacent.** Same false negatives as stripping, plus it breaks the existing "saved the chart to charts/x.png" shape.

### 2. Quote detection handles apostrophes, and an unclosed span is no span

- Inline code: a backtick run of length *n* opens, the next run of length *n* closes; no closing run means no span (the text is code-ish prose, read as today).
- `"`, `“`, `«`, `‘` open anywhere. `'` opens only when the character before it is the start, whitespace, a newline or one of `([{<—–-:;,.!?*_~` — so `don't`, `agent's` and `it's` never open a quotation.
- A span with no closer is dropped rather than run to the end of the message: a stray `"` must not turn the rest of the answer into a quotation and hide real rows. This is the deliberate bias: a missed quotation leaves a possible false row; a false span hides a real file.

### 3. `open` writes pages only

In `_scanCommand`, the `open`/`xdg-open`/`start`/`sensible-browser` branch keeps `page()` only for `madeFileKindOf` = page. A page opened after being written is still a row (the write itself makes it too); a picture, document or video opened in a viewer is a mention.

### 4. Rules change → `madeScanVersion` 4 → 5

`MadeHistory.fromBytes` discards anything not of the current version, so a phone's kept rows for an earlier part of a log are dropped and that part is read again. Cost: one extra read of the log's earlier slice per session, once, after the update; the kept history then serves it as before.

## Risks / Trade-offs

- **Bold or italic instead of quotes** (`**Saved to clip.mp4**`) still makes a row → not addressed; the same words without emphasis are indistinguishable from a claim, and guessing would cost real rows. Named in the proposal as out of scope.
- **A real claim through a quote the agent wrote itself** — e.g. `The log says it "saved to out/clip.mp4"` where the file really was written — loses its row; the tool's own write (redirect, `-o`, `_saved`) still makes it, so the file is not lost. Acceptable: prefer the tool's evidence over prose.
- **An apostrophe-heavy language** (`l'outil`, `dell'HTML`) could open a `'` span mid-word; the opener rule requires a non-word character before the apostrophe, so only ` I'm`-style text at a word start is at risk, and then only the words between two apostrophes.
- **A stray unclosed quote** keeps today's behavior (rows survive), so this fix can still be beaten by text that never closes its quotation. Documented, not chased.

## Migration Plan

None beyond `madeScanVersion`: no wire change, no stored format change other than the version byte, and the old history is simply not read.
