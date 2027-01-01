// The launch mode the new-session form offers: chat over ACP (the default,
// unchanged) or the agent's own command in a terminal, which starts a pane and
// no keeper.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/machine_profile.dart';
import 'package:herdr_mobile/data/repositories/agent_session.dart';
import 'package:herdr_mobile/data/repositories/agent_session_repository.dart';
import 'package:herdr_mobile/data/repositories/agent_session_settings.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/features/agent_session/agent_session_screen.dart';
import 'package:herdr_mobile/ui/features/create/new_agent_session_screen.dart';
import 'package:herdr_mobile/ui/features/pane/pane_screen.dart';
import 'package:provider/provider.dart';

import '../support/fake_agent_host.dart';
import '../support/herdr_stub.dart';
import 'board_support.dart';
import 'ui_harness.dart';

class _MemoryStore implements AgentSessionStore {
  AgentSessionMemory memory = const AgentSessionMemory();

  @override
  Future<AgentSessionMemory> read() async => memory;

  @override
  Future<void> write(AgentSessionMemory memory) async => this.memory = memory;
}

MachineProfile _machine(String id, String label) =>
    MachineProfile(id: id, label: label, host: '$id.example', username: 'dev');

class _Env {
  _Env(this.h, this.repo, this.hosts, this.settings);

  final BoardHarness h;
  final AgentSessionRepository repo;
  final Map<String, FakeAgentHost> hosts;
  final AgentSessionSettings settings;

  FakeAgentHost host(String id) => hosts.putIfAbsent(id, FakeAgentHost.new);
}

/// One online machine whose herdr answers the calls a terminal start makes.
Future<_Env> _env() async {
  final h = await BoardHarness.create([(profile: _machine('a', 'studio-mac'), snapshot: snapshotWith(const []))]);
  h.transports['a']!
    ..answers['workspace.create'] = workspaceCreated(workspace: 'w9', cwd: '/home/dev/api', label: 'omp · api')
    ..answers['tab.rename'] = {'type': 'ok'}
    ..answers['pane.send_input'] = {'type': 'ok'};
  final hosts = <String, FakeAgentHost>{};
  final repo = AgentSessionRepository(
    fleet: h.fleet,
    hostFor: (c) => hosts.putIfAbsent(c.profile.id, FakeAgentHost.new),
  );
  final settings = AgentSessionSettings(_MemoryStore());
  await settings.load();
  return _Env(h, repo, hosts, settings);
}

Future<void> _openForm(WidgetTester tester, _Env e) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  tester.view
    ..physicalSize = const Size(360, 800) * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ...e.h.providers,
        ListenableProvider<AgentSessions>.value(value: e.repo),
        ChangeNotifierProvider.value(value: e.settings),
      ],
      child: MaterialApp(theme: AppTheme.dark(), home: const NewAgentSessionScreen()),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _teardown(WidgetTester tester, _Env e) async {
  await tester.pumpWidget(const SizedBox());
  e.repo.dispose();
  e.h.dispose();
}

Finder _folderField() => find.descendant(
  of: find.byWidgetPredicate((w) => w is LabeledField && w.label == 'Folder'),
  matching: find.byType(TextFormField),
);

Future<void> _startAndOpen(WidgetTester tester) async {
  await tester.ensureVisible(find.widgetWithText(AppButton, 'Start and open'));
  await tester.tap(find.widgetWithText(AppButton, 'Start and open'));
  // The terminal start looks at the pane for a moment first (its agent wait).
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('the launch mode', () {
    testWidgets('starts as Chat (ACP); Terminal says only what a terminal session lacks', (tester) async {
      final e = await _env();
      await _openForm(tester, e);

      expect(find.text('Chat (ACP)'), findsOneWidget);
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.textContaining('No session list'), findsNothing);

      await tester.ensureVisible(find.text('Terminal'));
      await tester.pump();
      await tester.tap(find.text('Terminal'));
      await tester.pump();
      expect(find.textContaining('No session list'), findsOneWidget, reason: 'keeper-only surfaces are named');
      expect(find.textContaining('no chat'), findsNothing, reason: 'a pane keeps its chat');
      expect(find.textContaining('its chat once the machine reports the session'), findsOneWidget);

      await tester.ensureVisible(find.text('Chat (ACP)'));
      await tester.pump();
      await tester.tap(find.text('Chat (ACP)'));
      await tester.pump();
      expect(find.textContaining('No session list'), findsNothing);
      await _teardown(tester, e);
    });

    testWidgets('Terminal starts a pane and opens its terminal, never a keeper', (tester) async {
      final e = await _env();
      await _openForm(tester, e);

      await tester.enterText(_folderField(), '/home/dev/api');
      await tester.pump();
      await tester.ensureVisible(find.text('Terminal'));
      await tester.pump();
      await tester.tap(find.text('Terminal'));
      await tester.pump();

      await _startAndOpen(tester);

      expect(find.byType(PaneScreen), findsOneWidget, reason: 'the pane is the session');
      expect(find.byType(AgentSessionScreen), findsNothing);
      expect(e.host('a').startCalls, 0, reason: 'no keeper is started for a terminal session');
      await _teardown(tester, e);
    });
  });
}
