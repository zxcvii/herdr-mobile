// Renders the place list and its sheet with the worst data a machine can hold:
// a repo of six checkouts, a blocked one, a long branch, a closed checkout, a
// selected one, ten places in all — at 412x892 and 320x640 x1.6, light and dark,
// plus the offline list. Off by default; it writes files:
//
//   PLACE_SHOTS=1 flutter test test/ui/place_shots_test.dart
//
// Output: $PLACE_SHOTS_DIR (default $TMPDIR/herdr-place-shots)/<name>.png.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/machine_profile.dart';
import 'package:herdr_mobile/data/models/places_for_form.dart';
import 'package:herdr_mobile/data/repositories/machine_connection.dart';
import 'package:herdr_mobile/data/services/herdr_api.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/features/create/place_list.dart';
import 'package:herdr_mobile/ui/features/create/place_sheet.dart';

import '../support/fake_transport.dart';
import '../support/shot.dart' show loadAppFonts, phone, shoot;

const _herdr = '/home/u/workspace/herdr-mobile';
const _selected = '/home/u/.herdr/worktrees/herdr-mobile/workspace-lists';

Map<String, dynamic> _linked(String path, {String repo = 'herdr-mobile'}) => {
  'checkout_path': path,
  'is_linked_worktree': true,
  'repo_key': '/home/u/workspace/$repo/.git',
  'repo_name': repo,
  'repo_root': '/home/u/workspace/$repo',
};

Map<String, dynamic> _primary(String path, {String repo = 'herdr-mobile'}) => {
  'checkout_path': path,
  'is_linked_worktree': false,
  'repo_key': '/home/u/workspace/$repo/.git',
  'repo_name': repo,
  'repo_root': path,
};

/// Ten places, one repo of six: the longest list a phone will ever hold.
Map<String, dynamic> _snapshot() => snapshotJson(
  workspaces: const [
    (id: 'w1', label: 'herdr-mobile'),
    (id: 'w2', label: 'tab-sync'),
    (id: 'w3', label: 'workspace-lists'),
    (id: 'w4', label: 'chat-image-preview'),

    (id: 'w6', label: 'trace-rail'),
    (id: 'w7', label: 'amba-router'),
    (id: 'w8', label: 'udp-relay'),
    (id: 'w9', label: 'hb9-wf'),
    (id: 'w10', label: 'herdr-layout'),
  ],
  panes: const [
    (id: 'p1', ws: 'w2', agent: 'omp', status: 'working'),
    (id: 'p2', ws: 'w3', agent: 'claude', status: 'blocked'),
    (id: 'p3', ws: 'w3', agent: 'omp', status: 'working'),
    (id: 'p4', ws: 'w4', agent: 'claude', status: 'done'),
    (id: 'p5', ws: 'w7', agent: 'omp', status: 'done'),
    (id: 'p6', ws: 'w9', agent: 'codex', status: 'working'),
  ],
  version: '0.9.6',
);

const _paths = {
  'w1': _herdr,
  'w2': '/home/u/.herdr/worktrees/herdr-mobile/tab-sync',
  'w3': _selected,
  'w4': '/home/u/.herdr/worktrees/herdr-mobile/chat-image-preview',

  'w6': '/home/u/.herdr/worktrees/herdr-mobile/trace-rail',
  'w7': '/home/u/workspace/amba-router',
  'w8': '/home/u/.herdr/worktrees/amba-router/udp-relay',
  'w9': '/home/u/workspace/hb9-wf',
  'w10': '/home/u/workspace/herdr-layout',
};

const _repos = {'w7': 'amba-router', 'w8': 'amba-router', 'w9': 'hb9-wf', 'w10': 'herdr-layout'};

class _T extends FakeTransport {
  _T(super.snapshot);
  final answers = <String, Map<String, dynamic>>{};

  /// herdr answers `worktree.list` per repo; a fixture that answered one list
  /// for every repo claimed a checkout belonged to all of them.
  Map<String, dynamic> Function(String? workspace)? listFor;

  @override
  Future<Map<String, dynamic>> request(String method, [Map<String, dynamic> params = const {}]) {
    if (method == 'worktree.list' && listFor != null) {
      calls.add((method, params));
      return Future.value(listFor!(params['workspace_id'] as String?));
    }
    final answer = answers[method];
    if (answer == null) return super.request(method, params);
    calls.add((method, params));
    return Future.value(answer);
  }
}

