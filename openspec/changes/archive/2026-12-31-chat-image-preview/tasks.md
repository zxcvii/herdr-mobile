# Tasks

## 1. Model and parser

- [x] 1.1 Extend `classifyLink` (`app/lib/ui/render/markdown/md_text.dart`) with a `data:` kind (an `image/*` data URI is a source, other data URIs and other schemes stay `none`), and verify with unit cases for `data:image/png;base64,…`, `data:text/plain,…`, empty `src`, `mailto:` and a plain path in `app/test/markdown/`.
- [x] 1.2 Recognise a complete raw `<img …>` in the text branch of `_inline` (`md_parser.dart`): split the run into text and `MdImage` pieces, accept single/double/un-quoted `src`/`alt`, decode entities, and leave a run whose style has `code` untouched. Verify in `app/test/markdown/model_test.dart`: quoted and unquoted tags, `&amp;` in a source, the same tag inside a code span and a fenced block still text, an incomplete `<img src="x` still text.
- [x] 1.3 Add the sealed `MdPicture` block to `md_document.dart` (one or more `MdImage`s, `plainText` = alt texts), teach `md_equal.dart` and the plain-text/`md_dump` support about it, and emit it from `parseMdChunk` for a paragraph whose only content is pictures and whitespace/breaks. Verify with model tests for one picture, two pictures, a picture with words (stays `MdParagraph`) and a picture in a table cell (stays a table).
- [x] 1.4 Drop a trailing incomplete `<img` from a streaming tail in `md_heal.dart`, the way a partial Markdown image is dropped. Verify with heal tests: a tail ending `…<img src="shot` draws no picture and no tag text, and the healed document after the closing `>` equals the unchunked parse.
- [x] 1.5 Give new blocks the right gap in `mdBlockGap` (`md_block_view.dart`) so a picture block sits in a transcript like a picture row does; verify the gap in a small unit test beside the existing markdown tests.

## 2. Renderer

- [x] 2.1 Add `md_pictures.dart` with the `MdPictures` inherited scope (a `Widget Function(BuildContext, MdPicture)` builder, `maybeOf`), and render `MdPicture` in `_body` through it, falling back to the text renderer's chips when no scope is provided. Verify with widget tests: no scope draws the chips exactly as today, a scope's builder is called once per picture and receives the pictures in order.
- [x] 2.2 Keep the picture block correct in the streaming path: a `MdPicture` in a chunk is frozen by the chunker and rebuilt equal after `StreamingMd` reparses the same source. Verify with an existing stream test file plus a new case asserting the frozen document equals `parseMd` of the same text.
- [x] 2.3 Check semantics and copy: a `MdPicture` announces its alt texts to a screen reader (not the tag) and a `SelectionArea` around it selects no URL. Verify in the widget test with `Semantics` and a selection assertion.

## 3. The picture widget in the session

- [x] 3.1 Add `PathImageBlock` (in `ui/features/agent_session`, empty data, a `key` of `thumb:<abs>|<size>|<mtime>|256`), teach `ImagePreviewCache.keyOf`/`sizeOf`/`cloneOf`, `decodeImageBlock`'s callers and `chatPhotoItem` about it, and route its full view through `remotePhotoItem(session.machine.files, path: …)`. Verify with unit tests: the key changes when size or mtime changes, the cache keys two blocks of one path together, and the photo item is a remote source.
- [x] 3.2 Build `MdPictureView`: `data:` → `ImageBlock(mimeType, data)`; path → resolve once with `resolveRemotePath(…, search: false)` then fetch thumbnails through `DiskCache` first and `machine.files.thumbnail(path, maxPx: 256)` next, cancelling the request on dispose; web and empty sources → `ImageReferenceLine`/chip with the existing reason; failure → the retry chip. Verify with widget tests and a fake `RemoteFiles`: a held thumbnail is drawn without a call, a cold fetch is drawn and stored, a failure shows the retry and retrying succeeds, scrolling it away cancels.
- [x] 3.3 Provide `MdPictures` from `AgentMdScope` (`agent_md_scope.dart`) using the session's machine and folder, and keep a tap on a picture going to `showContentImage` (or the path's file viewer), never a second viewer. Verify with a widget test on an agent-session surface: tap opens the photo viewer on the tapped picture, and the file viewer still opens for a path picture.
- [x] 3.4 Update the existing tests that pin a chip for a local picture (`app/test/markdown/render_test.dart`, `model_test.dart`) to the new preview, keeping the web-picture chip pinned. Verify the markdown test directory passes.

## 4. Documentation

- [x] 4.1 State the picture rule in `docs/DESIGN.md` under the shared components (one picture element: source → preview/chip/note, a block when alone, a chip in a sentence) and the fetch policy (machine thumbnail only, never a remote URL) in `docs/ENGINEERING.md`. Verify the documented behaviour matches the widget tests and the text reads as a rule, not a changelog.

## 5. Integration

- [x] 5.1 Run `cd app && flutter analyze` and the affected tests (`app/test/markdown`, the new picture widget tests), then `tool/check.sh`, and report the results.
- [ ] 5.2 Render an agent session with worst-case data — a long answer mixing a `data:` picture, a path picture, an https picture, an empty `src`, and a table with a picture — with the `herdr-screen-check` skill at 412 and 320 dp, light and dark, and look at every image; fix what breaks and say what was not measured (the worst-case cells' latency against a real host).
- [ ] 5.3 Verify the real host path once: a session on a machine with the helper shows a `fs.thumb` preview for a path picture and repeats it from the disk cache on reopen; if no host is available, say so in the change's completion note instead of claiming it.

## Workflow follow-up

- Archive the change after the review requirements are satisfied.
- Update the release section if the change ships with a version bump.
