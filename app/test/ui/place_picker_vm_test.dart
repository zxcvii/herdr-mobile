// What the form's view model offers the place list, and what it asks for.
import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/services/herdr_transport.dart';
import 'package:herdr_mobile/ui/features/create/new_agent_session_view_model.dart';

import '../support/create_harness.dart';
import '../support/worktree_fixtures.dart';

const _primary = '/home/u/workspace/herdr-mobile';
const _tabSync = '/home/u/.herdr/worktrees/herdr-mobile/tab-sync';
const _amba = '/home/u/workspace/amba-router';

Map<String, dynamic> _linked(String path, {String repo = 'herdr-mobile'}) => {
  'checkout_path': path,
  'is_linked_worktree': true,
  'repo_key': '/home/u/workspace/$repo/.git',
  'repo_name': repo,
  'repo_root': '/home/u/workspace/$repo',
};

Map<String, dynamic> _primaryAt(String path, {String repo = 'herdr-mobile'}) => {
  'checkout_path': path,
  'is_linked_worktree': false,
  'repo_key': '/home/u/workspace/$repo/.git',
  'repo_name': repo,
  'repo_root': path,
};

/// Two repos, each with several checkouts: what the one branches read covers.
Map<String, dynamic> _groupedSnapshot() => {
  'version': '1',
  'workspaces': [
    wireWorkspace('w1', worktree: _primaryAt(_primary), label: 'herdr-mobile'),
    wireWorkspace('w2', worktree: _linked(_tabSync), label: 'tab-sync'),
    wireWorkspace(
      'w3',
      worktree: _primaryAt(_amba, repo: 'amba-router'),
      label: 'amba-router',
    ),
    wireWorkspace(
      'w4',
      worktree: _linked('/home/u/.herdr/worktrees/amba/udp', repo: 'amba-router'),
      label: 'udp-relay',
    ),
  ],
  'tabs': const <Map<String, dynamic>>[],
  'panes': const <Map<String, dynamic>>[],
};

/// One repo of one checkout: the branches are nobody's business.
Map<String, dynamic> _singleSnapshot() => {
  'version': '1',
  'workspaces': [wireWorkspace('w1', worktree: _primaryAt(_primary), label: 'herdr-mobile')],
  'tabs': const <Map<String, dynamic>>[],
  'panes': const <Map<String, dynamic>>[],
};

typedef _Env = ({CreateHarness h, NewAgentSessionViewModel vm});

/// What herdr answers `worktree.list` with: the branches and the closed
/// checkouts of the repos it is asked about.
Map<String, dynamic> _branchList() => {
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
  ],
};

Future<_Env> _env(Map<String, dynamic> snapshot, {bool online = true, bool withBranches = false}) async {
  final h = await CreateHarness.create([(profile: profileOf('a', 'studio-mac', enabled: online), snapshot: snapshot)]);
  // Before the form is built: the read the board asks for starts at once, and
  // a wrong answer here would hide the branch for good (asked once per run).
  if (withBranches) h.stubs['a']!.on['worktree.list'] = (_) => _branchList();
  final vm = NewAgentSessionViewModel(
    fleet: h.fleet,
    sessions: h.agents,
    settings: h.agentSettings,
    machineId: 'a',
    random: _Zeros(),
  );
  return (h: h, vm: vm);
}

class _Zeros implements Random {
  @override
  int nextInt(int max) => 0;

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

void main() {
  test('the places are the snapshot, grouped, with the machine\'s branches', () async {
    final e = await _env(_groupedSnapshot(), withBranches: true);
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    await pumpEventQueue(times: 20);

    final groups = e.vm.places;
    expect([for (final g in groups) g.label], containsAll(['herdr-mobile', 'amba-router']));
    final herdr = groups.firstWhere((g) => g.label == 'herdr-mobile');
    expect([for (final r in herdr.rows) r.title], ['Main checkout', 'tab-sync']);
    expect(herdr.rows.last.branch, isNotNull, reason: 'two checkouts, so the branch is what tells them apart');
  });

  test('a machine with one checkout a repo asks nothing for its branch', () async {
    final e = await _env(_singleSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });

    expect(e.vm.places.first.rows.single.branch, isNull);
    expect(e.h.stubs['a']!.paramsOf('worktree.list'), isEmpty, reason: 'no branch decides anything here');
  });

