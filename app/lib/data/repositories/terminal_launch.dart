import '../acp/agent_host.dart';
import '../models/herdr_models.dart';
import 'machine_connection.dart';
import 'session_launcher.dart' show FolderNotFoundException, quoteShell;

/// Where a workspace works: its worktree's checkout, else the cwd of its first
/// pane that has one (`/`-absolute: a shell's `~` is not a folder to compare).
/// Used wherever a folder has to be named for a workspace, both ways round
/// ([workspaceHolding] and `MachineActions._folderOf`).
String? workspaceFolder(Snapshot snapshot, Workspace workspace) {
  final checkout = workspace.worktree?.checkoutPath;
  if (checkout != null && checkout.startsWith('/')) return _trimSlash(checkout);
  for (final tab in snapshot.tabsOf(workspace.id)) {
    for (final pane in snapshot.panesOf(tab.id)) {
      final cwd = pane.cwd;
      if (cwd != null && cwd.startsWith('/')) return _trimSlash(cwd);
    }
  }
  return null;
}

/// The workspace whose folder holds [folder], the deepest one when several do
/// (a linked worktree inside the repo it came from wins), else null.
Workspace? workspaceHolding(Snapshot snapshot, String folder) {
  final here = _trimSlash(folder.trim());
  Workspace? best;
  var bestLength = -1;
  Workspace? mainCheckout;
  var mainLength = -1;
  for (final workspace in snapshot.workspaces) {
    final found = workspaceFolder(snapshot, workspace);
    if (found == null) continue;
    if (here != found && !here.startsWith('$found/')) continue;
    if (workspace.worktree?.isLinked == true) {
      if (found.length > bestLength) {
        best = workspace;
        bestLength = found.length;
      }
    } else if (found.length > mainLength) {
      // The repo's own workspace is the person's: a session there is a session
      // in that folder, but a worktree's workspace is the closer answer.
      mainCheckout = workspace;
      mainLength = found.length;
    }
  }
  return best ?? mainCheckout;
}

/// The shell line that starts [route]'s own CLI, one quoted word per part; null
/// when the route names no terminal command. Quoted like every line the app
/// types into a remote shell ([quoteShell]).
String? tuiCommand(AgentRoute route) {
  if (route.tui.isEmpty) return null;
  return [for (final word in route.tui) quoteShell(word)].join(' ');
}

/// What the session's tab and workspace are called: the agent, then the folder.
String terminalLabel(AgentRoute route, String folder) {
  final name = folder.length > 1 ? folder.replaceFirst(RegExp(r'/$'), '').split('/').last : folder;
  return name.isEmpty ? route.label : '${route.label} · $name';
}

/// Starts an agent as its own command in a herdr tab: the session's folder's
/// workspace (else a workspace made for it), a new tab there, the command
/// typed into its shell. The pane is then the session; the phone attaches to
/// it as a terminal, and reads it as a chat when the machine reports the agent
/// session (`docs/AGENT_SESSIONS.md`, "Starting a session as a terminal").
class TerminalLaunch {
  TerminalLaunch(this.machine, {this.agentWait = const Duration(milliseconds: 1200)});

  final MachineConnection machine;

  /// How long the pane is looked at for the shell's own "I cannot start it"
  /// line, before the start is taken as good. Tests pass [Duration.zero].
  final Duration agentWait;

  /// The shell's messages for a command that is not there: zsh, bash and
  /// sh/dash, and a path that is not executable.
  static final RegExp _missing = RegExp(
    r'command not found|not found:|No such file or directory|executable file not found',
  );

  /// Starts [route]'s own CLI in [folder]. Returns the new pane and, when the
  /// shell could not start the agent, the pane's own line saying why (the tab
  /// stays: the person can fix the command or close it). Throws what the
  /// herdr calls throw, and [FolderNotFoundException] when herdr fell back to
  /// the home folder (its workspace is closed again first).
  Future<({String paneId, String? problem})> start({required AgentRoute route, required String folder}) async {
    final command = tuiCommand(route);
    if (command == null) throw StateError('${route.label} has no command for a terminal');
    final label = terminalLabel(route, folder);
    final snapshot = machine.snapshot;

    String tabId;
    String paneId;
    final workspace = workspaceHolding(snapshot, folder);
    if (workspace != null) {
      final created = await machine.api.createTab(workspaceId: workspace.id, cwd: folder, focus: false);
      tabId = created.tabId;
      paneId = created.rootPaneId;
    } else {
      final made = await machine.api.createWorkspace(cwd: folder, label: label, focus: false);
      final actual = made.cwd;
      if (actual != null && _trimSlash(actual) != _trimSlash(folder)) {
        try {
          await machine.api.closeWorkspace(made.workspaceId);
        } on Exception {
          // Left behind, it is an empty shell the person can close.
        }
        throw FolderNotFoundException(folder, actual);
      }
      tabId = made.tabId;
      paneId = made.rootPaneId;
    }

    await machine.api.sendLine(paneId, command);

    String? problem;
    if (agentWait > Duration.zero) {
      await Future<void>.delayed(agentWait);
      try {
        final read = await machine.api.readPane(paneId, lines: 30);
        final line = _missing.firstMatch(read.text);
        if (line != null) {
          final start = read.text.lastIndexOf('\n', line.start) + 1;
          final end = read.text.indexOf('\n', line.end);
          final said = read.text.substring(start, end == -1 ? read.text.length : end).trim();
          problem = said.length > 240 ? '${said.substring(0, 240)}…' : said;
        }
      } on Exception {
        // The start stands: a read that fails says nothing about the agent.
      }
      try {
        await machine.refresh().timeout(const Duration(seconds: 5));
      } on Exception {
        // Offline or slow: events bring the board up to date later.
      }
    }
    await _nameTab(tabId, label);
    return (paneId: paneId, problem: problem);
  }

  /// Names [tabId] [label], after the terminal has had time to be adopted: on
  /// herdr-core the desktop app adds the tab to its layout document a moment
  /// after `terminal.run`, and a rename that arrives first finds no tab and
  /// fails. A few tries, then the name is left out — naming is not the
  /// session, the pane below is.
  Future<void> _nameTab(String tabId, String label) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await machine.api.renameTab(tabId, label);
        return;
      } on Exception {
        if (attempt == 2) return;
        await Future<void>.delayed(_nameRetry);
      }
    }
  }

  /// How long between the rename tries of a tab that is not adopted yet.
  static const _nameRetry = Duration(milliseconds: 250);
}

/// One trailing slash dropped, so two spellings of one folder compare equal.
String _trimSlash(String path) => path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path;
