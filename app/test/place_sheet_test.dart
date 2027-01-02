// The `Open in` sheet: one list, a search, a new worktree and the checkouts
// herdr has closed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/machine_profile.dart';
import 'package:herdr_mobile/data/models/places_for_form.dart';
import 'package:herdr_mobile/data/repositories/machine_connection.dart';
import 'package:herdr_mobile/data/services/herdr_api.dart';
import 'package:herdr_mobile/data/services/herdr_transport.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/features/create/place_list.dart' show PlaceRow;
import 'package:herdr_mobile/ui/features/create/place_sheet.dart';

import 'support/fake_transport.dart';

const _primary = '/home/u/workspace/herdr-mobile';
const _tabSync = '/home/u/.herdr/worktrees/herdr-mobile/tab-sync';
const _closed = '/home/u/.herdr/worktrees/herdr-mobile/audit-loop';

Map<String, dynamic> _linked(String path, {String repo = 'herdr-mobile'}) => {
  'checkout_path': path,
  'is_linked_worktree': true,
  'repo_key': '/home/u/workspace/$repo/.git',
  'repo_name': repo,
  'repo_root': '/home/u/workspace/$repo',
};

/// A transport that answers a method with a fixed payload, and counts the calls.
class _T extends FakeTransport {
  _T(super.snapshot);

  final answers = <String, Map<String, dynamic>>{};

  /// Methods that fail, as a flaky link does for one of several parallel reads.
  final failing = <String>{};

  int callsTo(String method) => calls.where((c) => c.$1 == method).length;

  @override
  Future<Map<String, dynamic>> request(String method, [Map<String, dynamic> params = const {}]) {
    final answer = answers[method];
    if (answer == null) return super.request(method, params);
    calls.add((method, params));
    if (failing.contains(method)) {
      return Future.error(const HerdrTransportException('no answer', fatal: false));
    }
    return Future.value(answer);
  }
}

