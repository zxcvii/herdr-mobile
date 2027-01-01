// A session started as a terminal: which workspace the tab lands in, the
// command typed into it, and what the shell says when it cannot start the agent.
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/acp/agent_host.dart';
import 'package:herdr_mobile/data/models/herdr_models.dart';
import 'package:herdr_mobile/data/repositories/session_launcher.dart' show FolderNotFoundException;
import 'package:herdr_mobile/data/repositories/terminal_launch.dart';

import 'package:herdr_mobile/data/services/herdr_transport.dart' show HerdrApiException;

import 'support/create_harness.dart';
import 'support/fake_transport.dart';
import 'support/herdr_stub.dart';

/// A snapshot with the workspaces, their worktrees and the folders their panes
/// sit in, the way `session.snapshot` reports them.
Snapshot _snapshot({
  required List<({String id, String? checkout, bool linked})> workspaces,
  required List<({String ws, String cwd})> panes,
}) {
  final json = snapshotJson(
    workspaces: [for (final w in workspaces) (id: w.id, label: w.id)],
    panes: [for (final p in panes) (id: '${p.ws}:p', ws: p.ws, agent: null, status: 'idle')],
  );
  final wsRows = (json['workspaces'] as List).cast<Map<String, dynamic>>();
  for (var i = 0; i < workspaces.length; i++) {
    final checkout = workspaces[i].checkout;
    if (checkout == null) continue;
    wsRows[i]['worktree'] = {
      'repo_key': '/r/app',
      'repo_name': 'app',
      'repo_root': '/r/app',
      'checkout_path': checkout,
      'is_linked_worktree': workspaces[i].linked,
    };
  }
  final paneRows = (json['panes'] as List).cast<Map<String, dynamic>>();
  for (var i = 0; i < panes.length; i++) {
    paneRows[i]['cwd'] = panes[i].cwd;
  }
  return Snapshot.fromJson(json);
}

/// A machine whose herdr answers the calls a terminal start makes.
Future<({CreateHarness h, HerdrStub stub})> _machine(Snapshot snapshot) async {
  final h = await CreateHarness.create([(profile: profileOf('a', 'studio-mac'), snapshot: snapshot.toJson())]);
  return (h: h, stub: h.stubs['a']!);
}

