# Design

## Context

The start form (`app/lib/ui/features/create/new_agent_session_screen.dart`) is one scrolling column: `Where` (`MachineField`, `LabeledField` folder, `Collapse`d `CheckoutField`), `Agent` chips, `Past sessions`, with a pinned `_StartBar`. Its only list of places today is `RecentFolders` (`machine_field.dart:116`): a `Wrap` of `AppChip`s (`ui/core/chips.dart:16`), each `shortPath(path)` (`machine_field.dart:147`), fed by `recentFolders(vm.recent)` (`new_agent_session_view_model.dart:146`, `session_start_support.dart:28`) — recent pane `cwd`s, newest first, deduplicated, capped at `maxRecentFolders`.

What is already there, and shapes the approach:

- `PlaceIndex.of(snapshot)` (`data/models/places.dart`) already groups a snapshot's workspaces by git repo: `repos` (a repo with two or more open checkouts, primary first then linked in herdr's order), `anchors` (one checkout per repo, a repo down to one included), `workspaceAt`, `isOpenCheckout`, `of(cwd)`, `groupOf`. It is built once per `Snapshot` and reused; the board and the notifications name a folder through it.
- `MachineConnection` (`data/repositories/machine_connection.dart`) holds the branches: `branchOf(path)` reads `_branches`, filled by `loadBranches(every: true)` (one `worktree.list` per repo, per-call failure swallowed, nothing retried, only on a live link) or `loadBranchesOnce()` (grouped repos only, at most once per app run, what the board asks for). `closedCheckouts(repoKey)` and `repoRootOf(repoKey)` come from the same reads.
- `HerdrApi.openWorktree(repoPath:, path:)` (`data/services/herdr_api.dart:185`) calls `worktree.open` with `focus: false`; the removal flow uses it and already handles the workspaces it opens (`ui/features/create/machine_actions.dart:36-90`).
- The machine screen already draws a repo the way this list wants to: header with the repo name and pane count, `Main checkout` for the primary checkout (`machine_repo_section.dart:118`), each checkout's agents under it, then a quiet `Closed worktrees · N` row.
- The kit: `ListRow` (`ui/core/rows.dart:107`, 56 dp minimum, `leadingExtent` 32, title `Type.row` 16, subtitle `Type.secondary` 13.5, hardcoded `Gap.gutter` 20 inset), `PressRow`, `SectionLabel` (`:318`, `labelStrong` 13 + count in `textMuted` + caret, gutter padding), `StatusGlyph` (`ui/core/glyphs.dart`) with the shape grammar (needs you = disc and bar, working = half ring, done = disc and tick, idle = empty ring), `SearchField` (`ui/core/search_field.dart:13`), `SheetScaffold` (`ui/core/sheets.dart:103`) behind `showAppSheet`, `FormPanel`/`FormSection` (`ui/core/form_sections.dart`).
- `tool/design_lint.dart` (in `tool/check.sh`) forbids `Card`, `ListTile`, `InkWell`, `Icons.*`, raw colours and radii in screens; a new visual token needs two call sites and a reason.

Constraints: the screen rebuilds on every machine event, and a refresh carries ~140 KB; the form sits under a pinned Start bar, so height is the scarcest thing it has; the phone is on a flaky radio and the desktop's view is not the phone's to move.

## Goals / Non-Goals

**Goals:**

- One place list, one row grammar, one order rule, for spaces, linked checkouts and plain folders — no second list pattern and no mode switch.
- The row names a place the way the person says it (folder, `Main checkout`, branch) and says what runs there, so the list answers "which of these do I want" at a glance.
- A form-height cap that opens the same list in a sheet, so ten places cost no more height than two.
- No new radio cost beyond the two reads that already exist for other screens.

**Non-Goals:**

- Reworking the machine screen, the board, or their rows (they keep pane rows; only the naming grammar is shared).
- Changing the checkout picker (`CheckoutField`): this/folder, an existing checkout, or a new worktree stay its job.
- Any wire, Rust or herdr API change; creating worktrees from the sheet's own header row (it prefills the form instead).
- Reopening a *removed* worktree: `Closed worktrees` stays the place where space is given back, and removal stays held in the machine screen.

## Decisions

### 1. Places are built in the data layer, once per snapshot

