# Tasks

## 1. Route command and workspace pick

- [x] 1.1 Add `tui` (the agent's own CLI and arguments) to `AgentRoute` in `app/lib/data/acp/agent_host.dart` for every route, with a comment where the native name differs from the ACP adapter (claude, codex, copilot, antigravity, deepseek), and never from `npxPackage`. Verify: a test asserting every `agentRoutes` entry has a non-empty `tui` command and that none is built from `npxPackage` (`flutter test test/agent_host_test.dart` or the file that holds route tests).
- [x] 1.2 Add the board lookup "workspace whose folder holds this folder" (deepest wins; a workspace's folder is its `worktree.checkoutPath` or its first pane's cwd) next to `MachineActions._folderOf` and reuse it from both places. Verify: unit tests over a synthetic `Snapshot` for a folder inside a linked worktree, a folder inside a nested workspace, and a folder no workspace holds.
- [x] 1.3 Build the quoted command line for a route (binary and each argument through `quoteShell`) and its label `<agent label> · <folder>`. Verify: unit tests for a folder with a space and a quote, and for a route whose args are empty.

## 2. The terminal launch path

- [x] 2.1 Add `TerminalLaunch` (next to `SessionLauncher`): pick the workspace or make one (`workspace.create`, `focus: false`, label), `tab.create` in that folder, `pane.send_input` the command line, `tab.rename` the tab, and return the pane id. Verify: tests against the scripted transport used by `test/herdr_api_manage_test.dart`, asserting the exact requests for both the existing-workspace and new-workspace cases.
- [x] 2.2 Report a start that did not take: read the pane after sending and, when the shell says the command is missing, return that pane line as the reason while the tab stays (no foreground check: a slow agent TUI is not a failed start, see design §4). Verify: tests with a transport that answers a shell error, and one whose pane reads clean.
- [x] 2.3 Write the second way a session starts into `docs/AGENT_SESSIONS.md` (and the one line it needs in `docs/ARCHITECTURE.md` "Requests through herdr's API"), marked unverified where it was not run on a phone. Verify: the docs name the calls the code makes, read from the shipped `terminal_launch.dart`.

## 3. Form and screens

- [x] 3.1 Add the per-launch mode choice to the new-session form, **Chat (ACP)** selected by default and nothing remembered, in the app's existing control style (no new pattern). Verify: widget tests that the default start goes through `AgentSessionRepository.start`, and that choosing Terminal goes through `TerminalLaunch` only.
- [x] 3.2 Say before the start that a terminal session is a pane: no session-list entry, no keeper resume, no history of its own — and not that chat is missing, in the form and only while terminal mode is chosen. Verify: widget test of the copy's presence per mode.
- [x] 3.3 After a terminal start, open the pane through `openAgent(context, PaneAgent(profileId, paneId), view: AgentView.terminal)` — its terminal view, not the app's "Open agents as" default — and never a keeper `SessionAgent` screen. Verify: a widget/navigation test with a scripted start and a setting that says chat.
- [x] 3.4 Keep terminal-mode sessions out of the ACP session list and keeper resume surfaces (they are panes), while the board lists them as any tab. Verify: a test that a started terminal pane appears in the board snapshot's panes and not in the repository's sessions.
- [x] 3.5 Keep the pane's two views reachable for a terminal session: the bar's other-view action with a pane that reports `agent_session`, and the set-up-chat offer with one that does not, reusing `PaneTopBar` and `showConnectChat` unchanged. Verify: widget tests with a snapshot pane carrying `agent_session` and one without, asserting the chat opens in the first and only the offer in the second.

## 4. Integration checks

- [x] 4.1 Run `tool/check.sh` and report the result; states in the change's summary which checks were run and which were not.
- [ ] 4.2 On a phone against a machine with herdr-core and against one with herdr: start an agent in terminal mode in a folder inside a worktree and in a folder with no workspace, and confirm the tab lands in the worktree's space and a new workspace respectively, that keys reach the agent, and that closing the tab ends it. Mark in the summary what was not run.

## Workflow follow-up

- Archive the change after the review requirements of the project are satisfied.
- Verify the archived specs and that `docs/` still matches the shipped behaviour.