  test('the inline list asks once for the grouped repos, and building the form again asks nothing', () async {
    final e = await _env(_groupedSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    await pumpEventQueue(times: 20);

    expect(e.h.stubs['a']!.paramsOf('worktree.list'), hasLength(2), reason: 'one per repo with several checkouts');

    // A second form on the same machine (Back, then Start again): the read is
    // cached for the connection's life.
    final second = NewAgentSessionViewModel(
      fleet: e.h.fleet,
      sessions: e.h.agents,
      settings: e.h.agentSettings,
      machineId: 'a',
    );
    addTearDown(second.dispose);
    await pumpEventQueue(times: 20);
    second.places;
    await pumpEventQueue(times: 20);
    expect(e.h.stubs['a']!.paramsOf('worktree.list'), hasLength(2), reason: 'nothing changed, nothing is asked');
  });

  test('an offline machine asks for nothing', () async {
    final e = await _env(_groupedSnapshot(), online: false);
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    await pumpEventQueue(times: 20);

    expect(
      e.h.stubs['a']!.paramsOf('worktree.list'),
      isEmpty,
      reason: 'a request on a dead link would start a connection of its own',
    );
    expect(e.vm.machine, isNull, reason: 'nothing can be started there');
  });

  test('a snapshot read again rebuilds the places and tells the form', () async {
    final e = await _env(_singleSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    var notified = 0;
    e.vm.addListener(() => notified++);

    final before = [for (final g in e.vm.places) g.label];
    e.h.stubs['a']!.snapshot = _groupedSnapshot();
    await e.h.connection('a').refresh();
    await pumpEventQueue(times: 20);

    expect([for (final g in e.vm.places) g.label], isNot(before));
    expect(notified, greaterThan(0), reason: 'the form has to repaint');
  });

  test('a failed lookup drops the wish instead of turning a later tap into a worktree', () async {
    final e = await _env(_singleSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    var fail = true;
    e.h.stubs['a']!.on['worktree.list'] = (_) async {
      if (fail) throw const HerdrTransportException('no answer', fatal: false);
      return _branchList();
    };

    e.vm.preferNewWorktree(_primary);
    await e.vm.lookUp(_primary);
    expect(e.vm.checkouts, isNull, reason: 'the read failed, as the radio does');

    // The link recovers, and the person taps that same folder.
    fail = false;
    await e.vm.lookUp(_primary);
    expect(e.vm.choice, isA<ThisFolder>(), reason: 'a wish from a failed act must not wait for the next one');
  });

  test('a wish made while the folder\'s lookup is on its way still wins', () async {
    final e = await _env(_singleSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    final gate = Completer<void>();
    e.h.stubs['a']!.on['worktree.list'] = (_) async {
      await gate.future;
      return _branchList();
    };

    final first = e.vm.lookUp(_primary); // the row tap's own read
    e.vm.preferNewWorktree(_primary); // New worktree, before the answer lands
    gate.complete();
    await first;
    await e.vm.lookUp(_primary); // what the screen runs right after the tap

    expect(e.vm.choice, isA<NewWorktree>());
  });

  test('a renamed workspace repaints the form', () async {
    final e = await _env(_singleSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    var notified = 0;
    e.vm.addListener(() => notified++);

    final before = e.vm.places.first.rows.first.title;
    final renamed = _singleSnapshot();
    (renamed['workspaces'] as List).first as Map<String, dynamic>
      ..['label'] = 'review the rail'
      ..['worktree'] = _primaryAt(_primary);
    e.h.stubs['a']!.snapshot = renamed;
    await e.h.connection('a').refresh();
    await pumpEventQueue(times: 20);

    expect(e.vm.places.first.rows.first.title, isNot(before));
    expect(notified, greaterThan(0));
  });

  test('New worktree is chosen as soon as the folder\'s checkouts are known', () async {
    final e = await _env(_singleSnapshot());
    addTearDown(() {
      e.vm.dispose();
      e.h.dispose();
    });
    e.h.stubs['a']!.on['worktree.list'] = (_) => {
      'type': 'worktree_list',
      'worktrees': [
        {
          'path': _primary,
          'label': 'herdr-mobile',
          'is_linked_worktree': false,
          'branch': 'main',
          'open_workspace_id': 'w1',
        },
      ],
    };

    e.vm.preferNewWorktree(_primary);
    await e.vm.lookUp(_primary);
    expect(e.vm.choice, isA<NewWorktree>());

    // Choosing a place afterwards goes back to the folder itself.
    e.vm.chooseCheckout(const ThisFolder());
    expect(e.vm.choice, isA<ThisFolder>());
  });
}
