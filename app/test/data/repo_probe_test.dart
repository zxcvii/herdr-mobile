import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/services/repo_probe.dart';

/// A machine's files as a person set them up: paths and their contents.
class _FakeFiles implements RepoRead {
  _FakeFiles(this.kinds, this.files);

  final Map<String, EntryKind> kinds;
  final Map<String, String> files;

  @override
  Future<EntryKind> kindOf(String path) async => kinds[path] ?? EntryKind.other;

  @override
  Future<String> textOf(String path) async => files[path] ?? '';

  /// Links a test setup declares: `~/projects/...` → `~/orca/projects/...`.
  final Map<String, String> links = {};

  @override
  Future<String> realOf(String path) async => links[path] ?? path;

  /// A machine in this repo's own shape: the repo's main checkout plus two
  /// linked worktrees, one of them detached.
  factory _FakeFiles.herdrMobile() {
    const main = '/Users/switch/projects/herdr-mobile';
    final kinds = <String, EntryKind>{'$main/.git': EntryKind.dir};
    final files = <String, String>{'$main/.git/HEAD': 'ref: refs/heads/main\n', '$main/app/lib/x.dart': 'code'};
    for (final (name, branch) in [('tab-sync', 'feat/tab-sync'), ('workspace-lists', 'feat/workspace-lists')]) {
      final path = '/Users/switch/.herdr/worktrees/herdr-mobile/$name';
      kinds['$path/.git'] = EntryKind.file;
      kinds['$main/.git/worktrees/$name'] = EntryKind.dir;
      files['$path/.git'] = 'gitdir: $main/.git/worktrees/$name\n';
      files['$main/.git/worktrees/$name/HEAD'] = 'ref: refs/heads/$branch\n';
      files['$path/.git/HEAD'] = 'ref: refs/heads/$branch\n';
    }
    // A detached worktree: HEAD is a commit id, so there is no branch to show.
    const detached = '/Users/switch/.herdr/worktrees/herdr-mobile/audit';
    kinds['$detached/.git'] = EntryKind.file;
    files['$detached/.git'] = 'gitdir: $main/.git/worktrees/audit\n';
    files['$main/.git/worktrees/audit/HEAD'] = '9d1f0a2b\n';
    return _FakeFiles(kinds, files);
  }
}

