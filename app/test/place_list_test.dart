// The list inside the form: two rows, then the way into the sheet.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/herdr_models.dart' show AgentStatus, Snapshot;
import 'package:herdr_mobile/data/models/places_for_form.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:herdr_mobile/ui/features/create/place_list.dart';

import 'support/worktree_fixtures.dart';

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

/// Ten places on one machine: a repo of four, one of two, two of one, and two
/// folders no repo owns.
Snapshot _machine() {
  const herdr = '/home/u/workspace/herdr-mobile';
  return snapshotOf(
    workspaces: [
      wireWorkspace('w1', worktree: _primary(herdr), label: 'herdr-mobile'),
      wireWorkspace('w2', worktree: _linked('/home/u/.herdr/worktrees/herdr-mobile/tab-sync'), label: 'tab-sync'),
      wireWorkspace('w3', worktree: _linked('/home/u/.herdr/worktrees/herdr-mobile/wl'), label: 'workspace-lists'),
      wireWorkspace('w4', worktree: _linked('/home/u/.herdr/worktrees/herdr-mobile/audit'), label: 'audit-loop'),
      wireWorkspace(
        'w5',
        worktree: _primary('/home/u/workspace/amba', repo: 'amba-router'),
        label: 'amba-router',
      ),
      wireWorkspace(
        'w6',
        worktree: _linked('/home/u/.herdr/worktrees/amba/udp', repo: 'amba-router'),
        label: 'udp-relay',
      ),
      wireWorkspace(
        'w7',
        worktree: _primary('/home/u/workspace/hb9', repo: 'hb9-wf'),
        label: 'hb9-wf',
      ),
      wireWorkspace(
        'w8',
        worktree: _primary('/home/u/workspace/layout', repo: 'herdr-layout'),
        label: 'herdr-layout',
      ),
    ],
    panes: [
      wirePaneIn(
        'p1',
        'w2',
        'w2:t1',
        cwd: '/home/u/.herdr/worktrees/herdr-mobile/tab-sync',
        agent: 'omp',
        status: 'working',
      ),
      wirePaneIn(
        'p2',
        'w3',
        'w3:t1',
        cwd: '/home/u/.herdr/worktrees/herdr-mobile/wl',
        agent: 'claude',
        status: 'blocked',
      ),
      wirePaneIn('p5', 'w3', 'w3:t1', cwd: '/home/u/.herdr/worktrees/herdr-mobile/wl', agent: 'omp', status: 'working'),
      wirePaneIn('p3', 'w1', 'w1:t1', cwd: '/Users/u/scratch'),
      wirePaneIn('p4', 'w1', 'w1:t1', cwd: '/tmp/notes'),
    ],
  );
}

Widget _app(Widget child, {double textScale = 1, double width = 372}) => MaterialApp(
  theme: AppTheme.dark(),
  builder: (context, inner) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
    child: inner!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
    ),
  ),
);