(MachineConnection, _T) _live() {
  final snapshot = _snapshot();
  for (final w in snapshot['workspaces'] as List) {
    final m = w as Map<String, dynamic>;
    final path = _paths[m['workspace_id']]!;
    m['worktree'] = _repos.containsKey(m['workspace_id'])
        ? _primary(path, repo: _repos[m['workspace_id']]!)
        : (path == _herdr ? _primary(path) : _linked(path));
  }
  for (final p in snapshot['panes'] as List) {
    final pane = p as Map<String, dynamic>;
    pane['cwd'] = _paths[pane['workspace_id']]!;
  }
  final t = _T(snapshot);
  Map<String, dynamic> listFor(String? workspace) {
    final repo = switch (workspace) {
      'w1' || 'w2' || 'w3' || 'w4' || 'w6' => 'herdr-mobile',
      'w7' || 'w8' => 'amba-router',
      'w9' => 'hb9-wf',
      _ => 'herdr-layout',
    };
    String branch(String path) => switch (path.split('/').last) {
      'tab-sync' => 'feat/tab-sync',
      'workspace-lists' => 'feat/workspace-list-rail',
      'chat-image-preview' => 'feat/chat-image-preview',
      'trace-rail' => 'feat/trace-rail',
      _ => 'main',
    };
    return {
      'type': 'worktree_list',
      'worktrees': [
        for (final e in _paths.entries)
          if ((_repos[e.key] ?? 'herdr-mobile') == repo)
            {
              'path': e.value,
              'label': e.value.split('/').last,
              'is_linked_worktree': e.value != _herdr,
              'branch': branch(e.value),
              'open_workspace_id': e.key,
            },
        if (repo == 'herdr-mobile')
          // A checkout herdr has closed: no workspace holds it, its folder stays.
          {
            'path': '/home/u/.herdr/worktrees/herdr-mobile/audit-loop',
            'label': 'audit-loop',
            'is_linked_worktree': true,
            'branch': 'feat/audit-loop',
            'open_workspace_id': null,
          },
      ],
    };
  }

  t.listFor = listFor;
  final machine = MachineConnection(
    profile: const MachineProfile(id: 'm', label: 'Switchs-MacBook-Pro', host: 'h', username: 'u'),
    api: HerdrApi(t),
    backoff: (_) => const Duration(hours: 1),
    pollInterval: const Duration(hours: 1),
  );
  machine.start();
  return (machine, t);
}

/// The ordinary machine: three repos, each with only its own checkout, one of
/// them alive. Nothing linked, so every group has exactly one row.
(MachineConnection, _T) _liveSingles() {
  final snapshot = snapshotJson(
    workspaces: const [(id: 'w1', label: 'herdr-mobile'), (id: 'w2', label: 'amba-router'), (id: 'w3', label: 'notes')],
    panes: const [
      (id: 'p1', ws: 'w1', agent: 'omp', status: 'working'),
      (id: 'p2', ws: 'w2', agent: 'claude', status: 'done'),
      (id: 'p3', ws: 'w3', agent: 'pi', status: 'idle'),
    ],
  );
  const paths = {'w1': _herdr, 'w2': '/home/u/workspace/amba-router', 'w3': '/home/u/workspace/notes'};
  const repos = {'w1': 'herdr-mobile', 'w2': 'amba-router'};
  for (final w in snapshot['workspaces'] as List) {
    final m = w as Map<String, dynamic>;
    final path = paths[m['workspace_id']]!;
    // `notes` has no repo at all: a folder, under its own section.
    if (repos.containsKey(m['workspace_id'])) m['worktree'] = _primary(path, repo: repos[m['workspace_id']]!);
  }
  for (final p in snapshot['panes'] as List) {
    (p as Map<String, dynamic>)['cwd'] = paths[p['workspace_id']]!;
  }
  final t = _T(snapshot)..answers['worktree.list'] = {'type': 'worktree_list', 'worktrees': const []};
  final machine = MachineConnection(
    profile: const MachineProfile(id: 'm', label: 'Switchs-MacBook-Pro', host: 'h', username: 'u'),
    api: HerdrApi(t),
    backoff: (_) => const Duration(hours: 1),
    pollInterval: const Duration(hours: 1),
  );
  machine.start();
  return (machine, t);
}

