# Design

## Context

- The chat's Markdown lives in `app/lib/ui/render/markdown/`: `md_parser.dart` is the only importer of the engine, maps it to the immutable model of `md_document.dart`, and is explicit that "other HTML stays text" and "raw HTML" is not supported; a lone `<img …>` line is an HTML block mapped to a paragraph of its source text.
- Leaf blocks hold `MdInlines`; `inlines.text` is exactly the visible text, so a selection offset in the painter is an offset in the model. `MdImage` contributes its alt text and is drawn as a quiet chip (`md_text.dart`, `Image: alt · host`) that fetches nothing.
- The transcript renders one top-level block per row (`AgentTextRow` in `transcript_rows.dart`) and can be virtualised; rows are built when visible.
- Streaming is repaired before parsing: `md_heal.dart` drops a partial tail (an unfinished `![`, `[`, backtick run), and `md_chunk`/`md_stream` freeze only closed blocks.
- Pictures already exist three ways, each with its own limits: ACP `ImageBlock` (base64 preview through `ImagePreviewCache`, bounded by `imageDecodeLimit`), log pictures (`LogImageBlock` + `DiskCache` + keeper blob, tap to load), file pictures (`RemotePhotoSource` in the one photo viewer). `ImagePreviewCache` decodes bounded bitmaps, remembers a picture's size after its bitmap is gone, and can be fed bytes by a caller through `fetch`.
- The Markdown renderer cannot reach the data layer: `AgentMdScope` supplies `MdActions` (link and path taps) and `ThreadPhotos`. A tap on a path opens the file viewer, which already opens pictures in the photo viewer.
- The helper can make a 256 px thumbnail (`RemoteFiles.thumbnail` → `fs.thumb`), measured at 9–39 KB per picture (`docs/ENGINEERING.md` "Thumbnails on the host"). No wire or Rust change is needed.

Constraints that shape this: honest about what the phone knows (offline/stale/failure said, never faked), the radio belongs to the person, one of each (one preview pattern, one photo viewer), and the phone is the only place a frame budget exists.

## Goals / Non-Goals

**Goals:**

- The picture an agent points at is visible in the chat itself, for the two sources a chat actually carries: the bytes it sent (`data:`) and a file on the machine it works on.
- One element and one drawing path for both `![alt](src)` and `<img …>` sources, so a later source type is added once.
- No request the person did not cause except a bounded thumbnail of a picture already on screen.

**Non-Goals:**

- Widget-level pictures inside a running sentence (WidgetSpan in the rich text): the paragraph keeps its chips. A paragraph of pictures is a block, not a widget inside text.
- Any network fetch for `http`/`https`, a new viewer, SVG or vector rendering, or raw HTML tags other than `<img>`.
- Changing the parser engine, the wire, or the Rust helper.

## Decisions

### 1. Raw `<img>` is recognised after the engine, on text nodes only

`md_parser.dart`'s `_inline` text branch splits a `md.Text` run around complete `<img …>` tags and emits `MdImage` pieces between the text pieces. Code is untouched because a code span is an `md.Element('code')` (style `MdStyle.code`) and a fenced block is `md.CodeBlock`, neither of which reaches that branch. Attributes are read with a small parser that accepts single-, double- and un-quoted values and decodes entities (`&amp;`, `&quot;`, `&#34;`).

Alternatives rejected:

- An `md.InlineSyntax`: it may only replace text with text, not yield a model element.
- Pre-processing the source before the engine: chunking positions, code spans and tables would all have to be re-derived, and a tag inside a code block would be rewritten.
- Forking or patching the engine: more code than the rule needs, and it would have to be re-applied on every engine update.

The tag is only emitted when it is complete; a trailing `<img …` with no `>` stays text in a final message, and `md_heal.dart` drops it from a streaming tail exactly as it drops a partial Markdown image.

### 2. A picture-only paragraph becomes a `MdPicture` block

The model gains a sealed block `MdPicture` holding one or more `MdImage`s (a paragraph whose non-image content is only whitespace or line breaks). `plainText` is the alt texts, so a screen reader and "copy as text" see words rather than a URL. `md_equal`, `md_heal` and the chunker learn the new case.

Alternatives rejected:

- A `WidgetSpan` inside `MdInlineText`: the child's size must be known synchronously (a thumbnail is not), it complicates the `inlines.text`/selection-offset invariant, and it needs a separate path for tables and headings.
- Keeping the paragraph and letting the view detect pictures: the model could no longer say what is drawn, so copy and semantics would keep reporting a chip that is not on screen, and the fallback would still need the same split logic.