A new `placesForForm(Snapshot, {MachineConnection})` beside `PlaceIndex` returns an immutable list of groups: `RepoPlaceGroup` from `PlaceIndex.repos`, one `SingleCheckoutsGroup` gathering the repos of `anchors` that are not grouped (each a row with no repo header, the header being the section's), and one `FoldersPlaceGroup` (`Other folders`) from `recentFolders(snapshot)` for `cwd`s no checkout owns. Each entry carries what the row needs and nothing else: kind, title, branch (when the repo has several), checkout path, workspace id, status roll-up, agent count, rank, `isLinked`.

Why in data, not in the widget:

- The screen rebuilds on every event; grouping and sorting ten places on each rebuild is waste, and `PlaceIndex` is already memoised per snapshot, so the build is the cheap place.
- The board, the notification and this list then name one folder identically (`Main checkout`, `workspace-lists`), because they read the same index and the same title rule.

Alternatives rejected:

- **Grouping in the view model per build**: repeats `PlaceIndex`'s walk and lets a second naming rule drift in.
- **A widget that walks `snapshot.workspaces` itself**: the row could then disagree with the board's names, and every future caller would need the rule again.

Title rule, in one function shared by list and sheet: a given workspace label wins; else `Main checkout` for `!isLinked`; else the folder name. `Place.checkoutName` already computes the folder name.

Rank: places sort by last use — `recentFolders` order for the `cwd`s it has, then `snapshot.workspaces` order for a checkout whose folder no pane sits in; inside a repo, `blocked` places first, then the primary checkout, then linked ones by rank. Computed once, so the order a person saw is the order they tap.

### 2. The row is a `ListRow` with two more parameters, not a second row widget

`ListRow` gains `horizontalInset` (default `Gap.gutter`, so all 45 existing call sites are untouched) and `subtitleStyle` (default `Type.secondary`). `PlaceRow` composes it: a `StatusGlyph` in the 32 dp leading slot, title and mono branch subtitle, and a trailing group of `Text` count plus a tick when chosen. The card inset is 16, so 16 is passed as the inset; the branch is `Mono.small` in `textMuted`, one step below the title, as the app draws code.

Alternatives rejected:

- **`ListRow` as-is**: its `Gap.gutter` inset inside a card padded 16 puts text 36 dp from the card edge, misaligned with the `Folder` field's label.
- **A new `cream` row in `ui/core`**: a second row pattern for one screen; the difference is an inset and a font, not a layout.
- **A custom layout built from `PressRow`**: loses the row's title/subtitle minima, its ellipsis behaviour and its stale dimming, all of which this row needs.

The group header is a compact sibling of `SectionLabel` (`PlaceGroupHeader`: repo name `Type.labelStrong` in `textSecondary`, count in `textMuted`, a `＋` at the trailing edge), because `SectionLabel`'s gutter padding and its air above (`Gap.xl`) are tuned for a full-width screen, not for a card. It uses the same type tokens and count tone so the two read as one component with two paddings.

### 3. The rail is one hairline per group, drawn beside its rows

A group is `Column(header, Row(rail, rows))` where the rail is a 1 dp `Container` filled with `hairline`, stretched to the rows' height and inset 10 dp from the row's 32 dp leading column. One layer per repo, not one per row, so a group of six costs one more layer.

Alternatives rejected:

- **A `Border` on every row's left edge**: costs a layer per row and draws a broken line through the 2 dp gaps.
- **A `Container` wrapping the group with a left border**: the border runs the header's height too, tying the label to nothing.

### 4. The inline list is capped at two, and `Show all N places` opens the sheet

Two rows plus the `Show all` row is 56+56+44 = 156 dp of card, which keeps the `Agent` section and `Past sessions` above the Start bar on a 640 dp-tall phone with the keyboard down. The count in `Show all N places` is the same list the sheet shows, so the cap never hides anything unaccounted for.

The sheet is `showAppSheet` + `SheetScaffold(kind: SheetKind.list)` + `SearchField`, listing the same `PlaceGroup`s in the same order. Search matches the repo name, the folder name and the branch, over the immutable list, with the rule `Past sessions` already uses (`past_sessions_view_model.dart:182`: `visibleText(...).toLowerCase().contains(q)`, `cwdTail` from `ui/core/rows.dart:546` for the path tail) — no query goes to the machine, and no debounce is needed because the list is in memory.

Alternatives rejected: a `Collapse` in place of the sheet (a form that grows six rows pushes `Start` off a small screen); a scrolling inner list inside the card (a scroll inside a scroll); nothing (the form can't hold ten places).

### 5. The branch reads exactly two points, and both already exist

- Inline: the screen calls `machine.loadBranchesOnce()` — grouped repos only, at most once per app run, skipped while the link is down. The rows paint folder names at once and the branch line appears when the read lands. Commands only for repos that need disambiguation, which is where the branch decides anything.
- Sheet: opening it calls `machine.loadBranches(every: true)` once, live only, so a repo with a single checkout and a closed one can be named. Its per-call failures are swallowed by `loadBranches`; a failed repo simply has no branch line and no closed row, and the next open asks again because the request is not gated on success.

Alternatives rejected:

- **`every: true` at form open**: ten places on a machine with ten repos is ten calls on a screen the person may abandon having typed one path.
- **Reading a `worktree.list` per visible row**: worse, and repeated on every rebuild.
- **A row-level placeholder (`Branch unknown`)**: a placeholder is a lie dressed as a partial answer; an absent line says the same thing honestly.

### 6. Closed checkouts are listed, and opening one is a plain tap

A closed linked checkout appears in the sheet only where `closedCheckouts(repoKey)` has it (herdr reported it, and a main checkout exists to open it from). The row is dimmed with the word `closed` and an `Open` action. `Open` calls `machine.api.openWorktree(repoPath: repoRootOf(repoKey)!, path:)` (already `focus: false`), then fills the folder with that path.

Guard: a plain tap, because opening a space is cheap and reversible — it focuses nothing on the desktop, it throws no work away, and it can be closed again from Machines. The proportionate guards (hold, Undo) are kept for what is irreversible: `worktree.remove` stays held in the machine screen.

Alternatives rejected:

- **Not listing them**: a folder the person worked in yesterday, which herdr closed, is exactly the place they reach for, and the folder field would make them type the whole path.
- **Hold to open**: the app holds what is risky or irreversible; a workspace open is neither.
- **Opening from the inline list too**: the inline list is a glance, and a mutation on the same two rows that also fill fields makes the two taps different in kind. The sheet is where the person is choosing deliberately.

Stray workspaces: herdr's `worktree.open` also opens the repo's main checkout workspace when that was closed. The removal flow already closes the workspaces a call opened and the person did not ask for (`machine_actions.dart:56-90`); here the main checkout's workspace is part of what the person asked for, since they are about to start work in that repo, so it is left open and the folder is filled. Nothing else is opened.

### 7. A tap fills the folder — the same call the chips made

`onPick(place.checkoutPath)` sets `_folder.text`, runs the existing checkout lookup (`_lookUpNow`), and closes the sheet. `CheckoutChoice` keeps its current behaviour (`ThisFolder` unless the person chose otherwise), so a picked checkout needs no new state: the form already resolves the place's repo and shows `CheckoutField`. Starting stays the Start button's job, and the Android back gesture still leaves the form.

Alternatives rejected: starting the session from a row (turns a browse tap into a spend, and the person has not chosen an agent or a mode yet); writing the repo's root instead of the checkout (loses the exact place they tapped).

### 8. `New worktree` on a repo header prefills instead of creating

The sheet's group header action closes the sheet, sets the folder to that repo's main checkout, and marks the prefill `newWorktree: true`, which `SessionPrefill` gains (`session_prefill.dart`) — the form then shows the branch field with `NewWorktree` chosen, as if the person had picked it in `CheckoutField`. Creation stays where it is: the workspace is made by the start call the person confirms.

Alternatives rejected: creating the worktree from the sheet (`worktree.create` needs a branch name and would leave an empty workspace when the person changes their mind); a header action that only fills the folder (the person then hunts for `New worktree` one control lower).

### 9. Stale, offline and empty are said, never implied

An offline machine keeps the rows from the last snapshot with dimmed status shapes and one line above them, in the words the app already uses (`<machine> is offline · these places are from the last read`). Rows stay tappable, because filling a field offline is safe and `Start` already refuses with its own words. With no places at all, the section is absent — no empty header, no `0 places`. While a `loadBranches` is in flight nothing spins: rows are painted first and branch lines fill in.

## Risks / Trade-offs

- **Order changes under the thumb when a new event lands** (a blocked agent moves a place to the top of its group) → rows carry the rank of the snapshot they were built from; a row whose position changed is not tappable for `Dwell.tapGuard` (`ui/core/motion.dart:161`, 450 ms), the guard the app already uses for "nothing moves under the thumb and takes a tap", and the inline list is not re-ordered while it is scrolled.
- **`loadBranches(every: true)` costs one `worktree.list` per repo** on a machine with many repos → one round of parallel calls with per-repo failure tolerated, results cached for the connection's life (`_branches`/`_closed`), so a second sheet open is free; the sheet paints its rows before the read and never blocks on it.
- **Two places show one folder differently** (the board's checkout block, this row) → both take their title from the same rule and their counts from the same roll-up; a parity test pins the title for the three cases (given label, main, linked).
- **A very long folder name or branch at 1.6× text scale** → title wraps to two lines within `ListRow`'s `titleMaxLines`, trailing count never truncates (it is not the flexible child), and the render is checked at 1.6 and 320 dp wide before it is called done.
- **Sheet header `Open` mutates the machine while the person is offline** → the row is dimmed and inert when `!machine.isLive`, the same rule `ClosedWorktreesRow` already applies, and the failure sentence comes from `describeError`.
- **The list disagrees with `PlaceIndex` for a worktree whose folder no pane sits in** → the rank falls back to workspace order, and the place still appears; nothing is dropped for missing recency.

## Open Questions

- Whether the machine screen's repo header later adopts the same `PlaceGroupHeader` and rail (it would make the two screens one component). Deferred: it changes a screen this change does not touch, and the frames show the grammar is the same.
