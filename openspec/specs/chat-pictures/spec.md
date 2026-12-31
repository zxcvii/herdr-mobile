# chat-pictures Specification

## Purpose
Turns a picture an agent puts in its answer — a raw `<img src="…">` tag, a Markdown `![alt](src)`, a `data:` URI or a file on the machine — into something the person can actually see in the chat, with one display rule per source and no hidden fetch.

## Requirements

### Requirement: A raw HTML picture tag in prose is a picture

Chat Markdown SHALL treat a complete `<img …>` tag written in prose as the same picture element as `![alt](src)`: its `src` and `alt` attributes are read, quoted or unquoted, with HTML entities decoded. Inside inline code or a fenced code block the tag SHALL remain the source text shown to the person. A tag still arriving (no closing `>`) SHALL be neither drawn as text nor as a picture until the tag is complete.

#### Scenario: A raw image tag in an answer

- **WHEN** an agent's message contains the sentence `Here it is: <img src="shot.png" alt="the board"> done.`
- **THEN** the text reads without the tag, and the picture source `shot.png` and alt `the board` are available exactly as an `![the board](shot.png)` would be

#### Scenario: The same tag inside code

- **WHEN** the tag appears inside a fenced block or a code span, for example to show a page's HTML
- **THEN** the tag is drawn as source text, character for character, and no picture is looked for

#### Scenario: A tag cut while the message streams

- **WHEN** an answer arrives and its `<img src="shot` has no `>` yet
- **THEN** the fragment is not drawn, and when `>` arrives the picture appears without the line height jumping twice

### Requirement: A picture on its own is previewed, one in a sentence is not

A paragraph that holds only pictures SHALL be drawn as one picture per picture element, with a placeholder of the picture's last known (or default) size while it is not held, so the rows below it do not jump when it lands. A picture that shares a paragraph with words SHALL keep the quiet text chip. Preview height SHALL stay within the transcript's inline picture bound and aspect ratio SHALL be kept.

#### Scenario: A picture alone in a paragraph

- **WHEN** a message has a blank line around a picture
- **THEN** the picture is previewed at full chat width, at most the inline bound high, and the paragraph's other text is not part of that block

#### Scenario: A picture in a sentence

- **WHEN** a message reads `before ![the board](shot.png) after`
- **THEN** that paragraph stays text, the picture is a chip between the words, and no preview is fetched

#### Scenario: Two pictures in one paragraph

- **WHEN** a paragraph holds only two pictures and nothing else
- **THEN** both are previewed, one block, in the order the agent wrote them

### Requirement: A data: picture is shown without asking the machine

A picture whose source is a `data:` image URI SHALL be decoded and previewed in place once its row is visible, without any network or helper call. It SHALL honour the phone's existing inline picture size limit; a picture over that limit, of zero size, or not decodable SHALL instead show a quiet line saying why, and SHALL NOT be retried.

#### Scenario: A base64 screenshot in the message

- **WHEN** an agent answers with `<img src="data:image/png;base64,…">`
- **THEN** the picture appears as soon as the row is on screen, with no SSH request and no internet request

#### Scenario: A data: picture over the limit

- **WHEN** the base64 payload stands for more than the inline picture limit
- **THEN** the row shows a picture line with the reason and its size, and no bytes are decoded

#### Scenario: A data: picture that cannot be drawn

- **WHEN** the payload is malformed or decodes to 0 × 0
- **THEN** the row says the picture could not be shown, and nothing is fetched

### Requirement: A path picture shows a thumbnail from the machine

When the chat has a session's machine, a picture whose source is a path on that machine (absolute, `~`, relative to the session's folder, or `file://`) SHALL be shown as a small thumbnail fetched from the helper once its row is visible, and kept on the phone so it is shown again without asking. A tap SHALL show the full picture in the app's one photo viewer.

#### Scenario: A screenshot path in the answer

- **WHEN** an agent writes `<img src="docs/screens/board.png">` and the file exists
- **THEN** a thumbnail is fetched from the machine once when the row is visible, appears in the chat, and is shown again on the next open without a new fetch

#### Scenario: The chat has no machine

- **WHEN** the same path picture is drawn by a surface without a session's machine
- **THEN** the chip is shown, dimmed, and nothing is fetched

### Requirement: A picture that cannot be loaded says why

A failed thumbnail SHALL be a quiet line with the reason and a retry, never a broken box or a silent gap; the rest of the message SHALL be unaffected, and the failed picture SHALL NOT keep the row waiting.

#### Scenario: The path is gone

- **WHEN** the file was deleted or the machine refuses the thumbnail
- **THEN** the row says the picture could not be loaded, with a retry, and the rest of the message is unaffected

#### Scenario: A retry after the file is back

- **WHEN** the person taps the retry and the file is now there
- **THEN** the thumbnail appears in place, without a new message

### Requirement: Remote pictures are never fetched by the chat

A picture whose source is `http` or `https` SHALL NOT be fetched when the message is drawn, because the address may name a server on the machine or a page the person did not ask for — it SHALL stay a quiet `Image: alt · host` chip, and a tap SHALL show the whole address before anything opens, through the app's existing link sheet.

#### Scenario: An https screenshot in the answer

- **WHEN** an agent writes `![chart](https://example.org/chart.png)`
- **THEN** the chip reads `Image: chart · example.org` and no request is made until the person taps it

#### Scenario: A picture on the machine's own server

- **WHEN** the source is `http://localhost:8791/shot.png`
- **THEN** the chip names `localhost`, nothing is fetched, and the tap offers the address

### Requirement: No source or an unshowable format is named, not broken

A picture with no usable source (empty `src`, `src=""`, a scheme the app does not open, a format the phone cannot draw) SHALL never appear as a broken image: it SHALL be a dimmed chip whose note says what is missing, with no tap when there is nothing a tap can do.

#### Scenario: Empty source

- **WHEN** the message holds `<img src="">`
- **THEN** the chip says the agent sent no picture data, and nothing is loaded

#### Scenario: A format the phone cannot draw

- **WHEN** the source is a vector or an unknown format
- **THEN** the chip names the format, and the note says it cannot be shown here

### Requirement: One picture pattern and one viewer

A picture previewed in the chat SHALL open in the app's single photo viewer, never in a second viewer. `Copy as Markdown` SHALL put the message back exactly as the agent sent it, tag and source included, and the visible text of the chat SHALL never include the copied source.

#### Scenario: A tap on a preview

- **WHEN** the person taps a previewed picture
- **THEN** the photo viewer opens on that picture, and a picture on the machine is read from it as the file viewer's pictures are

#### Scenario: Copying the message

- **WHEN** the person chooses `Copy as Markdown` for a message containing `<img src="shot.png">`
- **THEN** the clipboard holds the tag as written