void main() {
  if (Platform.environment['PLACE_SHOTS'] == null) {
    test('place shots are off (set PLACE_SHOTS=1)', () {}, skip: 'set PLACE_SHOTS=1 to render PNGs');
    return;
  }
  final out = Platform.environment['PLACE_SHOTS_DIR'] ?? '${Directory.systemTemp.path}/herdr-place-shots';

  setUpAll(() async {
    await loadAppFonts();
    Directory(out).createSync(recursive: true);
  });

  tearDown(() async {
    // A connection per test is left to the process's end: they are fakes.
  });

  // The scale belongs to the whole test view: a sheet is pushed as a route and
  // keeps the root MediaQuery, so wrapping the home widget alone left it at 1.0.
  void scaleOf(WidgetTester tester, double scale) {
    if (scale == 1) return;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> inline(
    WidgetTester tester,
    Brightness brightness,
    Size size, {
    double textScale = 1,
    String? stale,
  }) async {
    final (machine, _) = _live();
    scaleOf(tester, textScale);
    await shoot(
      tester,
      Scaffold(
        backgroundColor: brightness == Brightness.dark ? const Color(0xFF0D0E10) : const Color(0xFFFBFBFA),
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, 60, Gap.lg, 0),
            child: SizedBox(
              width: 372,
              // Built from the machine at every frame, the way the form does:
              // the branch lines and the closed checkout arrive after the
              // first read, and the shot has to show the settled list.
              child: ListenableBuilder(
                listenable: machine,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PlaceList(
                      groups: placesForForm(machine.snapshot, branchOf: machine.branchOf),
                      selected: _selected,
                      staleLine: stale,
                      onPick: (_) {},
                      onNewWorktree: (_) {},
                      onShowAll: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      '$out/inline-${brightness.name}-${size.width.toInt()}-x$textScale${stale == null ? '' : '-offline'}.png',
      brightness: brightness,
      size: size,
      pump: (tester) async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        unawaited(machine.loadBranches(every: true));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
    // Inside the body: the poll's timer must be gone before flutter_test checks.
    machine.dispose();
  }

  Future<void> singleCheckouts(WidgetTester tester, Brightness brightness, Size size, {double textScale = 1}) async {
    final (machine, _) = _liveSingles();
    scaleOf(tester, textScale);
    await shoot(
      tester,
      Scaffold(
        backgroundColor: brightness == Brightness.dark ? const Color(0xFF0D0E10) : const Color(0xFFFBFBFA),
        body: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, 60, Gap.lg, 0),
            child: SizedBox(
              width: 372,
              child: ListenableBuilder(
                listenable: machine,
                builder: (context, _) => PlaceList(
                  groups: placesForForm(machine.snapshot, branchOf: machine.branchOf),
                  selected: _herdr,
                  onPick: (_) {},
                  onNewWorktree: (_) {},
                  onShowAll: () {},
                ),
              ),
            ),
          ),
        ),
      ),
      '$out/inline-singles-${brightness.name}-${size.width.toInt()}-x$textScale.png',
      brightness: brightness,
      size: size,
      pump: (tester) async {
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
    machine.dispose();
  }

  /// The sheet of the ordinary machine: repo groups of one and a folder no repo
  /// owns, which the form's two-row cap never shows.
  Future<void> sheetSingles(WidgetTester tester, Brightness brightness, Size size, {double textScale = 1}) async {
    final (machine, _) = _liveSingles();
    scaleOf(tester, textScale);
    await shoot(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openPlaceSheet(
              context,
              machine: machine,
              groups: () => placesForForm(machine.snapshot, branchOf: machine.branchOf),
              selected: _herdr,
              onPick: (_) {},
              onNewWorktree: (_) {},
              onTypePath: () {},
            ),
            child: const Text('open'),
          ),
        ),
      ),
      '$out/sheet-singles-${brightness.name}-${size.width.toInt()}-x$textScale.png',
      brightness: brightness,
      size: size,
      pump: (tester) async {
        await tester.tap(find.text('open'));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    );
    machine.dispose();
  }

  Future<void> sheet(
    WidgetTester tester,
    Brightness brightness,
    Size size, {
    double textScale = 1,
    bool scrollToClosed = false,
  }) async {
    final (machine, _) = _live();
    scaleOf(tester, textScale);
    await shoot(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openPlaceSheet(
              context,
              machine: machine,
              groups: () => placesForForm(machine.snapshot, branchOf: machine.branchOf),
              selected: _selected,
              onPick: (_) {},
              onNewWorktree: (_) {},
              onTypePath: () {},
            ),
            child: const Text('open'),
          ),
        ),
      ),
      scrollToClosed
          ? '$out/sheet-closed-${brightness.name}-${size.width.toInt()}-x$textScale.png'
          : '$out/sheet-${brightness.name}-${size.width.toInt()}-x$textScale.png',
      brightness: brightness,
      size: size,
      pump: (tester) async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.text('open'));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        if (scrollToClosed) {
          // The closed checkout is the last row of a six-checkout repo: the
          // sheet scrolls to it, as a thumb would.
          await tester.drag(find.byType(ListView).last, const Offset(0, -420));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
        }
      },
    );
    machine.dispose();
  }

  for (final (name, fn) in [('inline', inline), ('sheet', sheet)]) {
    for (final brightness in Brightness.values) {
      testWidgets('$name ${brightness.name} 412', (tester) async => fn(tester, brightness, phone));
      testWidgets('$name ${brightness.name} 320 x1.6', (tester) async {
        await fn(tester, brightness, const Size(320, 640), textScale: 1.6);
      });
    }
  }
  for (final brightness in Brightness.values) {
    testWidgets('sheet singles ${brightness.name} 412', (tester) async {
      await sheetSingles(tester, brightness, phone);
    });
  }

  testWidgets('sheet dark 412 scrolled to the closed checkout', (tester) async {
    await sheet(tester, Brightness.dark, phone, scrollToClosed: true);
  });

  // The ordinary machine: three repos, one checkout each, nothing linked. The
  // form shows the alive one and the next, so the new header-per-repo shape has
  // to carry its own weight here rather than only in a six-checkout repo.
  for (final brightness in Brightness.values) {
    testWidgets('inline singles ${brightness.name} 320 x1.6', (tester) async {
      await singleCheckouts(tester, brightness, const Size(320, 640), textScale: 1.6);
    });
  }

  testWidgets('inline dark offline 412', (tester) async {
    await inline(
      tester,
      Brightness.dark,
      phone,
      stale: 'Switchs-MacBook-Pro is offline · these places are from the last read',
    );
  });
}
