# Proposal

## Why

The New agent session form offers the folders that are already open as one `Wrap` of identical pills (`RecentFolders`, `app/lib/ui/features/create/machine_field.dart:116`), each `shortPath(path)` — an absolute path cut from the front to its last two segments. The report is concrete: the list "is still a list, and ugly". What the person needs to choose a place (which repo, which checkout, which branch, whether anything is running there) is not on screen, and what is on screen is the least informative part of an absolute path. The same pill shape also does a second job one section lower, where it picks the agent.

The information already exists: `PlaceIndex` knows every repo with its open checkouts, `isLinked` and the checkout's own name (`app/lib/data/models/places.dart:18`); `MachineConnection.branchOf` knows the branch once `worktree.list` has been read; `closedCheckouts` knows the checkouts herdr has closed; the snapshot knows the agents working in each folder.

## What Changes

- The chips become a **place list**: one repo header per repo (`herdr-mobile · 4`, a `＋` for a new worktree), its checkouts hanging off one hairline rail. A checkout's title is its folder name, or `Main checkout` for the primary one — the words the machine screen already uses (`machine_repo_section.dart:118`). A branch is its second line, in mono, **only where it decides something**: inside a repo with several open checkouts. The right side says how many agents are there, in the status colour when one needs the person; the chosen place carries a tick. Folders no git repo owns stay as places under `Other folders`.
- The inline list is capped at two places plus a `Show all N places` row, because it sits inside a form and the Start bar owns the bottom of the screen.
- `Show all` opens **one `Open in` sheet**: a search field over repo, folder and branch, the same groups, `New worktree` per repo (which prefills the form with that repo's main checkout and the new-worktree choice), the checkouts herdr has closed with their reason and one-tap `Open`, and `Type a path instead` for a folder no list knows.
- Ordering: newest first, since the list answers "where was I". Inside a repo, the place that needs you comes first, then the main checkout, then the linked ones.
- The Folder field stays a path field and the checkout picker (`CheckoutField`) keeps owning this-folder / existing-checkout / new-worktree. A tapped place only fills the folder, exactly as a chip did, and never starts anything.
- Nothing new is fetched to decorate the inline list: it reads the branches the board already asks for (`loadBranchesOnce`), and the sheet asks `loadBranches(every: true)` once when it opens, on a live link only, so a repo with a single checkout and a closed one can be named. A failure leaves the list without branch lines and says nothing about it.
- `RecentFolders` and the `Wrap` of `shortPath` pills are removed. `shortPath` stays, because a folder no repo owns still needs a path tail, and the unit test that pins it (`app/test/ui/chip_and_pane_label_test.dart:47`) stays with it.

Out of scope: the machine screen and the board (they keep their own repo sections and pane rows), the checkout picker's behaviour, any change to the wire, the Rust helper, or the way a session is started.

## Capabilities

### New Capabilities

- `place-picker`: how the start form names and lists a place to work in — a herdr space, a linked checkout or a plain folder — as a repo-grouped list plus one sheet, what each row is allowed to say (folder, main-versus-linked, branch, agents), the order, the cap, the closed checkouts it may reopen, and what it reads and when.

### Modified Capabilities

None. No existing capability spec describes this form: `chat-pictures` is the chat's pictures and `file-export` is saving a photo.

## Impact

- `app/lib/ui/features/create/`: `machine_field.dart` loses `RecentFolders`; a new `place_list.dart` (the list, the row, the group header) and `place_sheet.dart` (`Open in`); `new_agent_session_screen.dart` uses them; `new_agent_session_view_model.dart` exposes the places and asks for branches; `session_prefill.dart` gains the new-worktree choice.
- `app/lib/ui/core/rows.dart`: `ListRow` gains a horizontal inset and a subtitle style, because the form's card inset is 16 and a branch is mono — cheaper than a second row widget.
- `app/lib/data/models/`: a `placesForForm(snapshot)` build beside `PlaceIndex` (repo groups plus the plain spaces from `recentFolders`), with the order and the counts worked out once per snapshot.
- `app/lib/data/repositories/machine_connection.dart`: `loadBranches(every: true)` is already there for the machine screen; the sheet calls it, and `closedCheckouts`/`repoRootOf` are read as they are. `HerdrApi.openWorktree` is already there for the removal flow.
- Tests: the widget test that pins a chip (`app/test/ui/chip_and_pane_label_test.dart`), a new place-list widget test with realistic and worst-case data, a sheet test with a fake `HerdrApi`, and a data test for the merge and order.
- Docs: `docs/DESIGN.md` (the place list as a shared component, the branch-only-where-it-decides rule) and a new `docs/screens/start-session.md` for the form's settled behaviour.
- Design reference: `local/workspace-list-ref.figcraft` (frames `00`–`07`), which the implementation should match in shape rather than redraw.