A picture that shares a paragraph with words keeps `MdImage` and today's chip: changing a line's height in the middle of a sentence and breaking selection is a worse trade.

### 3. The renderer asks a scope for the picture widget

`ui/render/markdown/md_pictures.dart` adds an inherited `MdPictures`, the sibling of `MdActions`: a `Widget Function(BuildContext, MdPicture)` builder. `MdBlockView` uses it for `MdPicture`; without one, it falls back to the text renderer, which draws the chips exactly as today (file viewer, permission dock's plan, any surface with no machine).

`AgentMdScope` supplies the builder from `ui/features/agent_session`, where the data layer is reachable: a new `MdPictureView` constructs one existing `ImageBlock` per picture and draws it with the existing `_InlineImage`, `ImagePreviewCache`, `DiskCache` and `showContentImage`/photo viewer. This keeps `ui/render` free of data imports and means the one picture pattern has one implementation, already tested by ACP pictures and log pictures.

### 4. Sources map to blocks, and money is spent only where it buys something

- `data:image/…;base64,…` → `ImageBlock(mimeType, data)`; decoded by the existing cache, bounded by `imageDecodeLimit`; over the limit / malformed / 0×0 → the existing `ImageProblem` notes, never retried.
- A path (`/abs`, `~`, a relative target, `file://`) → resolved once with `resolveRemotePath(machine, src, cwd: session.cwd, hints: session.pathHints, search: false)`, then a new `PathImageBlock` (empty data, a cache key `thumb:<abs>|<size>|<mtime>|256`). Its `fetch` reads `DiskCache` first, else `machine.files.thumbnail(abs, maxPx: 256)` (cancelled when the row goes), and stores the bytes. Returning a `Uint8List` straight from `fs.thumb` avoids a base64 round-trip.
  - Only a single probe, never the file search: a search walks the machine and belongs to a tap, not to drawing a row.
  - Stale is impossible by construction: the key carries the stat the thumbnail was made for, so a changed file asks again.
  - Without files support (`machineSupportsFiles` false) the picture is the chip with the reason; the transcript never asks a helper it does not have.
- `http`/`https` → unchanged chip and link sheet. The host may be the machine's own `localhost`, and the address is the agent's word, not the person's request.
- Empty source, another scheme, unknown format → today's dimmed chip with the reason.
- `keyOf`/`chatPhotoItem` learn `PathImageBlock`, so a tap opens the full picture through `RemotePhotoSource` (`remotePhotoItem`) as the file viewer already does, with the preview bitmap as its placeholder until the file arrives.

### 5. Only what is on screen is fetched, once

The thumbnail starts when the picture block is built (the list builds rows when visible), and `DiskCache` answers every later open with no request. `RemoteFiles.thumbnail` is bounded (256 px) and the host refuses oversized files, so a chat scrolled through quickly costs tens of KB per picture, not megabytes; `imagePreviewMaxHeight`, `imageCacheBytes` and the disk cache's entry limit bound memory as they already do for every picture. A fetch in flight is cancelled on dispose so scrolling past leaves nothing running.

## Risks / Trade-offs

- **A radio cost is introduced where the old pattern fetched nothing** → only machine thumbnails of a visible row, DiskCache first, cancelled on dispose; the measured thumbnail is 9–39 KB and the transcript's own pictures already do this for log pictures.
- **Healing can eat legitimate text** → only a trailing `<img` with no `>` is dropped, and only from the tail of a streaming message; a final message keeps such text as written.
- **Matching `<img` inside unexpected prose** (an e-mail quoting HTML) → the matcher needs `<img` followed by whitespace or `>` and case-insensitive, and code is always excluded; anything else stays text.
- **A picture block at the wrong place in a list/quote** → the same fallback path as the chips, plus the parser only produces `MdPicture` from a paragraph, which is what the list item holds as a block.
- **More test churn than the feature** → the render/model tests that pin the chip for a local `![…]()` are updated in the change (web chips stay pinned), and a new widget test covers data:, path with a fake fetch, failure+retry and the no-scope chip.
- **`unsafe`/wire compatibility** → none: nothing on the host changes, so a version-skewed host simply answers `unknown variant` only if we had added a call; we do not.

## Migration Plan

No stored format, wire or state changes: this is a UI render change, safe to ship as a patch release and reverted by one commit. Existing messages need no migration; they render with previews as soon as the new build draws them. Old builds keep showing chips, so a mixed-version household sees no broken surface.

## Open Questions

None that change the approach; the remaining detail (the exact default placeholder height for a never-seen picture) is decided in the widget with the existing `_placeholder` and tested with worst-case data.
