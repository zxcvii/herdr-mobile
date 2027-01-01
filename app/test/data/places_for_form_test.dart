// What the start form offers as a place, and how it is named and ordered.
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/herdr_models.dart' show AgentStatus;
import 'package:herdr_mobile/data/models/places_for_form.dart';

import '../support/worktree_fixtures.dart';

void main() {
  const primary = '/home/u/workspace/herdr-mobile';
  const linked = '/home/u/.herdr/worktrees/herdr-mobile/tab-sync';
  const notes = '/Users/u/notes';

  Map<String, dynamic> linkedAt(String path, {String repo = 'herdr-mobile'}) => {
    'checkout_path': path,
    'is_linked_worktree': true,
    'repo_key': '/home/u/workspace/$repo/.git',
    'repo_name': repo,
    'repo_root': '/home/u/workspace/$repo',
  };

  Map<String, dynamic> primaryAt(String path, {String repo = 'herdr-mobile'}) => {
    'checkout_path': path,
    'is_linked_worktree': false,
    'repo_key': '/home/u/workspace/$repo/.git',
    'repo_name': repo,
    'repo_root': path,
  };

  group('the groups a person sees', () {
    test('a repo with several checkouts is one group, a single one is a section row', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile'),
          wireWorkspace('w2', worktree: linkedAt(linked), label: 'tab-sync'),
          wireWorkspace(
            'w3',
            worktree: primaryAt('/home/u/workspace/hb9-wf', repo: 'hb9-wf'),
            label: 'hb9-wf',
          ),
        ],
      );
      final groups = placesForForm(snapshot);

      expect(groups.first.label, 'herdr-mobile');
      expect(groups.first.repoKey, isNotNull);
      expect([for (final r in groups.first.rows) r.title], ['Main checkout', 'tab-sync']);
      expect(groups.last.label, 'Single checkouts');
      expect(groups.last.repoKey, isNull);
      expect([for (final r in groups.last.rows) r.title], ['Main checkout']);
    });

    test('a folder no repo owns is a place under Other folders', () {
      final snapshot = snapshotOf(
        workspaces: [wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile')],
        panes: [wirePaneIn('p1', 'w1', 'w1:t1', cwd: notes, agent: 'omp')],
      );
      final groups = placesForForm(snapshot);

      // Newest first: a pane was in this folder a moment ago, so its section is
      // the first group here.
      final folders = groups.firstWhere((g) => g.label == 'Other folders');
      expect(folders.label, 'Other folders');
      expect(folders.repoKey, isNull);
      expect([for (final r in folders.rows) r.title], ['notes']);
      expect(folders.rows.single.kind, PlaceKind.folder);
      expect(folders.rows.single.secondLine, '…/u/notes', reason: 'two `notes` folders are otherwise one row');
    });

    test('no places at all is no groups', () {
      expect(placesForForm(snapshotOf(workspaces: const [])), isEmpty);
    });
  });

  group('what a row is allowed to say', () {
    test('a name the person gave wins over the folder and Main checkout', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile'),
          wireWorkspace('w2', worktree: linkedAt(linked), label: 'review the tab sync'),
        ],
      );
      final groups = placesForForm(snapshot);
      expect(groups.first.rows[1].title, 'review the tab sync');
    });

    test('a branch is named only where the repo has several checkouts', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile'),
          wireWorkspace('w2', worktree: linkedAt(linked), label: 'tab-sync'),
          wireWorkspace(
            'w3',
            worktree: primaryAt('/home/u/workspace/hb9-wf', repo: 'hb9-wf'),
            label: 'hb9-wf',
          ),
        ],
      );
      final groups = placesForForm(
        snapshot,
        branchOf: (path) => switch (path) {
          primary => 'main',
          linked => 'feat/tab-sync',
          _ => 'main',
        },
      );

      expect(groups.first.rows[1].branch, 'feat/tab-sync');
      expect(groups.last.rows.single.branch, isNull, reason: 'one checkout needs no branch to be told apart');
    });

    test('a checkout with no agent says nothing about agents', () {
      final snapshot = snapshotOf(
        workspaces: [wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile')],
      );
      expect(placesForForm(snapshot).first.rows.single.countLabel, isEmpty);
    });
  });

  group('what runs where', () {
    test('a blocked agent is counted, named and drawn first in its repo', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile'),
          wireWorkspace('w2', worktree: linkedAt(linked), label: 'tab-sync'),
        ],
        panes: [
          wirePaneIn('p1', 'w2', 'w2:t1', cwd: linked, agent: 'omp', status: 'blocked'),
          wirePaneIn('p2', 'w2', 'w2:t1', cwd: '$linked/app', agent: 'claude', status: 'working'),
        ],
      );
      final rows = placesForForm(snapshot).first.rows;

      expect(rows.first.title, 'tab-sync');
      expect(rows.first.status, AgentStatus.blocked);
      expect(rows.first.countLabel, '2 agents');
      expect(rows.first.needsYou, isTrue);
      expect(rows.last.title, 'Main checkout');
    });

    test('a pane in a sibling folder that only shares a name prefix is not counted', () {
      final snapshot = snapshotOf(
        workspaces: [wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile')],
        panes: [wirePaneIn('p1', 'w1', 'w1:t1', cwd: '$primary-extra', agent: 'omp')],
      );
      final checkout = [
        for (final g in placesForForm(snapshot))
          for (final r in g.rows)
            if (r.kind == PlaceKind.checkout) r,
      ].single;
      expect(checkout.agentCount, 0);
      expect(checkout.needsYou, isFalse);
    });
  });

  group('order', () {
    test('a repo used a minute ago comes before one used yesterday', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace(
            'w1',
            worktree: primaryAt('/home/u/workspace/old', repo: 'old'),
            label: 'old',
          ),
          wireWorkspace(
            'w2',
            worktree: primaryAt('/home/u/workspace/new', repo: 'new'),
            label: 'new',
          ),
          wireWorkspace(
            'w3',
            worktree: linkedAt('/home/u/.herdr/worktrees/new/one', repo: 'new'),
            label: 'one',
          ),
        ],
        panes: [wirePaneIn('p1', 'w2', 'w2:t1', cwd: '/home/u/workspace/new', agent: 'omp')],
      );
      final groups = placesForForm(snapshot);
      expect(groups.first.label, 'new', reason: 'a pane was there');
    });

    test('a pane working below a checkout ranks that repo first', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace(
            'w1',
            worktree: primaryAt('/home/u/workspace/old', repo: 'old'),
            label: 'old',
          ),
          wireWorkspace(
            'w2',
            worktree: primaryAt('/home/u/workspace/new', repo: 'new'),
            label: 'new',
          ),
          wireWorkspace(
            'w3',
            worktree: linkedAt('/home/u/.herdr/worktrees/new/one', repo: 'new'),
            label: 'one',
          ),
        ],
        // Not the checkout root: the pane is two folders below it.
        panes: [wirePaneIn('p1', 'w2', 'w2:t1', cwd: '/home/u/workspace/new/app/lib', agent: 'omp')],
      );
      expect(placesForForm(snapshot).first.label, 'new', reason: 'where I was, not where a string matched');
    });

    test('a checkout no pane sits in is still listed', () {
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile'),
          wireWorkspace('w2', worktree: linkedAt(linked), label: 'tab-sync'),
        ],
      );
      expect([for (final r in placesForForm(snapshot).first.rows) r.path], contains(linked));
    });
  });
}
