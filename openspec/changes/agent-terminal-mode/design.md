# Design

## Context

A session the phone starts is a keeper session: `herdr-host keeper-daemon` runs
the agent's ACP adapter with piped stdio (no PTY) and the keeper opens a herdr
tab running `herdr-tui attach` (`rust/crates/keeper/src/pane.rs`,
`docs/AGENT_SESSIONS.md` "Shared sessions"). A session started on the desk is a
pane whose shell runs the agent's own CLI.

The app already has every call terminal mode needs, and they answer on all three
backends (herdr directly over the mux, herdr-core and rex through the host
helper's `tab.create` / `workspace.create`): `tab.create`, `workspace.create`,
`pane.send_input`, `pane.read` (`app/lib/data/services/herdr_api.dart:68-206`).
It also already opens a pane's terminal screen (`openAgent(context, PaneAgent(id,
paneId))`, `app/lib/ui/features/create/management_sheets.dart:35`).

Precedent for typing a command into a brand-new pane: `SessionLauncher` creates
a workspace and types a `cd` line into its shell, and its comment says why
`agent.start` is avoided — it is newer herdr, and herdr-core / rex answer
`unknown variant` (`app/lib/data/repositories/session_launcher.dart:47-50`).

## Goals / Non-Goals

- Goals: a terminal-mode launch with no protocol, host or Rust change; the two
  modes differing only in the launch call; ACP untouched.
- Non-Goals: a host-side `agent.terminal` method, using herdr's `agent.start`,
  chat/history for terminal sessions, and any ordering or sync beyond the
  board's reads.

## Decisions

### 1. The mode is an app-side branch of the start flow
The form's mode choice travels to the start call; ACP keeps calling
`AgentSessionRepository.start` (keeper), terminal mode calls a new
`TerminalLaunch` repository path that uses board calls only. Alternative: a host
method that starts either mode — rejected, it moves the decision into the helper,
needs a protocol field, and duplicates the ACP path that already works.
Alternative: per-machine stored setting — rejected by the owner (per-launch).

### 2. The tab lands by the session folder, not by a new workspace
The app picks the workspace from the board snapshot: the workspace whose folder
holds the session folder, deepest first, where a workspace's folder is its
`worktree.checkoutPath` (`herdr_models.dart:91`) or the cwd of its first pane
(the rule `MachineActions._folderOf` already uses,
`app/lib/ui/features/create/machine_actions.dart:97`). None holds it → make one
with `workspace.create(cwd:, label: '<agent> · <folder>', focus: false)`.
Alternative: let the host decide — it has the same facts only for herdr-core's
document, not for herdr or rex, so the app would still need a per-backend path.
Alternative: always a new workspace — leaves the person with two workspaces for
one folder, the reason `checkout_workspace` exists on the keeper side.

### 3. The agent's own command comes from the route
`AgentRoute` gains `tui`: the CLI and arguments that start the agent's own
interface (`omp`, `claude`, `codex`, `opencode`, `cursor-agent`), separate from
its ACP adapter (`claude-agent-acp`). `npxPackage` SHALL NOT be used for this:
the packages are ACP adapters, not the agent. The command line is built from
route constants and quoted with the existing `quoteShell`
(`session_launcher.dart:5`), then sent with `pane.send_input`.

### 4. A command that is not there is found by reading the pane
No preflight: the host's route probe knows ACP adapters only, and a native-CLI
probe would need a new host method. The app sends the line, then reads the pane
(`pane.read`) once after a short wait; the shell's own "not found" line (zsh,
bash, sh/dash, or a path that is not executable) is reported as "the agent did
not start" with that line. The tab stays — the person can fix the path or close
it — because removing a tab the person just made would hide the reason. Shipped
without a foreground check on purpose: an agent's TUI can take seconds to appear,
so "not the agent yet" is not a failed start, and a false alarm on a slow agent
is worse than the shell's own silence; the person is looking at the pane anyway.
Alternative: close the tab on failure — rejected, it breaks "never a silent
loss" and hides the shell's message.

### 5. The pane is the session, with both of its views
Terminal mode has no keeper id and no ACP attach: the pane id is the session's
identity (`PaneAgent(profileId, paneId)`), which is already the app's two-view
screen — terminal always, chat whenever the machine reports `agent_session`
for that pane (`agent_screens.dart:30-38`, `pane_bar.dart:55`). On herdr the chat
needs its hook (`connect_chat.dart` offers it); on herdr-core the host finds the
session from the files the process holds open (`docs/ARCHITECTURE.md`). So the
chat is not built by this change: the same pane that gives a keeper session only
chat gives a terminal session both, and no chat is drawn without a session to
read. What stays absent is keeper-only: the session list, keeper resume, and ACP
history. The start opens it in its terminal view (`AgentView.terminal`, the
`view:` argument of `openAgent`, `agent_navigation.dart:47`) instead of the
"Open agents as" preference, because the person asked for a terminal; the
existing `Show terminal` / `Show chat` action (`agentViewAction`,
`agent_navigation.dart:89`) keeps both reachable afterwards. Nothing is stored;
the board is rebuilt from the machine as it already is.

### 6. Naming
A workspace made for the session and its tab are named `<agent label> · <folder>`
through `workspace.create`'s and `tab.rename`'s label, matching what the keeper
names its herdr workspace.

## Risks / Trade-offs

- [Typing into a just-created shell is timing-sensitive] → send, then read the
  pane; on no agent within the wait, say so. Same pattern as the existing `cd`
  typing, which is in production.
- [A route's native CLI may be installed under a name the login shell has no
  PATH entry for] → the message is the shell's own line, and the person can type
  the right command in the pane they are already looking at.
- [A tab whose agent exited leaves a shell] → the tab stays until closed; the
  existing close confirmation says what stops.
- [Terminal session looks different from a chat session on the board] → intended:
  it is a pane, with a pane's status and keys; the proposal's copy says so before
  the start.

## Migration Plan

App-only, no stored format and no wire change: old and new machines behave the
same, and ACP remains the default. Rollback is removing the form option.
Verification the change needs: the start form's mode control; a unit test of the
workspace-for-folder pick (deepest, worktree, none); a test of the quoted
command line; and one manual run on herdr-core and one on herdr (unverified until
run on the phone).

## Open Questions

- Whether a later herdr `agent.start` (and its herdr-core / rex translation)
  should replace the typed line; today it would tie terminal mode to one version.
