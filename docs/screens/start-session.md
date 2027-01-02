# New agent session (the form)

How the form that starts an agent on a machine is laid out, what each part
does, and where its decisions live. The design system (tokens, kit, motion,
words) is `docs/DESIGN.md`; the place list is the system's component, so this
file says what the form does with it, not what it looks like.

## The moment

On the train, something on a machine needs work, or the person wants a new
agent somewhere they already run one. They pick a machine, a place, an agent,
and leave. Seconds, one hand, a flaky radio. Nothing here is a place to
browse: every control either removes a decision or is the one decision.

## Shape

One scrolling column under a pinned Start bar.

1. **`Where`** — `MachineField` (a sheet of the online machines; with one it
   only says where), the **Folder** field (`LabeledField`, mono, absolute
   path, `~` allowed on a shell backend, its Browse button opening the
   machine's folder picker), then the **place list**.
2. **`CheckoutField`**, only when the typed folder is in a git repo: this
   folder, an existing checkout, or a new worktree (which reveals the
   `Branch` field). It reads the repo through one `worktree.list` for that
   folder, never for the whole fleet.
3. **`Agent`** — one chip per agent route the machine has installed; the ones
   it does not are kept, dimmed, with one line saying why (`Not installed on
   build-box: omp, pi`).
4. **`Past sessions`** — a row into the machine's kept conversations, opened on
   the folder's repo when one is typed.
5. The **Start bar**: `Start` (accent, goes back and says what started) and
   `Start and open` (neutral, goes to the chat). The keyboard's Done is Start.

Nothing on this form starts something except those two buttons, held to by
`_StartBar`. A place, a checkout and a branch only fill fields.

## The place list

Full rules: `docs/DESIGN.md`, "The place list". What the form does with it:

- **Where a repo comes from.** The groups are built from herdr's workspace
  provenance when it reports one, and otherwise from the machine's own `.git`
  files (read once per connection, links resolved). A workspace herdr-core
  names after the machine's user (`switch`) is not a name the person typed and
  never becomes a title.
- **One group per place.** Even a repo with a single checkout is a group with a
  header and a `Main checkout` row: the row that stood alone, named by its
  folder while the next repo's said `Main checkout`, made the person compare
  each row to learn which it was. A folder no repo owns (`amba-supplier` is one)
  is a group of one headed by its name, its row `No checkout`: no count, no
  `＋` — a folder with no `.git` has no worktree to start.
- **Alive first.** A group with an agent that needs the person, or is working,
  comes before folders nobody is in; then the group whose place was used most
  recently. The form shows two rows, so they are spent where work is happening.
- **Two places, then `Show all N places`.** The form's height is what the
  Start bar and the keyboard compete for, so the list never grows past two
  rows, and the sheet's own total is that same number (a closed checkout is
  counted by its repo's header, not by the machine total).
- **A tap fills the Folder field** with the checkout's path, runs the
  checkout lookup at once (not after the typing pause: the person did not
  type), and closes the sheet when the tap came from there.
- **`New worktree` on a repo's header** (the `＋`, the same control inline and
  in the sheet) fills the folder with that repo's main checkout — taken from
  the repo, not from whatever row a search or the cap left on screen — and
  marks the form to choose `NewWorktree` as soon as the folder's checkouts
  land, so the Branch field is already there.
- **A closed checkout** (one herdr reported closed, and only when a main
  checkout exists to open it from) is dimmed with the word `closed` and an
  `Open` action. `Open` calls `worktree.open` with `focus: false` — the
  desktop's view is not the phone's to move — then fills the folder. A refusal
  is said in words above the list and the row stays closed; the same tap
  retries. Offline, that action is inert (nothing else about the row is).
- **Offline**, the rows are the last snapshot, dimmed glyphs, one line under
  the header saying the machine is offline. They stay tappable: filling a
  field costs nothing, and Start has its own refusal.
- **No places at all**: the section is absent. The Folder field and Browse
  remain the way in.

## What it reads, and when

- The inline list asks `loadBranchesOnce()`: grouped repos only, one
  `worktree.list` per repo, at most once per app run, nothing while the link
  is down. The board asks the same read, so most forms pay nothing.
- The `Open in` sheet asks `loadBranches(every: true)` once per connection
  (so a repo with one checkout is named by its branch and its closed checkout
  listed); a round that failed for every repo is asked again next time.
- Nothing polls, retries or fetches to decorate the list. A branch line that
  has not arrived is absent, and appears in place when it does.

## Failures

- No machine online: the form says so, Start is inert, no list.
- A folder that is no repo, a repo herdr does not trust, a herdr without
  worktrees: no `Checkout` row, no error. Changing the folder is the recovery.
- The machine went offline since it was chosen: `MachineField` says
  `That machine went offline. Pick another.` and the form does not start
  somewhere else.
- A start that fails: the error line above the Start bar says what happened and
  what to do, in `describeError`'s words, and the typed text is kept.
