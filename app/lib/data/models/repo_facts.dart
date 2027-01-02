import 'package:flutter/foundation.dart' show immutable;

/// What the machine's files say about a checkout: which repo it belongs to,
/// whether it is the repo's own folder or a linked worktree, and its branch.
///
/// Read from `.git` itself (`<checkout>/.git` is a folder for the repo's main
/// checkout and a file pointing at `<main>/.git/worktrees/<name>` for a linked
/// one), so it works on any git checkout and needs no shell, no `git` binary
/// and no herdr version that reports provenance. herdr-core reports no
/// `workspace.worktree` (verified on 0.1.23: every workspace answers null), which
/// is why the start form showed one repo's four checkouts as four folders.
@immutable
class RepoFacts {
  const RepoFacts({
    required this.path,
    required this.repoRoot,
    required this.repoName,
    required this.gitDir,
    required this.commonDir,
    required this.isLinked,
    this.branch,
  });

  /// The checkout this was read from (no trailing slash).
  final String path;

  /// The repo's main checkout folder.
  final String repoRoot;

  /// Its folder name, which is what a person calls the repo.
  final String repoName;

  /// The checkout's own git directory: the repo's for the main checkout, its
  /// entry under `<main>/.git/worktrees/` for a linked one (where its HEAD is).
  final String gitDir;

  /// The repo's shared git directory, the same for every checkout of the repo.
  /// It is the repo's key: two checkouts with the same one are twins.
  final String commonDir;

  /// A worktree beside the repo's main checkout.
  final bool isLinked;

  /// The branch checked out here; null on a detached HEAD and when unreadable.
  final String? branch;

  @override
  bool operator ==(Object other) =>
      other is RepoFacts &&
      other.path == path &&
      other.repoRoot == repoRoot &&
      other.gitDir == gitDir &&
      other.commonDir == commonDir &&
      other.isLinked == isLinked &&
      other.branch == branch;

  @override
  int get hashCode => Object.hash(path, repoRoot, gitDir, commonDir, isLinked, branch);
}
