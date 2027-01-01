# Spec Delta

## Purpose

Decides how the phone starts an agent on a machine — as a chat over ACP, or as
the agent's own command in a terminal — and where that session lands on the
machine's board.

## ADDED Requirements

### Requirement: The launch mode is chosen when the session starts
The new-session form SHALL offer two launch modes and SHALL start each session in
exactly one of them: **Chat (ACP)**, selected by default, and **Terminal**. The
choice SHALL NOT be remembered as a new default.

#### Scenario: The default is unchanged
- **WHEN** the person opens the new-session form and starts without choosing a mode
- **THEN** the session starts as a Chat (ACP) session, exactly as before this change

#### Scenario: The person chooses the terminal
- **WHEN** the person picks Terminal and starts a session for an agent in a folder
- **THEN** the session starts in terminal mode, and no keeper or ACP connection is made for it

### Requirement: Terminal mode runs the agent's own command
Terminal mode SHALL create a tab in the session's folder and type the agent's own
command line (its own CLI, not its ACP adapter) into that tab's shell. The agent
SHALL then run in the pane as it does when herdr starts it, and the phone SHALL
attach to that pane as a terminal.

#### Scenario: The agent runs in the pane
- **WHEN** terminal mode starts an agent whose own CLI is installed on the machine
- **THEN** the pane's foreground program is that CLI, the phone shows the pane's terminal, and keys typed on the phone reach it

#### Scenario: The command is missing
- **WHEN** the agent's own CLI is not installed on the machine
- **THEN** the app says the agent did not start and shows the pane's own message, and the tab stays until the person closes it

### Requirement: The tab lands where the folder is
Terminal mode SHALL put the tab in the workspace whose folder holds the session
folder — the deepest such workspace, a linked worktree's own among them — and
SHALL make a workspace in that folder when none holds it.

#### Scenario: A folder inside a worktree
- **WHEN** the session folder is inside a linked worktree's checkout that herdr has open
- **THEN** the tab is added to that worktree's workspace, not to a new one

#### Scenario: A folder with no workspace
- **WHEN** no workspace's folder holds the session folder
- **THEN** the app makes one workspace in that folder, named after the agent and the folder, and the tab is its first tab

### Requirement: The terminal session is a normal tab
A terminal-mode session SHALL be an ordinary tab on the board: its pane row,
terminal view, program status and alerts SHALL behave as for any other pane, and
closing the tab SHALL end the agent.

#### Scenario: Closing ends the agent
- **WHEN** the person closes the tab of a terminal-mode session
- **THEN** the agent's process ends with the tab, after the app's existing confirmation for closing

#### Scenario: Status and alerts
- **WHEN** the agent in the pane reports that it needs the person
- **THEN** the board and alerts show it exactly as they do for an agent started on the desk

### Requirement: A terminal session offers the pane's two views
A terminal-mode session SHALL be shown as the pane it is, with the app's
existing two views: its terminal always, and its chat when the machine reports
the agent's session for that pane. When the machine does not report one, the app SHALL offer its existing "set up chat" step instead of a chat. A
terminal-mode session SHALL open in its terminal view after the start, and its
two views SHALL stay reachable through the app's existing view action
(`Show terminal` / `Show chat`).

#### Scenario: Chat is there when the machine knows the session
- **WHEN** the pane of a terminal-mode session reports the agent's session
- **THEN** the app can show that chat as well as the terminal, from the pane's one bar

#### Scenario: Chat is offered, not faked
- **WHEN** the pane reports no agent session
- **THEN** the app shows the terminal and offers to set up chat, and never draws an empty chat

#### Scenario: The start opens as a terminal
- **WHEN** a terminal-mode session has just started
- **THEN** it opens in its terminal view, whatever the app's "Open agents as" setting says, and both views remain reachable from the pane's bar

### Requirement: Terminal mode says what it does not have
Before starting, the form SHALL say that a terminal session is a pane, not a
keeper session: no entry in the session list, no keeper resume, and no history
beyond what the agent itself writes. It SHALL NOT say there is no chat.

#### Scenario: The copy names only what is absent
- **WHEN** the person chooses Terminal in the form
- **THEN** the copy names the keeper-only things that are absent and does not claim chat is missing

### Requirement: Chat mode stays as it is
The Chat (ACP) mode SHALL keep today's behaviour: a keeper session, the chat,
permission cards, history, resume, and the herdr tab the keeper opens.

#### Scenario: Chat mode is untouched
- **WHEN** a session starts in Chat (ACP) mode
- **THEN** it behaves exactly as sessions did before this change
