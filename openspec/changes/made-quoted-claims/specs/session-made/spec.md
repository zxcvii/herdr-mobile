# Spec Delta

## Purpose

What a session's transcript may claim the session made: which file paths in the agent's own words become rows of the Made sheet, and which are text it only repeated.

## ADDED Requirements

### Requirement: Quoted text is not a claim

A file path that appears inside a quotation or an inline code span in the agent's own message SHALL become a Made row only when the agent's claim to have made it stands outside that span, immediately before it. A path repeated from a tool's output, a build message, a log line or the app's own wording SHALL NOT become a row, whatever verb of making the quoted text contains.

#### Scenario: The reported phantom video

- **WHEN** an agent's answer holds `1. **Toast bilang "Saved to clip.mp4", bukan folder** — …` and the session never ran a command that wrote a video
- **THEN** the Made sheet shows no video row for `clip.mp4`

#### Scenario: A quoted build message with a page

- **WHEN** an agent's answer holds `The build said "Saved to dist/index.html" before failing.` and no command wrote that file
- **THEN** no page row is made for `dist/index.html`

#### Scenario: A log line quoted in code

- **WHEN** an agent's answer holds ``The tool printed `Saved to out/clip.mp4` and nothing else.``
- **THEN** no video row is made for `out/clip.mp4`

#### Scenario: The path inside code, the claim outside it

- **WHEN** an agent answers ``I wrote `docs/a.html` for the report.``
- **THEN** `docs/a.html` is a page row, as today

#### Scenario: The path inside quotes, the claim outside them

- **WHEN** an agent answers `I saved "reports/q3.mp4" from the render.`
- **THEN** `reports/q3.mp4` is a video row, as today

### Requirement: Opening a file writes nothing

A command that opens an existing file (`open`, `xdg-open`, `start`, `sensible-browser`) SHALL make a row only for a page. For a picture, a document or a video it SHALL NOT: opening one of those views a file that already existed.

#### Scenario: An agent opens a video it did not make

- **WHEN** a session runs `open clip.mp4` and no other command wrote it
- **THEN** the Made sheet shows no video row for `clip.mp4`

#### Scenario: An agent opens the page it wrote

- **WHEN** a session runs `open reports/q3.html`
- **THEN** `reports/q3.html` is a page row

### Requirement: A file a tool wrote keeps its row

A file a completed command writes — a redirect, `tee`, a `cp`/`mv` target, an output flag, a tool's own "Saved to …" line — or an edit SHALL keep its row regardless of how the agent's words are quoted. The rule SHALL NOT remove a row for a file that was written.

#### Scenario: A command writes the video

- **WHEN** a session runs `cp a.mp4 out/clip.mp4`
- **THEN** `out/clip.mp4` is a video row

#### Scenario: A render command writes it

- **WHEN** a session runs `npx hyperframes render -o renders/intro.mp4`
- **THEN** `renders/intro.mp4` is a video row

### Requirement: Rows read under older rules are not shown

When the rules for what a path claims change, rows a phone kept for an earlier part of a log under the older rules SHALL NOT be shown; that part SHALL be read again from the log.

#### Scenario: A kept phantom row after an upgrade

- **WHEN** a phone opens a session whose earlier part was read under the older rules, and that reading kept a `clip.mp4` row
- **THEN** that row is not shown, and the session reads the earlier part again
