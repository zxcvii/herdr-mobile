# Proposal

## Why

A session the phone starts is always an ACP keeper session: the agent runs
without a PTY (`omp acp`), and the tab herdr shows runs `herdr-tui attach`, a
viewer of its own. A session the person starts in herdr runs the agent's own CLI
in a pane. Two sessions of the same agent therefore look and behave differently
depending on where they were started — different keys, different scrollback,
different permission prompts — and the person at the desk cannot use the agent's
own interface on a session the phone began. Some agents are only startable from
the phone when an ACP adapter exists at all.

## What Changes

- The new-session form gains a per-launch mode, default **Chat (ACP)**:
  - **Chat (ACP)** — today's path, unchanged: keeper, ACP, chat, permission
    cards, history and resume.
  - **Terminal** — the agent's own CLI in a herdr pane, exactly as herdr starts
    it, and the phone attaches as a terminal.
- Terminal mode: the app finds the workspace whose folder holds the session
  folder (deepest wins, a linked worktree's own), else makes one, adds a tab in
  that folder, types the agent's own command line into its shell, names the tab
  after the agent and folder, and opens the pane screen. No keeper is started.
- A route gains the agent's own command (`tui`: binary and arguments, e.g.
  `omp`, `claude`, `codex`, `opencode`, `cursor-agent`), distinct from its ACP
  adapter binary (`claude-agent-acp`). A route whose own CLI is not installed on
  that machine: the option is offered with a reason, or the start says why.
- The pane is a normal tab: board row, terminal view, keys, program status and
  alerts as for any pane; closing the tab ends the agent (existing confirm).
- A terminal session is an ordinary pane, so it keeps the app's two views:
  its terminal always, and its chat whenever the machine reports the agent's
  session for that pane (herdr's hook, or herdr-core's own discovery).
  Keeper-only things do not exist for it — no session-list entry, no keeper
  resume, no ACP history — and the form says exactly that, not "no chat".
- Chat mode (ACP) keeps its own chat-only screen, unchanged.
- **BREAKING** none: ACP stays the default, the old path is untouched.

## Capabilities

### New Capabilities

- `agent-launch`: how the phone starts an agent on a machine — which mode it
  starts in (chat over ACP, or the agent's own terminal), where it lands on the
  machine's board, and what the person is told when it cannot start.

### Modified Capabilities

- none. The chat and terminal surfaces themselves do not change; only the start
  path and its two outcomes.

## Impact

- `app/lib/ui/features/create/new_agent_session_*` (the mode choice), the start
  flow, and `app/lib/data/acp/agent_host.dart` (the new route command).
- The existing app calls only: `tab.create` / `workspace.create` over the mux,
  `pane.send_input`, and `openAgent` for the pane screen. No host protocol,
  keeper or Rust change; no worktree change beyond reusing the folder it made.
- `docs/AGENT_SESSIONS.md` and `docs/ARCHITECTURE.md` (the second way a session
  starts), `docs/DESIGN.md` only if the form's control set changes.
- Out of scope: making `herdr-tui` look like the agent's CLI, and any sync of
  tabs between herdr and the phone beyond the board's existing reads.