void main() {
  test('a repo and its worktrees share one key, and the main checkout is not linked', () async {
    final facts = await readRepoFacts(_FakeFiles.herdrMobile(), const [
      '/Users/switch/projects/herdr-mobile',
      '/Users/switch/.herdr/worktrees/herdr-mobile/tab-sync',
      '/Users/switch/.herdr/worktrees/herdr-mobile/workspace-lists',
    ]);

    expect(facts, hasLength(3));
    final keys = {for (final f in facts.values) f.commonDir};
    expect(keys, {'/Users/switch/projects/herdr-mobile/.git'}, reason: 'one repo, three checkouts');
    expect(facts['/Users/switch/projects/herdr-mobile']!.isLinked, isFalse);
    expect(facts['/Users/switch/.herdr/worktrees/herdr-mobile/tab-sync']!.isLinked, isTrue);
    expect(facts['/Users/switch/.herdr/worktrees/herdr-mobile/tab-sync']!.repoName, 'herdr-mobile');
  });

  test('the branch is each checkout\'s own', () async {
    final facts = await readRepoFacts(_FakeFiles.herdrMobile(), const [
      '/Users/switch/projects/herdr-mobile',
      '/Users/switch/.herdr/worktrees/herdr-mobile/tab-sync',
      '/Users/switch/.herdr/worktrees/herdr-mobile/workspace-lists',
      '/Users/switch/.herdr/worktrees/herdr-mobile/audit',
    ]);
    expect(facts['/Users/switch/projects/herdr-mobile']!.branch, 'main');
    expect(facts['/Users/switch/.herdr/worktrees/herdr-mobile/tab-sync']!.branch, 'feat/tab-sync');
    expect(facts['/Users/switch/.herdr/worktrees/herdr-mobile/workspace-lists']!.branch, 'feat/workspace-lists');
    expect(
      facts['/Users/switch/.herdr/worktrees/herdr-mobile/audit']!.branch,
      isNull,
      reason: 'a detached HEAD has no branch to name',
    );
    expect(facts['/Users/switch/.herdr/worktrees/herdr-mobile/audit']!.isLinked, isTrue);
  });

  test('a checkout reached through a link shares its repo key with git\'s real spelling', () async {
    // This machine's own shape: the desktop shows `~/projects/herdr-mobile`,
    // which is a link; git's worktrees name `~/orca/projects/herdr-mobile`.
    const linkedSpelling = '/Users/switch/projects/herdr-mobile';
    const real = '/Users/switch/orca/projects/herdr-mobile';
    final kinds = <String, EntryKind>{'$linkedSpelling/.git': EntryKind.dir};
    final files = <String, String>{'$linkedSpelling/.git/HEAD': 'ref: refs/heads/main\n'};
    const worktree = '/Users/switch/.herdr/worktrees/herdr-mobile/tab-sync';
    kinds['$worktree/.git'] = EntryKind.file;
    kinds['$real/.git/worktrees/tab-sync'] = EntryKind.dir;
    files['$worktree/.git'] = 'gitdir: $real/.git/worktrees/tab-sync\n';
    files['$real/.git/worktrees/tab-sync/HEAD'] = 'ref: refs/heads/feat/tab-sync\n';

    final io = _FakeFiles(kinds, files)..links['$linkedSpelling/.git'] = '$real/.git';
    final facts = await readRepoFacts(io, const [linkedSpelling, worktree]);

    expect(facts[linkedSpelling]!.commonDir, '$real/.git');
    expect(facts[worktree]!.commonDir, '$real/.git', reason: 'one repo, one key, whatever the spelling');
    expect(facts[worktree]!.repoRoot, real);
  });

  test('a folder inside a checkout finds the checkout', () async {
    final facts = await readRepoFacts(_FakeFiles.herdrMobile(), const ['/Users/switch/projects/herdr-mobile/app/lib']);
    expect(facts['/Users/switch/projects/herdr-mobile']!.branch, 'main', reason: 'climbed two folders up');
  });

  test('a folder in no repo stays a plain folder', () async {
    final facts = await readRepoFacts(_FakeFiles.herdrMobile(), const ['/Users/switch/projects/hb9-wf']);
    expect(facts, isEmpty);
  });

  test('a worktree whose .git names a folder that is not one is skipped, not guessed', () async {
    final io = _FakeFiles(
      {'/tmp/x/.git': EntryKind.file, '/tmp/nested/.git': EntryKind.dir},
      {'/tmp/x/.git': 'gitdir: /tmp/a/b/c/git/worktrees/x\n', '/tmp/x/.git/HEAD': 'ref: refs/heads/x\n'},
    );
    expect(await readRepoFacts(io, const ['/tmp/x']), isEmpty);
  });

  test('no folder is read twice in one run', () async {
    final io = _NoTwiceFiles(_FakeFiles.herdrMobile().kinds, _FakeFiles.herdrMobile().files);
    await readRepoFacts(io, const [
      '/Users/switch/projects/herdr-mobile',
      '/Users/switch/projects/herdr-mobile/app',
      '/Users/switch/projects/herdr-mobile/app/lib',
    ]);
    expect(io.repeated, isEmpty, reason: 'three folders in one checkout, one climb');
  });
}

class _NoTwiceFiles implements RepoRead {
  _NoTwiceFiles(this._kinds, this._files);

  final Map<String, EntryKind> _kinds;
  final Map<String, String> _files;
  final Set<String> _asked = {};
  final List<String> repeated = [];

  @override
  Future<EntryKind> kindOf(String path) async {
    if (!_asked.add('kind:$path')) repeated.add(path);
    return _kinds[path] ?? EntryKind.other;
  }

  @override
  Future<String> textOf(String path) async {
    if (!_asked.add('text:$path')) repeated.add(path);
    return _files[path] ?? '';
  }

  @override
  Future<String> realOf(String path) async => path;
}
