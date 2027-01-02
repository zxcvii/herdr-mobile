# Spec Delta

## Purpose

How the start form names and lists a place to work in — a herdr space, a linked checkout of a repo, or a plain folder — so the person recognises it without reading a path, and so spaces and worktrees are one list rather than two modes.

## ADDED Requirements

### Requirement: Places are listed, grouped by repo

The start form SHALL list the places it knows as rows, one row per checkout. A repo with two or more open checkouts SHALL say its name once in a header above them with its count. Repos with a single open checkout SHALL be rows under one `Single checkouts · N` header, with no repo header of their own. Every row SHALL offer the same tap: fill the folder with that place.

#### Scenario: A repo with several checkouts

- **WHEN** `herdr-mobile` has four checkouts open and `hb9-wf` has one
- **THEN** the list reads `herdr-mobile · 4` once with its four checkouts under it, and `hb9-wf` is one row of `Single checkouts · 3`, without a header of its own
#### Scenario: A row is a checkout, not an agent

- **WHEN** a checkout has a tab, a pane and no agent
- **THEN** it is still a row, and its right side says no count rather than `0 agents`

### Requirement: The row names the place the way a person does

A checkout's row SHALL be titled by its folder name, and the repo's primary checkout SHALL be titled `Main checkout` — never the repo's folder name repeated beside its own header. A workspace the person named SHALL keep that name. A row SHALL NOT be titled by a truncated absolute path.

#### Scenario: Linked and primary checkouts of one repo

- **WHEN** a repo's checkouts are `/Users/x/code/herdr-mobile` and `/Users/x/.herdr/worktrees/herdr-mobile/tab-sync`
- **THEN** the rows read `Main checkout` and `tab-sync`, and no row shows `…/herdr-mobile/tab-sync`

#### Scenario: The person renamed the workspace

- **WHEN** a checkout's workspace label is `review the tab sync`
- **THEN** that label is the row's title, because the person wrote it

### Requirement: A branch is named only where it decides which place

A row SHALL show the branch of its checkout only when the repo has two or more open checkouts, where the folder name alone cannot tell the twins apart. A repo with one open checkout, or a checkout whose branch is not yet known, SHALL show no branch line rather than a placeholder or a guess.

#### Scenario: Twins are told apart by the branch

- **WHEN** a repo has `tab-sync` and `workspace-lists` open
- **THEN** each row carries its branch (`feat/tab-sync`, `feat/workspace-list-rail`) under the folder name

#### Scenario: A branch not read yet

- **WHEN** the branch of a grouped repo's checkout has not been read
- **THEN** the row shows its folder name and no second line, and the branch appears in place when it is known, without the row jumping under a finger

### Requirement: A place says what is running there

The row SHALL show how many agents are in that checkout, and SHALL show a status shape for the worst status among them. The count SHALL take the status colour only when one needs the person; a healthy count stays quiet.

#### Scenario: One agent needs the person

- **WHEN** a checkout holds two agents and one is blocked
- **THEN** the row shows the needs-you shape and `2 agents` in the status colour, and this is the loudest row of the list

#### Scenario: Agents working quietly

- **WHEN** a checkout's agents are all working or done
- **THEN** the count is drawn in the muted tone and the shape is the working or done glyph

### Requirement: The inline list is capped and opens one sheet

The list inside the form SHALL show at most two places and a row reading `Show all N places`, which SHALL open the one `Open in` sheet listing every place. The sheet SHALL NOT be a second list pattern: same rows, same headers, same order.

#### Scenario: More places than the form can hold

- **WHEN** the machine has ten places
- **THEN** the form shows two, then `Show all 10 places`, and the sheet shows all ten under the same repo headers

#### Scenario: The cap is not a hiding place

- **WHEN** a place is not among the two inline rows
- **THEN** it is one tap away in the sheet, and the count in `Show all N places` equals the places listed there

### Requirement: Order answers where I was, and who needs me

Places SHALL be ordered newest first by last use. Inside a repo, the place whose agents need the person SHALL come first, then the primary checkout, then the linked checkouts newest first.

#### Scenario: Two repos used at different times

- **WHEN** `herdr-mobile` was used a minute ago and `amba-router` yesterday
- **THEN** `herdr-mobile` is the first group

#### Scenario: Needs-you first inside a repo

- **WHEN** the primary checkout is idle and a linked one has a blocked agent
- **THEN** the linked checkout is the first row of that repo, before `Main checkout`

