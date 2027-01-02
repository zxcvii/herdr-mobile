// What the start form offers as a place, and how it is named and ordered.
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/herdr_models.dart' show AgentStatus;
import 'package:herdr_mobile/data/models/places_for_form.dart';
import 'package:herdr_mobile/data/models/repo_facts.dart';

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

  group('when herdr reports no provenance (herdr-core answers worktree: null)', () {
    test('a group with something running comes before folders nobody is in', () {
      final snapshot = snapshotOf(
        workspaces: [wireWorkspace('w1'), wireWorkspace('w2'), wireWorkspace('w3')],
        panes: [
          // A folder nobody is in, first in herdr's own order.
          wirePaneIn('p1', 'w1', 'w1:t1', cwd: '/home/u/projects/old', agent: null),
          wirePaneIn('p2', 'w2', 'w2:t1', cwd: '/home/u/projects/herdr-mobile', agent: 'omp', status: 'working'),
          wirePaneIn('p3', 'w3', 'w3:t1', cwd: '/home/u/.herdr/worktrees/herdr-mobile/tab-sync', agent: 'omp'),
        ],
      );
      const common = '/home/u/projects/herdr-mobile/.git';
      final facts = {
        '/home/u/projects/herdr-mobile': const RepoFacts(
          path: '/home/u/projects/herdr-mobile',
          repoRoot: '/home/u/projects/herdr-mobile',
          repoName: 'herdr-mobile',
          gitDir: common,
          commonDir: common,
          isLinked: false,
        ),
        '/home/u/.herdr/worktrees/herdr-mobile/tab-sync': const RepoFacts(
          path: '/home/u/.herdr/worktrees/herdr-mobile/tab-sync',
          repoRoot: '/home/u/projects/herdr-mobile',
          repoName: 'herdr-mobile',
          gitDir: '$common/worktrees/tab-sync',
          commonDir: common,
          isLinked: true,
        ),
      };

      final groups = placesForForm(snapshot, repoFacts: facts);
      expect(groups.first.label, 'herdr-mobile', reason: 'the two rows are spent where work is happening');
      // The folder nobody is in keeps its own group, with no checkout to show.
      expect(groups.last.label, 'old');
      expect(groups.last.rows.single.title, 'No checkout');
    });

    test('the files group the checkouts into their repo', () {
      // Four workspaces, plain as far as herdr is concerned, and the panes say
      // where each one works.
      final snapshot = snapshotOf(
        workspaces: [
          wireWorkspace('w1', label: 'switch'),
          wireWorkspace('w2', label: 'switch'),
          wireWorkspace('w3', label: 'tab-sync'),
        ],
        panes: [
          wirePaneIn('p1', 'w1', 'w1:t1', cwd: '/home/u/projects/herdr-mobile', agent: 'omp'),
          wirePaneIn('p2', 'w2', 'w2:t1', cwd: '/home/u/.herdr/worktrees/herdr-mobile/workspace-lists', agent: 'omp'),
          wirePaneIn('p3', 'w3', 'w3:t1', cwd: '/home/u/.herdr/worktrees/herdr-mobile/tab-sync', agent: 'claude'),
        ],
      );
      const common = '/home/u/projects/herdr-mobile/.git';
      final facts = {
        '/home/u/projects/herdr-mobile': const RepoFacts(
          path: '/home/u/projects/herdr-mobile',
          repoRoot: '/home/u/projects/herdr-mobile',
          repoName: 'herdr-mobile',
          gitDir: common,
          commonDir: common,
          isLinked: false,
        ),
        '/home/u/.herdr/worktrees/herdr-mobile/workspace-lists': const RepoFacts(
          path: '/home/u/.herdr/worktrees/herdr-mobile/workspace-lists',
          repoRoot: '/home/u/projects/herdr-mobile',
          repoName: 'herdr-mobile',
          gitDir: '$common/worktrees/workspace-lists',
          commonDir: common,
          isLinked: true,
        ),
        '/home/u/.herdr/worktrees/herdr-mobile/tab-sync': const RepoFacts(
          path: '/home/u/.herdr/worktrees/herdr-mobile/tab-sync',
          repoRoot: '/home/u/projects/herdr-mobile',
          repoName: 'herdr-mobile',
          gitDir: '$common/worktrees/tab-sync',
          commonDir: common,
          isLinked: true,
        ),
      };

      final groups = placesForForm(snapshot, repoFacts: facts, machineUser: 'switch');

      expect(groups, hasLength(1), reason: 'one repo, not three folders');
      final group = groups.single;
      expect(group.label, 'herdr-mobile');
      expect(group.isRepo, isTrue);
      expect(group.rows, hasLength(3));
      expect(group.rows.first.title, 'Main checkout', reason: 'the repo\'s own checkout names itself');
      expect(group.rows.first.secondLine, isNull, reason: 'only where it decides, and it does not here');
      expect(group.rows.map((r) => r.title), containsAll(['workspace-lists', 'tab-sync']));
      expect(group.mainCheckout, '/home/u/projects/herdr-mobile');
    });

    test('the branch names a worktree where two of them sit in one repo', () {
      final snapshot = snapshotOf(
        workspaces: [wireWorkspace('w1'), wireWorkspace('w2')],
        panes: [
          wirePaneIn('p1', 'w1', 'w1:t1', cwd: '/home/u/.herdr/worktrees/herdr-mobile/a', agent: 'omp'),
          wirePaneIn('p2', 'w2', 'w2:t1', cwd: '/home/u/.herdr/worktrees/herdr-mobile/b', agent: 'omp'),
        ],
      );
      const common = '/home/u/projects/herdr-mobile/.git';
      RepoFacts at(String name, String branch) => RepoFacts(
        path: '/home/u/.herdr/worktrees/herdr-mobile/$name',
        repoRoot: '/home/u/projects/herdr-mobile',
        repoName: 'herdr-mobile',
        gitDir: '$common/worktrees/$name',
        commonDir: common,
        isLinked: true,
        branch: branch,
      );
      final facts = {
        '/home/u/.herdr/worktrees/herdr-mobile/a': at('a', 'feat/a'),
        '/home/u/.herdr/worktrees/herdr-mobile/b': at('b', 'feat/b'),
      };

      final group = placesForForm(snapshot, repoFacts: facts, branchOf: (path) => facts[path]?.branch).single;
      expect(group.rows.map((r) => r.secondLine), ['feat/a', 'feat/b']);
    });
  });

  group('the groups a person sees', () {
    test('every repo is one group: several checkouts or only the main one', () {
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
      // A repo with one open checkout reads as a group too: its header names
      // the repo once and its only row is `Main checkout`, the same shape as a
      // repo whose worktrees are beside it.
      expect(groups.last.label, 'hb9-wf');
      expect(groups.last.repoKey, isNotNull);
      expect(groups.last.rows, hasLength(1));
      expect(groups.last.rows.single.title, 'Main checkout');
      expect(groups.last.mainCheckout, '/home/u/workspace/hb9-wf');
    });

    test('a folder no repo owns is its own group, and its row says No checkout', () {
      final snapshot = snapshotOf(
        workspaces: [wireWorkspace('w1', worktree: primaryAt(primary), label: 'herdr-mobile')],
        panes: [wirePaneIn('p1', 'w1', 'w1:t1', cwd: notes, agent: 'omp')],
      );
      final groups = placesForForm(snapshot);

      // Newest first: a pane was in this folder a moment ago, so its group is
      // the first one here.
      final folders = groups.firstWhere((g) => g.label == 'notes');
      expect(folders.label, 'notes', reason: 'the header names the place');
      expect(folders.repoKey, isNull, reason: 'no repo owns it, so no `+` is offered');
      expect(folders.rows.single.kind, PlaceKind.folder);
      expect(folders.rows.single.title, 'No checkout', reason: 'there is no checkout here to call Main');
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