void main() {
  late _T transport;
  late MachineConnection machine;
  late List<PlaceGroup> groups;

  setUp(() async {
    transport = _T(
      snapshotJson(
        workspaces: const [(id: 'w1', label: 'herdr-mobile'), (id: 'w2', label: 'tab-sync')],
        panes: const [(id: 'p1', ws: 'w2', agent: 'omp', status: 'working')],
      ),
    );
    // The provenance is what makes two workspaces one repo's checkouts.
    for (final (i, w) in (transport.snapshot['workspaces'] as List).indexed) {
      (w as Map<String, dynamic>)['worktree'] = switch (i) {
        0 => {
          'checkout_path': _primary,
          'is_linked_worktree': false,
          'repo_key': '/home/u/workspace/herdr-mobile/.git',
          'repo_name': 'herdr-mobile',
          'repo_root': _primary,
        },
        _ => _linked(_tabSync),
      };
    }
    for (final p in transport.snapshot['panes'] as List) {
      (p as Map<String, dynamic>)['cwd'] = _tabSync;
    }
    transport.answers['worktree.list'] = {
      'type': 'worktree_list',
      'worktrees': [
        {
          'path': _primary,
          'label': 'herdr-mobile',
          'is_linked_worktree': false,
          'branch': 'main',
          'open_workspace_id': 'w1',
        },
        {
          'path': _tabSync,
          'label': 'tab-sync',
          'is_linked_worktree': true,
          'branch': 'feat/tab-sync',
          'open_workspace_id': 'w2',
        },
        {
          'path': _closed,
          'label': 'audit-loop',
          'is_linked_worktree': true,
          'branch': 'feat/audit',
          'open_workspace_id': null,
        },
      ],
    };
    machine = MachineConnection(
      profile: const MachineProfile(id: 'm', label: 'Switchs-MacBook-Pro', host: 'h', username: 'u'),
      api: HerdrApi(transport),
      backoff: (_) => const Duration(hours: 1),
      pollInterval: const Duration(hours: 1),
    );
    addTearDown(machine.dispose);
    machine.start();
    await pumpEventQueue(times: 40);
    groups = placesForForm(machine.snapshot);
  });

  Future<void> openSheet(
    WidgetTester tester, {
    ValueChanged<PlaceEntry>? onPick,
    ValueChanged<String>? onNew,
    VoidCallback? onType,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openPlaceSheet(
                context,
                machine: machine,
                groups: () => groups,
                selected: '',
                onPick: onPick ?? (_) {},
                onNewWorktree: onNew ?? (_) {},
                onTypePath: onType ?? () {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('lists every place, the closed one under its repo with its reason', (tester) async {
    await openSheet(tester);

    expect(find.text('Open in'), findsOneWidget);
    expect(find.textContaining('· 2 places'), findsOneWidget, reason: 'the same number the form gave');
    expect(find.text('herdr-mobile'), findsOneWidget);
    expect(find.text('· 3'), findsOneWidget, reason: 'main, tab-sync and the closed one');
    expect(find.text('audit-loop'), findsOneWidget);
    expect(find.text('closed'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('the search narrows to the checkout, and the header keeps the repo total', (tester) async {
    await openSheet(tester);

    await tester.enterText(find.byType(TextField), 'tab-sync');
    await tester.pump();
    expect(find.text('audit-loop'), findsNothing);
    expect(find.text('Main checkout'), findsNothing);
    expect(find.widgetWithText(PlaceRow, 'tab-sync'), findsOneWidget);
    expect(find.text('· 3'), findsOneWidget, reason: 'how many the repo holds, not how many matched');

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.textContaining('No place matches'), findsOneWidget);
    expect(find.text('Type a path instead'), findsOneWidget, reason: 'the way out stays');
  });

  testWidgets('a place fills the folder and closes the sheet', (tester) async {
    final picked = <String>[];
    await openSheet(tester, onPick: (p) => picked.add(p.path));

    await tester.tap(find.widgetWithText(PlaceRow, 'tab-sync'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(picked, [_tabSync]);
    expect(find.text('Open in'), findsNothing);
  });

  testWidgets('New worktree asks for the repo\'s main checkout', (tester) async {
    final asked = <String>[];
    await openSheet(tester, onNew: (path) => asked.add(path));

    await tester.tap(find.byTooltip('New worktree in herdr-mobile'));
    await tester.pump();
    expect(asked, [_primary]);
  });

  testWidgets('Open calls worktree.open without focus, then fills the folder', (tester) async {
    transport.answers['worktree.open'] = {
      'type': 'worktree_opened',
      'workspace': {'workspace_id': 'w9'},
      'tab': {'tab_id': 'w9:t1'},
      'root_pane': {'pane_id': 'w9:p1'},
      'already_open': false,
    };
    final picked = <String>[];
    await openSheet(tester, onPick: (p) => picked.add(p.path));

    await tester.tap(find.text('Open'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(transport.callsTo('worktree.open'), 1);
    final sent = transport.calls.firstWhere((c) => c.$1 == 'worktree.open').$2;
    expect(sent['cwd'], _primary, reason: 'herdr opens it from the repo, never a linked folder');
    expect(sent['path'], _closed);
    expect(sent['focus'], isFalse, reason: 'the desktop view is not the phone\'s to move');
    expect(picked, [_closed]);
  });

  testWidgets('a refused open says what happened and leaves the row closed', (tester) async {
    // No answer for worktree.open: the transport's default says only `ok`, and
    // herdr would have sent a workspace.
    final picked = <String>[];
    await openSheet(tester, onPick: (p) => picked.add(p.path));

    await tester.tap(find.text('Open'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(picked, isEmpty);
    expect(find.text('closed'), findsOneWidget, reason: 'the row is still a closed checkout');
    final danger = AppTheme.dark().extension<Ds>()!.dangerText;
    expect(
      tester.widgetList<Text>(find.byType(Text)).where((t) => t.style?.color == danger),
      isNotEmpty,
      reason: 'what went wrong is said in words the person can act on',
    );
  });

  testWidgets('the last place clears the home indicator', (tester) async {
    tester.view
      ..padding = const FakeViewPadding(bottom: 34 * 3)
      ..viewPadding = const FakeViewPadding(bottom: 34 * 3);
    addTearDown(tester.view.reset);
    await openSheet(tester);

    final list = tester.widget<ListView>(find.byType(ListView));
    expect(
      list.padding!.resolve(TextDirection.ltr).bottom,
      greaterThanOrEqualTo(Gap.xl + 34),
      reason: 'a row drawn under the gesture bar is a row the person cannot read',
    );
  });

  testWidgets('New worktree asks for the main checkout even after a search', (tester) async {
    final asked = <String>[];
    await openSheet(tester, onNew: (path) => asked.add(path));

    await tester.enterText(find.byType(TextField), 'tab-sync');
    await tester.pump();
    expect(find.text('Main checkout'), findsNothing, reason: 'the search left only the linked checkout');

    await tester.tap(find.byTooltip('New worktree in herdr-mobile'));
    await tester.pump();
    expect(asked, [_primary], reason: 'the repo, never the row a filter left in front');
  });

  testWidgets('a branch read that failed is asked again next time', (tester) async {
    transport.failing.add('worktree.list');
    await openSheet(tester);
    expect(machine.branchesEveryAsked, isFalse, reason: 'nothing answered, so nothing was asked');
    expect(find.text('audit-loop'), findsNothing);

    transport.failing.clear();
    await tester.pumpWidget(const SizedBox());
    await openSheet(tester);

    expect(find.text('audit-loop'), findsOneWidget, reason: 'the retry found the closed checkout');
    expect(machine.branchesEveryAsked, isTrue);
  });

  testWidgets('the sheet reads branches once, and a second open costs nothing', (tester) async {
    await openSheet(tester);
    final first = transport.callsTo('worktree.list');
    expect(first, greaterThan(0), reason: 'the sheet asks once for every repo');
    expect(machine.branchesEveryAsked, isTrue);

    await tester.pumpWidget(const SizedBox());
    await openSheet(tester);
    expect(transport.callsTo('worktree.list'), first, reason: 'nothing changed, nothing is asked again');
  });
}