### Requirement: One tap fills the folder and starts nothing

A tap on a place SHALL fill the folder field with that checkout's path, run the form's existing checkout lookup, and close the sheet if one is open. It SHALL NOT start a session, create a worktree, or focus anything on the desktop.

#### Scenario: A place is chosen

- **WHEN** the person taps `tab-sync`
- **THEN** the folder field reads that checkout's path, the checkout row appears for the repo, and the Start button is the only way to begin

#### Scenario: The chosen place is marked

- **WHEN** the folder equals a listed place's path
- **THEN** that row is drawn as chosen (a wash and a tick) and no other row is

### Requirement: A folder no repo owns is a place too

A folder a pane works in that no git checkout owns SHALL be listed under `Other folders`, titled by its folder name with its path tail as the second line, and SHALL behave exactly like any other row.

#### Scenario: A scratch folder

- **WHEN** a pane works in `/Users/x/notes` and that folder belongs to no repo
- **THEN** it appears under `Other folders` as `notes` with `~/notes` under it, and a tap fills the folder

### Requirement: The sheet finds a place, or takes a path

The `Open in` sheet SHALL offer a search field matching the repo name, the folder name and the branch. A repo group in the sheet SHALL offer `New worktree` for that repo, which prefills the form with the repo's main checkout and the new-worktree choice. The sheet SHALL end with a row for a folder no list knows, which focuses the folder field.

#### Scenario: Search by branch

- **WHEN** the person types `tab-sync` in the sheet
- **THEN** only the checkout whose branch or folder matches is listed, under its repo header

#### Scenario: A new worktree from a repo header

- **WHEN** the person taps `New worktree` on `herdr-mobile`
- **THEN** the sheet closes, the folder is that repo's main checkout, and the form shows the branch field for a new worktree

### Requirement: A closed checkout is listed with its reason and opened with one tap

A linked checkout herdr reported as closed SHALL be listed, dimmed, with the word `closed`, and an `Open` action. Opening it SHALL call herdr's `worktree.open` without focus, then fill the folder. A refusal SHALL say what happened, SHALL leave the row closed, and SHALL be retryable by the same tap.

#### Scenario: A closed worktree is chosen

- **WHEN** the person taps `Open` on `audit-loop`
- **THEN** herdr opens it without focusing the desktop view, the row becomes an open place, and the folder is its path

#### Scenario: herdr refuses

- **WHEN** the machine refuses the open
- **THEN** the sheet says what went wrong in words the person can act on, and the row still reads `closed`

### Requirement: Only checkouts herdr reported as closed are offered

A closed checkout SHALL be listed only when herdr's own `worktree.list` has reported it closed for that repo, and only where a main checkout exists to open it from. A checkout whose state is unknown SHALL NOT be shown as closed.

#### Scenario: No list read yet

- **WHEN** the branches of a repo have never been read
- **THEN** the sheet lists that repo's open checkouts only, and nothing is guessed about a closed one

### Requirement: The machine's state is said, never implied

When the machine is not live, the rows SHALL be drawn from the snapshot last known, SHALL dim their status shapes, and one line over the list SHALL say the machine is offline. The list SHALL NOT claim to be live, and SHALL NOT retry on its own.

#### Scenario: The link drops while the form is open

- **WHEN** the machine goes offline with the list on screen
- **THEN** the rows stay, a line says `Switchs-MacBook-Pro is offline · these places are from the last read`, and taps still fill the folder

### Requirement: With no places the section is absent

When no place is known, the list and its `Show all` row SHALL be absent entirely — no empty header, no zero count. The folder field and its Browse action SHALL remain the way in.

#### Scenario: A machine with nothing open

- **WHEN** a machine's snapshot has no panes and no checkouts
- **THEN** the form shows no `Open on this machine` header and no list

### Requirement: The list reads branches at two points, and never polls

Branches SHALL be read only as the board already reads them (one `worktree.list` per repo with several open checkouts, at most once per app run) for the inline list, and once more with every repo when the sheet opens on a live link. The list SHALL NOT poll, retry, or fetch to decorate itself.

#### Scenario: The inline list is shown

- **WHEN** the form opens on a live machine with grouped repos
- **THEN** branches appear from what is already known or from the one read the board asks for, and no call is made per row

#### Scenario: A read fails

- **WHEN** the sheet's `worktree.list` calls fail
- **THEN** the sheet lists the places it knows without branch lines and with no error banner, and a later open asks again
