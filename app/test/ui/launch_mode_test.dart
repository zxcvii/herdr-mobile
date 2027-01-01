// What `How it starts` offers: the ACP chat (the default, unchanged) or the
// agent's own command in a herdr tab, which starts a pane and no keeper and
// opens as that pane's chat (whatever `Open agents as` says), or as its
// terminal where the log cannot be followed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/machine_profile.dart';
import 'package:herdr_mobile/data/observed/omp_kind.dart';
import 'package:herdr_mobile/data/repositories/agent_session.dart';
import 'package:herdr_mobile/data/repositories/agent_session_repository.dart';
import 'package:herdr_mobile/data/repositories/agent_session_settings.dart';
import 'package:herdr_mobile/data/repositories/app_settings.dart';
import 'package:herdr_mobile/data/repositories/observed_sessions.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/features/agent_session/agent_session_screen.dart';
import 'package:herdr_mobile/ui/features/create/new_agent_session_screen.dart';
import 'package:herdr_mobile/ui/features/pane/pane_screen.dart';
import 'package:provider/provider.dart';

import '../support/fake_agent_host.dart';
import '../support/fake_log_source.dart';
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

/// The machine a start typed into: herdr-core by default, where the host names
/// the log from the file the agent holds open (the phone's usual machine), or
/// herdr, where only herdr itself names one and a fresh pane has none.
MachineProfile _machine(String id, String label, Multiplexer backend) =>
    MachineProfile(id: id, label: label, host: '$id.example', username: 'dev', backend: backend);

/// The pane `workspace.create` answers with (`w9:p1`), already in the snapshot.
/// With [session] it has the log its agent wrote, as herdr reports it; without
/// one the agent has not written a message yet.
Map<String, dynamic> _withStartedPane({bool session = true}) {
  final snapshot = snapshotWith(const [(id: 'w9:p1', ws: 'w1', agent: 'omp', status: 'idle')]);
  if (session) {
    for (final p in (snapshot['panes'] as List).cast<Map<String, dynamic>>()) {
      p['agent_session'] = {'agent': 'omp', 'kind': 'path', 'value': '/home/dev/.omp/log.jsonl'};
    }
  }
  return snapshot;
}

class _Env {
  _Env(this.h, this.repo, this.hosts, this.settings, this.observed, this.source);

  final BoardHarness h;
  final AgentSessionRepository repo;
  final Map<String, FakeAgentHost> hosts;
  final AgentSessionSettings settings;
  final ObservedSessions observed;
  final FakeLogSource source;

  FakeAgentHost host(String id) => hosts.putIfAbsent(id, FakeAgentHost.new);
}

/// One online machine whose herdr answers the calls a tab start makes.
Future<_Env> _env({
  bool startedPane = false,
  bool session = true,
  OpenAgentsAs openAs = OpenAgentsAs.chat,
  Multiplexer backend = Multiplexer.core,
}) async {
  final snapshot = startedPane ? _withStartedPane(session: session) : snapshotWith(const []);
  final h = await BoardHarness.create([(profile: _machine('a', 'studio-mac', backend), snapshot: snapshot)]);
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
  if (openAs != OpenAgentsAs.chat) await h.appSettings.setOpenAgentsAs(openAs);
  final source = FakeLogSource()
    ..write([sessionLine(), userLine('u1', 'fix the build'), assistantLine('a1', 'Fixed it.')]);
  final observed = ObservedSessions(
    fleet: h.fleet,
    previews: h.previews,
    sourceFor: (_) => source,
    kinds: {'omp': ompKind},
  );
  return _Env(h, repo, hosts, settings, observed, source);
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
        ChangeNotifierProvider.value(value: e.observed),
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
  // What the chat's follow and its timers hold lets go.
  await tester.pump(const Duration(seconds: 30));
  e.observed.dispose();
  e.repo.dispose();
  e.h.dispose();
}

Finder _folderField() => find.descendant(
  of: find.byWidgetPredicate((w) => w is LabeledField && w.label == 'Folder'),
  matching: find.byType(TextFormField),
);