void main() {
  group('the workspace a session folder belongs to', () {
    test('a linked worktree wins over the repo it came from', () {
      final snapshot = _snapshot(
        workspaces: const [
          (id: 'wMain', checkout: '/r/app', linked: false),
          (id: 'wWt', checkout: '/r/app/worktrees/quiet', linked: true),
        ],
        panes: const [(ws: 'wMain', cwd: '/r/app'), (ws: 'wWt', cwd: '/r/app/worktrees/quiet')],
      );
      expect(workspaceHolding(snapshot, '/r/app/worktrees/quiet/src')?.id, 'wWt');
      expect(workspaceHolding(snapshot, '/r/app')?.id, 'wMain', reason: 'the repo’s own folder is its workspace');
    });

    test('the repo’s workspace holds a folder inside it when no worktree does', () {
      final snapshot = _snapshot(
        workspaces: const [(id: 'wMain', checkout: '/r/app', linked: false)],
        panes: const [(ws: 'wMain', cwd: '/r/app')],
      );
      expect(workspaceHolding(snapshot, '/r/app/sub/dir')?.id, 'wMain');
      expect(workspaceHolding(snapshot, '/r/app/')?.id, 'wMain', reason: 'a trailing slash is the same folder');
    });

    test('the deepest of several holding workspaces wins', () {
      final snapshot = _snapshot(
        workspaces: const [
          (id: 'wOuter', checkout: '/r/app', linked: false),
          (id: 'wInner', checkout: null, linked: false),
        ],
        panes: const [(ws: 'wOuter', cwd: '/r/app'), (ws: 'wInner', cwd: '/r/app/inner')],
      );
      expect(workspaceHolding(snapshot, '/r/app/inner/file')?.id, 'wInner');
    });

    test('a folder no workspace holds has none', () {
      final snapshot = _snapshot(
        workspaces: const [(id: 'wMain', checkout: '/r/app', linked: false)],
        panes: const [(ws: 'wMain', cwd: '/r/app')],
      );
      expect(workspaceHolding(snapshot, '/elsewhere/place'), isNull);
      expect(workspaceHolding(snapshot, '/r/application'), isNull, reason: 'a prefix is not a folder inside');
    });
  });

  group('the command a terminal starts', () {
    test('every route names its own CLI, quoted, and never its ACP adapter', () {
      for (final route in agentRoutes) {
        expect(route.tui, isNotEmpty, reason: '${route.id} has no terminal command');
        final command = tuiCommand(route)!;
        expect(command, startsWith("'${route.tui.first}'"));
        expect(command.split(' '), hasLength(route.tui.length), reason: 'one quoted word per part');
        if (route.npxPackage case final package?) {
          expect(command, isNot(contains(package)), reason: '${route.id} would run its ACP adapter');
        }
      }
    });

    test('a folder with a quote or a space is one quoted word', () {
      expect(terminalLabel(agentRouteById('omp')!, '/r/my project'), 'omp · my project');
      expect(terminalLabel(agentRouteById('omp')!, '/r/my project/'), 'omp · my project');
      expect(tuiCommand(const AgentRoute(id: 'x', label: 'x', binary: 'x', tui: ['x', "y'z"])), "'x' 'y'\\''z'");
    });
  });

  group('starting the agent in a pane', () {
    test('an existing workspace gets the tab in the session folder, named after it', () async {
      final snapshot = _snapshot(
        workspaces: const [(id: 'w1', checkout: '/r/app', linked: false)],
        panes: const [(ws: 'w1', cwd: '/r/app')],
      );
      final m = await _machine(snapshot);
      m.stub.on['tab.create'] = (_) => {
        'type': 'tab_created',
        'tab': {'tab_id': 'w1:t2'},
        'root_pane': {'pane_id': 'w1:p2'},
      };
      m.stub.on['tab.rename'] = (_) => {'type': 'ok'};
      m.stub.on['pane.send_input'] = (_) => {'type': 'ok'};

      final launched = await TerminalLaunch(
        m.h.connection('a'),
        agentWait: Duration.zero,
      ).start(route: agentRouteById('omp')!, folder: '/r/app/sub');

      expect(launched.paneId, 'w1:p2');
      expect(launched.problem, isNull);
      expect(m.stub.paramsOf('tab.create').single, {'workspace_id': 'w1', 'cwd': '/r/app/sub', 'focus': false});
      expect(m.stub.paramsOf('tab.rename').single, {'tab_id': 'w1:t2', 'label': 'omp · sub'});
      expect(m.stub.paramsOf('pane.send_input').single, {
        'pane_id': 'w1:p2',
        'text': "'omp'",
        'keys': ['enter'],
      });
      expect(m.stub.methods, ['tab.create', 'pane.send_input', 'tab.rename'], reason: 'named once the tab is adopted');
      m.h.dispose();
    });

    test('a folder with no workspace gets one, named after the agent and the folder', () async {
      final m = await _machine(_snapshot(workspaces: const [], panes: const []));
      m.stub.on['workspace.create'] = (params) =>
          workspaceCreated(workspace: 'w9', cwd: params['cwd'] as String?, label: params['label'] as String?);
      m.stub.on['tab.rename'] = (_) => {'type': 'ok'};
      m.stub.on['pane.send_input'] = (_) => {'type': 'ok'};

      final launched = await TerminalLaunch(
        m.h.connection('a'),
        agentWait: Duration.zero,
      ).start(route: agentRouteById('claude')!, folder: '/r/proj');

      expect(launched.paneId, 'w9:p1');
      expect(m.stub.paramsOf('workspace.create').single, {
        'cwd': '/r/proj',
        'label': 'Claude Code · proj',
        'focus': false,
      });
      expect(m.stub.paramsOf('pane.send_input').single['text'], "'claude'");
      m.h.dispose();
    });

    test('a shell that cannot start the agent says so, and the pane is still the session', () async {
      final snapshot = _snapshot(
        workspaces: const [(id: 'w1', checkout: '/r/app', linked: false)],
        panes: const [(ws: 'w1', cwd: '/r/app')],
      );
      final m = await _machine(snapshot);
      m.stub.on['tab.create'] = (_) => {
        'type': 'tab_created',
        'tab': {'tab_id': 'w1:t2'},
        'root_pane': {'pane_id': 'w1:p2'},
      };
      m.stub.on['tab.rename'] = (_) => {'type': 'ok'};
      m.stub.on['pane.send_input'] = (_) => {'type': 'ok'};
      m.stub.on['pane.read'] = (_) => {
        'type': 'pane_read',
        'read': {'text': 'some noise\nzsh:1: command not found: omp\nrest', 'truncated': false},
      };

      final launched = await TerminalLaunch(
        m.h.connection('a'),
        agentWait: const Duration(milliseconds: 1),
      ).start(route: agentRouteById('omp')!, folder: '/r/app/sub');

      expect(launched.paneId, 'w1:p2', reason: 'the tab stays: the person can fix it');
      expect(launched.problem, 'zsh:1: command not found: omp');
      m.h.dispose();
    });

    test('a tab the desktop app has not adopted yet is named after a retry', () async {
      final snapshot = _snapshot(
        workspaces: const [(id: 'w1', checkout: '/r/app', linked: false)],
        panes: const [(ws: 'w1', cwd: '/r/app')],
      );
      final m = await _machine(snapshot);
      m.stub.on['tab.create'] = (_) => {
        'type': 'tab_created',
        'tab': {'tab_id': 'w1:t2'},
        'root_pane': {'pane_id': 'w1:p2'},
      };
      m.stub.on['pane.send_input'] = (_) => {'type': 'ok'};
      var tries = 0;
      m.stub.on['tab.rename'] = (_) {
        tries++;
        // The layout document has no such tab yet: the desktop app is still
        // adding the terminal it was just given.
        if (tries < 3) throw const HerdrApiException('invalid_request', 'no such tab');
        return {'type': 'ok'};
      };

      final launched = await TerminalLaunch(
        m.h.connection('a'),
        agentWait: Duration.zero,
      ).start(route: agentRouteById('omp')!, folder: '/r/app/sub');

      expect(launched.paneId, 'w1:p2');
      expect(m.stub.paramsOf('tab.rename'), hasLength(3));
      expect(m.stub.paramsOf('tab.rename').last, {'tab_id': 'w1:t2', 'label': 'omp · sub'});
      m.h.dispose();
    });

    test('a name that never sticks does not fail the start', () async {
      final snapshot = _snapshot(
        workspaces: const [(id: 'w1', checkout: '/r/app', linked: false)],
        panes: const [(ws: 'w1', cwd: '/r/app')],
      );
      final m = await _machine(snapshot);
      m.stub.on['tab.create'] = (_) => {
        'type': 'tab_created',
        'tab': {'tab_id': 'w1:t2'},
        'root_pane': {'pane_id': 'w1:p2'},
      };
      m.stub.on['pane.send_input'] = (_) => {'type': 'ok'};
      m.stub.on['tab.rename'] = (_) => throw const HerdrApiException('invalid_request', 'no such tab');

      final launched = await TerminalLaunch(
        m.h.connection('a'),
        agentWait: Duration.zero,
      ).start(route: agentRouteById('omp')!, folder: '/r/app/sub');

      expect(launched.paneId, 'w1:p2', reason: 'the session is the pane, not its name');
      expect(launched.problem, isNull);
      expect(m.stub.paramsOf('tab.rename'), hasLength(3), reason: 'three tries, then left unnamed');
      m.h.dispose();
    });

    test('a folder herdr fell back on is closed again and said', () async {
      final m = await _machine(_snapshot(workspaces: const [], panes: const []));
      m.stub.on['workspace.create'] = (_) => workspaceCreated(workspace: 'w9', cwd: '/home/dev', label: 'omp · nope');
      m.stub.on['workspace.close'] = (_) => {'type': 'ok'};

      await expectLater(
        TerminalLaunch(
          m.h.connection('a'),
          agentWait: Duration.zero,
        ).start(route: agentRouteById('omp')!, folder: '/r/nope'),
        throwsA(isA<FolderNotFoundException>()),
      );
      expect(m.stub.paramsOf('workspace.close').single, {'workspace_id': 'w9'});
      expect(
        m.stub.paramsOf('pane.send_input'),
        isEmpty,
        reason: 'nothing is typed into a folder the person did not name',
      );
      m.h.dispose();
    });
  });
}
