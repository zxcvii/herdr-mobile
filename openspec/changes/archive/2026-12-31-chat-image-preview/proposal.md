# Proposal

## Why

Agents answer with pictures — a screenshot they took, a generated chart — as raw HTML `<img src="…">` or as Markdown `![alt](src)`. In an agent session the chat shows the HTML tag as literal text (the Markdown parser keeps raw HTML as text, by design) and the Markdown picture as a quiet `Image: alt · host` chip that fetches nothing, so the picture is never seen and the person has to leave the chat and open the file or the page by hand. The report is concrete: `<img src="">` shows no preview.

## What Changes

- Chat Markdown recognizes a complete raw `<img …>` tag in prose and treats it as the same picture element as `![alt](src)`; inside a code span or a fenced block it stays the source text (a page's HTML is shown, not loaded).
- A picture that is its own paragraph is drawn as a picture block:
  - `data:image/…;base64,…` — decoded and previewed in place, bounded by the existing picture limits (too large or malformed says why).
  - A path on the machine (absolute, `~`, relative to the session's folder, `file://`) — a 256 px thumbnail fetched through the helper (`fs.thumb`) when the row becomes visible, cached on the phone; a tap opens it in the existing photo viewer.
  - `http`/`https` — never fetched by the chat (the host may be `localhost` on the machine, and the radio is the person's): the quiet `Image · host` line stays, and a tap shows the whole address first, as today.
  - No source, an unknown scheme or a format the phone cannot draw — the chip with the reason, dimmed, never a broken box.
- A picture inside a running sentence keeps the chip (changing line height mid-sentence is worse than a chip, and a widget inside a paragraph breaks selection).
- `![alt](src)` pictures gain the same preview — one picture element, one pattern, everywhere in the chat. Visible change: the render tests that pin the chip for a web picture are updated.
- No session context (the file viewer, the permission dock's plan, a subagent without a machine) keeps today's chip: honest, dimmed, no fetching.
- Empty `src`, `src=""` and a tag still arriving while the message streams: nothing is drawn until the tag is complete, so a streaming answer never flashes a broken picture.

Out of scope: other raw HTML tags, auto-fetching remote pictures, video/audio, replacing the Markdown engine.

## Capabilities

### New Capabilities

- `chat-pictures`: how an agent session's chat turns a picture source (Markdown image, raw `<img>`, `data:` or a path) into a preview, a chip or an honest note, and what a tap opens.

### Modified Capabilities

None: the project has no OpenSpec capability specs yet.

## Impact

- `app/lib/ui/render/markdown/`: the parser (`md_parser.dart`), the model (`md_document.dart`), streaming repair (`md_heal.dart`), equality (`md_equal.dart`), the text renderer (`md_text.dart`), the block renderer (`md_block_view.dart`) and a new picture block view.
- `app/lib/ui/features/agent_session/`: `agent_md_scope.dart` (the session's picture source for paths), `content_image.dart` / `content_image_cache.dart` (a picture fetched by a caller, not only a log picture), the transcript's picture list for the viewer (`photo_thread.dart`).
- `app/lib/data/host/host_files.dart`: `fs.thumb` is already there; no wire or Rust change.
- Tests: `app/test/markdown/*`, a new picture-block widget test with a fake fetch, a fake host file service; `tool/check.sh`.
- Docs: `docs/DESIGN.md` (the one picture pattern) and `docs/ENGINEERING.md` if the fetch policy needs stating.