/// Types the folder outside [`_startAndOpen`]'s caller, picks `Herdr tab`, then
/// starts and opens.
Future<void> _startAndOpen(WidgetTester tester) async {
  await tester.ensureVisible(find.widgetWithText(AppButton, 'Start and open'));
  await tester.tap(find.widgetWithText(AppButton, 'Start and open'));
  // The tab start looks at the pane for a moment first (its agent wait), then
  // the chat follows its log.
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('the launch mode', () {
    testWidgets('starts as Chat (ACP); Herdr tab says only what a tab start lacks', (tester) async {
      final e = await _env();
      await _openForm(tester, e);

      expect(find.text('Chat (ACP)'), findsOneWidget);
      expect(find.text('Herdr tab'), findsOneWidget);
      expect(find.textContaining('No session list'), findsNothing);

      await tester.ensureVisible(find.text('Herdr tab'));
      await tester.pump();
      await tester.tap(find.text('Herdr tab'));
      await tester.pump();
      expect(find.textContaining('No session list'), findsOneWidget, reason: 'keeper-only surfaces are named');
      expect(find.textContaining('no chat'), findsNothing, reason: 'a pane keeps its chat');
      expect(find.textContaining('as if you had opened it'), findsOneWidget);

      await tester.ensureVisible(find.text('Chat (ACP)'));
      await tester.pump();
      await tester.tap(find.text('Chat (ACP)'));
      await tester.pump();
      expect(find.textContaining('No session list'), findsNothing);
      await _teardown(tester, e);
    });

    testWidgets('Herdr tab starts a pane and no keeper, and opens its chat, whatever Open agents as says', (
      tester,
    ) async {
      final e = await _env(startedPane: true, openAs: OpenAgentsAs.terminal);
      await _openForm(tester, e);

      await tester.enterText(_folderField(), '/home/dev/api');
      await tester.pump();
      await tester.ensureVisible(find.text('Herdr tab'));
      await tester.pump();
      await tester.tap(find.text('Herdr tab'));
      await tester.pump();

      await _startAndOpen(tester);

      expect(
        find.byType(AgentSessionScreen),
        findsOneWidget,
        reason: 'the mode promises the chat; Open agents as is for agents already running',
      );
      expect(find.byType(PaneScreen), findsNothing);
      expect(e.host('a').startCalls, 0, reason: 'no keeper is started for a tab start');
      await _teardown(tester, e);
    });

    testWidgets('a tab start whose agent has not written its log opens the chat, waiting', (tester) async {
      final e = await _env(startedPane: true, session: false);
      await _openForm(tester, e);

      await tester.enterText(_folderField(), '/home/dev/api');
      await tester.pump();
      await tester.ensureVisible(find.text('Herdr tab'));
      await tester.pump();
      await tester.tap(find.text('Herdr tab'));
      await tester.pump();

      await _startAndOpen(tester);

      expect(find.byType(AgentSessionScreen), findsOneWidget, reason: 'no log yet is not no chat');
      expect(find.byType(PaneScreen), findsNothing);
      expect(find.text('Waiting for the transcript'), findsOneWidget);
      expect(find.textContaining('Not written yet.'), findsOneWidget);
      expect(
        find.textContaining('What you type here goes to omp in its pane'),
        findsOneWidget,
        reason: 'the empty chat says where typing goes, without a dead end',
      );
      await _teardown(tester, e);
    });
    testWidgets('on a machine that cannot name a fresh pane, a tab start opens its terminal', (tester) async {
      // herdr (not herdr-core) names a session only through its own hook, and a
      // pane started from the phone has none: there the caption's "otherwise
      // its terminal" is what happens, and the chat button stays dimmed with
      // its reason instead of an empty chat that would wait for ever.
      final e = await _env(startedPane: true, session: false, backend: Multiplexer.herdr);
      await _openForm(tester, e);

      await tester.enterText(_folderField(), '/home/dev/api');
      await tester.pump();
      await tester.ensureVisible(find.text('Herdr tab'));
      await tester.pump();
      await tester.tap(find.text('Herdr tab'));
      await tester.pump();

      await _startAndOpen(tester);

      expect(find.byType(PaneScreen), findsOneWidget, reason: 'no chat to open, so the terminal is the pane');
      expect(find.byType(AgentSessionScreen), findsNothing);
      await _teardown(tester, e);
    });
  });
}