void main() {
  testWidgets('the form shows two places and the way to the rest', (tester) async {
    final groups = placesForForm(_machine());
    await tester.pumpWidget(_app(PlaceList(groups: groups, selected: '', onPick: (_) {}, onShowAll: () {})));

    expect(find.byType(PlaceRow), findsNWidgets(2));
    expect(find.byType(PlaceShowAllRow), findsOneWidget);
    expect(find.text('Show all 10 places'), findsOneWidget);
    expect(find.text('10 places'), findsNothing, reason: 'the section header says no count');
    expect(find.text('· 4'), findsOneWidget, reason: 'the repo has four checkouts, though the cap shows two');
  });

  testWidgets('a folder no repo owns is a group of one, with no count and no plus', (tester) async {
    // The header names the place, the row says what kind of place it is, and
    // there is no checkout to count: the shape matches a repo, minus what a
    // repo can offer.
    final groups = placesForForm(_machine());
    final folder = groups.firstWhere((g) => g.repoKey == null && g.rows.every((r) => r.kind == PlaceKind.folder));
    expect(folder.repoKey, isNull);

    await tester.pumpWidget(
      _app(
        PlaceGroupView(group: folder, selected: '', rail: false, onPick: (_) {}, onNewWorktree: (_) {}),
        width: 288,
        textScale: 1.6,
      ),
    );
    expect(find.text(folder.label), findsOneWidget, reason: 'the header is the folder name');
    expect(tester.renderObject<RenderParagraph>(find.text(folder.label)).didExceedMaxLines, isFalse);
    expect(find.text('No checkout'), findsOneWidget);
    expect(find.textContaining('· '), findsNothing, reason: 'a folder has no checkouts to count');
    expect(find.byIcon(LucideIcons.plus), findsNothing, reason: 'a folder with no .git has no worktree to start');
  });

  testWidgets('a tap on Show all asks for the sheet, and a tap on a place fills the folder', (tester) async {
    final groups = placesForForm(_machine());
    final picked = <String>[];
    var showed = 0;
    await tester.pumpWidget(
      _app(PlaceList(groups: groups, selected: '', onPick: (p) => picked.add(p.path), onShowAll: () => showed++)),
    );

    await tester.tap(find.text('Show all 10 places'));
    await tester.pump();
    expect(showed, 1);

    // The blocked checkout is the first row of its repo, so it is one of the two
    // the form shows.
    await tester.tap(find.text('workspace-lists'));
    await tester.pump();
    expect(picked, ['/home/u/.herdr/worktrees/herdr-mobile/wl']);
  });

  testWidgets('with no place the section is absent, not an empty header', (tester) async {
    await tester.pumpWidget(_app(PlaceList(groups: const [], selected: '', onPick: (_) {}, onShowAll: () {})));
    expect(find.text('Open on this machine'), findsNothing);
    expect(find.byType(PlaceRow), findsNothing);
    expect(find.byType(PlaceShowAllRow), findsNothing);
  });

  testWidgets('an offline machine keeps its rows and says why', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceList(
          groups: placesForForm(_machine()),
          selected: '',
          staleLine: 'Switchs-MacBook-Pro is offline · these places are from the last read',
          onPick: (_) {},
          onShowAll: () {},
        ),
      ),
    );
    expect(find.text('Switchs-MacBook-Pro is offline · these places are from the last read'), findsOneWidget);
    expect(find.byType(PlaceRow), findsNWidgets(2));
  });

  testWidgets('the chosen place is marked, and the blocked one is the loud row', (tester) async {
    final groups = placesForForm(_machine());
    await tester.pumpWidget(
      _app(
        PlaceList(
          groups: groups,
          selected: '/home/u/.herdr/worktrees/herdr-mobile/tab-sync',
          onPick: (_) {},
          onShowAll: () {},
        ),
      ),
    );
    expect(find.text('2 agents'), findsOneWidget, reason: 'the blocked checkout is in the two shown');
  });

  testWidgets('a repo\'s checkouts hang off one rail; a section has none', (tester) async {
    final groups = placesForForm(_machine());
    await tester.pumpWidget(_app(PlaceList(groups: groups, selected: '', onPick: (_) {}, onShowAll: () {})));
    final ds = AppTheme.dark().extension<Ds>()!;
    final rails = tester.widgetList<ColoredBox>(find.byType(ColoredBox)).where((b) => b.color == ds.hairline).toList();
    expect(rails, isNotEmpty, reason: 'the shown group is a repo');
    // The rail spans the rows it ties together, not the header above them.
    final rail = tester.getSize(find.byWidget(rails.first));
    expect(rail.width, lessThanOrEqualTo(1.0));
  });

  testWidgets('the repo header is a heading a screen reader can jump between', (tester) async {
    await tester.pumpWidget(
      _app(PlaceList(groups: placesForForm(_machine()), selected: '', onPick: (_) {}, onShowAll: () {})),
    );
    final header = tester.getSemantics(find.byType(PlaceGroupHeader));
    expect(header.flagsCollection.isHeader, isTrue);
  });

  testWidgets('only the row that moved is deaf, not the list', (tester) async {
    PlaceGroup order(List<String> titles) => PlaceGroup(
      label: 'herdr-mobile',
      repoKey: '/w/.git',
      rows: [
        for (final t in titles)
          PlaceEntry(
            title: t,
            path: '/w/$t',
            kind: PlaceKind.checkout,
            status: AgentStatus.idle,
            agentCount: 0,
            rank: titles.indexOf(t),
            repoKey: '/w/.git',
          ),
      ],
    );
    final picked = <String>[];
    Widget list(List<String> titles) => _app(
      PlaceList(groups: [order(titles)], selected: '', limit: 3, onPick: (p) => picked.add(p.path), onShowAll: () {}),
    );

    await tester.pumpWidget(list(['tab-sync', 'workspace-lists', 'Main checkout']));
    // Two rows swap; the third stays where it was.
    await tester.pumpWidget(list(['workspace-lists', 'tab-sync', 'Main checkout']));
    await tester.tap(find.text('Main checkout'));
    await tester.pump();
    expect(picked, ['/w/Main checkout'], reason: 'a row that did not move keeps answering');
  });

  testWidgets('a row that just changed place takes no tap for the guard', (tester) async {
    PlaceGroup order(List<String> titles) => PlaceGroup(
      label: 'herdr-mobile',
      repoKey: '/w/.git',
      rows: [
        for (final t in titles)
          PlaceEntry(
            title: t,
            path: '/w/$t',
            kind: PlaceKind.checkout,
            status: AgentStatus.idle,
            agentCount: 0,
            rank: titles.indexOf(t),
            repoKey: '/w/.git',
          ),
      ],
    );
    final picked = <String>[];
    Widget list(List<String> titles) =>
        _app(PlaceList(groups: [order(titles)], selected: '', onPick: (p) => picked.add(p.path), onShowAll: () {}));

    await tester.pumpWidget(list(['tab-sync', 'workspace-lists']));
    // A blocked agent moves the second row up while the thumb is on it.
    await tester.pumpWidget(list(['workspace-lists', 'tab-sync']));
    await tester.tap(find.text('workspace-lists'));
    await tester.pump();
    expect(picked, isEmpty, reason: 'nothing moves under the thumb and takes a tap');

    await tester.pump(Dwell.tapGuard);
    await tester.pump();
    await tester.tap(find.text('workspace-lists'));
    await tester.pump();
    expect(picked, ['/w/workspace-lists']);
  });

  testWidgets('a repo of linked checkouts still offers its main checkout', (tester) async {
    final asked = <String>[];
    await tester.pumpWidget(
      _app(
        PlaceGroupView(
          group: PlaceGroup(
            label: 'herdr-mobile',
            repoKey: '/w/.git',
            // What the two-row cap leaves: both blocked, both linked.
            mainCheckout: '/w/herdr-mobile',
            rows: [
              PlaceEntry(
                title: 'workspace-lists',
                path: '/w/herdr-mobile/.herdr/wl',
                kind: PlaceKind.checkout,
                status: AgentStatus.blocked,
                agentCount: 1,
                rank: 0,
                repoKey: '/w/.git',
                branch: 'feat/wl',
                isLinked: true,
              ),
              PlaceEntry(
                title: 'tab-sync',
                path: '/w/herdr-mobile/.herdr/tab-sync',
                kind: PlaceKind.checkout,
                status: AgentStatus.blocked,
                agentCount: 1,
                rank: 1,
                repoKey: '/w/.git',
                branch: 'feat/tab-sync',
                isLinked: true,
              ),
            ],
          ),
          onPick: (_) {},
          selected: '',
          onNewWorktree: asked.add,
        ),
      ),
    );
    await tester.tap(find.byType(CircleButton));
    await tester.pump();
    expect(asked, ['/w/herdr-mobile'], reason: 'worktree.create starts from the repo, never a linked folder');
  });

  testWidgets('a machine with one repo of one checkout has no Show all row', (tester) async {
    final snapshot = snapshotOf(
      workspaces: [
        wireWorkspace(
          'w1',
          worktree: _primary('/home/u/workspace/hb9', repo: 'hb9-wf'),
          label: 'hb9-wf',
        ),
      ],
    );
    await tester.pumpWidget(
      _app(PlaceList(groups: placesForForm(snapshot), selected: '', onPick: (_) {}, onShowAll: () {})),
    );
    expect(find.byType(PlaceRow), findsOneWidget);
    expect(find.byType(PlaceShowAllRow), findsNothing);
  });
}
