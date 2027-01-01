import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/repo_facts.dart';
import 'remote_files.dart';

/// The little this needs from a machine's files, so the rules below are testable
/// without a machine.
abstract interface class RepoRead {
  /// Whether [path] is a folder, a file, or nothing we can see.
  Future<EntryKind> kindOf(String path);

  /// The first few bytes of [path] as text; a failure reads as `''`.
  Future<String> textOf(String path);

  /// The path links really point at ([path] itself when it cannot be asked).
  Future<String> realOf(String path);
}

enum EntryKind { dir, file, other }

/// [RepoRead] over the connection's files (`fs` through the agent helper, or
/// SFTP): the same reads the file browser uses, on the same channel.
class RemoteRepoRead implements RepoRead {
  RemoteRepoRead(this._files);

  final RemoteFiles _files;

  @override
  Future<EntryKind> kindOf(String path) async {
    try {
      final stat = await _files.stat(path);
      return stat.isDirectory ? EntryKind.dir : (stat.isFile ? EntryKind.file : EntryKind.other);
    } on Object {
      return EntryKind.other;
    }
  }

  @override
  Future<String> textOf(String path) async {
    try {
      final bytes = await _files.read(path, length: 4096);
      return utf8.decode(bytes, allowMalformed: true);
    } on Object catch (e) {
      debugPrint('repo probe could not read $path: $e');
      return '';
    }
  }

  @override
  Future<String> realOf(String path) async {
    try {
      return _trim(await _files.realpath(path));
    } on Object {
      return path;
    }
  }
}

/// [repoFacts] for each checkout among [containers], keyed by the checkout's
/// path. A container is a folder someone works in, which may be the checkout or
/// a folder inside it: the nearest checkout above it wins.
///
/// [RepoFacts] comes from git's own files (`<checkout>/.git` is a folder for the
/// repo's main checkout and a file naming `<main>/.git/worktrees/<name>` for a
/// linked one), so it needs no shell, no `git` binary and no herdr version that
/// reports provenance. herdr-core reports none (verified on 0.1.23: every
/// workspace answers `worktree: null`), which is why one repo's four checkouts
/// showed as four unrelated folders.
Future<Map<String, RepoFacts>> readRepoFacts(RepoRead io, Iterable<String> containers) async {
  final out = <String, RepoFacts>{};
  final seen = <String>{};
  for (final container in {...containers.where((p) => p.isNotEmpty && p.startsWith('/'))}) {
    final facts = await _factsAtOrAbove(io, _trim(container), seen);
    if (facts != null) out[facts.path] = facts;
  }
  return out;
}

/// Walks up from [path] (at most 8 folders) to the nearest folder holding a
/// `.git`. Stops early when the folder was asked about already: in `mapOf(paths)`
/// nothing in one run is read twice.
Future<RepoFacts?> _factsAtOrAbove(RepoRead io, String path, Set<String> seen) async {
  var at = path;
  for (var i = 0; i < 8; i++) {
    final facts = await _factsOf(io, at, seen);
    if (facts != null) return facts;
    final up = _parentOf(at);
    if (up == null) return null;
    at = up;
  }
  return null;
}

Future<RepoFacts?> _factsOf(RepoRead io, String path, Set<String> seen) async {
  if (!seen.add(path)) return null;
  final dotGit = '$path/.git';
  final kind = await io.kindOf(dotGit);
  switch (kind) {
    case EntryKind.dir:
      // The repo's own checkout: its HEAD is at `<path>/.git/HEAD`.
      // The repo's own folder, and its real spelling: a checkout reached
      // through a link (`~/projects` → `~/orca/projects`) must still share one
      // key with the worktrees git named by its real path, or they would not
      // group.
      final common = await io.realOf(dotGit);
      final root = _rootOf(common);
      return RepoFacts(
        path: path,
        repoRoot: root ?? path,
        repoName: _nameOf(root ?? path),
        gitDir: dotGit,
        commonDir: common,
        isLinked: false,
        branch: _branchIn(await io.textOf('$dotGit/HEAD')),
      );
    case EntryKind.file:
      // A linked worktree: `.git` holds `gitdir: <main>/.git/worktrees/<name>`.
      final gitDir = _gitdirIn(await io.textOf(dotGit));
      if (gitDir == null) return null;
      final commonDir = _commonDirOf(gitDir);
      if (commonDir == null) return null;
      final common = await io.realOf(commonDir);
      final root = _rootOf(common);
      if (root == null) return null;
      return RepoFacts(
        path: path,
        repoRoot: root,
        repoName: _nameOf(root),
        gitDir: gitDir,
        commonDir: common,
        isLinked: true,
        // The linked entry's own HEAD: the branch checked out in this worktree.
        branch: _branchIn(await io.textOf('$gitDir/HEAD')),
      );
    case EntryKind.other:
      return null;
  }
}

/// `gitdir: <path>`, the whole content of a linked worktree's `.git` file.
String? _gitdirIn(String file) {
  for (final line in const LineSplitter().convert(file)) {
    final t = line.trim();
    if (t.startsWith('gitdir:')) {
      final path = t.substring('gitdir:'.length).trim();
      return path.isEmpty ? null : _trim(path);
    }
  }
  return null;
}

/// The shared git directory a linked checkout's git dir belongs to:
/// `<common>/worktrees/<name>` → `<common>`. Null when it is not that shape.
String? _commonDirOf(String gitDir) {
  const marker = '/worktrees/';
  final i = gitDir.lastIndexOf(marker);
  if (i <= 0) return null;
  final entry = gitDir.substring(i + marker.length);
  // One level under `worktrees`, never deeper: a nested repo is not this repo.
  if (entry.isEmpty || entry.contains('/')) return null;
  return gitDir.substring(0, i);
}

/// The checkout a shared git directory belongs to: `<root>/.git` → `<root>`.
String? _rootOf(String commonDir) {
  if (!commonDir.endsWith('/.git')) return null;
  final root = commonDir.substring(0, commonDir.length - '/.git'.length);
  return root.isEmpty ? null : root;
}

/// The branch a HEAD file names: `ref: refs/heads/<branch>`. A detached HEAD
/// (a bare commit id) and an unreadable file are null.
String? _branchIn(String head) {
  for (final line in const LineSplitter().convert(head)) {
    final t = line.trim();
    if (!t.startsWith('ref:')) continue;
    final ref = t.substring('ref:'.length).trim();
    const heads = 'refs/heads/';
    return ref.startsWith(heads) ? ref.substring(heads.length) : ref;
  }
  return null;
}

String? _parentOf(String path) {
  final at = path.lastIndexOf('/');
  if (at <= 0) return null;
  return path.substring(0, at);
}

String _trim(String path) => path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path;

String _nameOf(String path) {
  final at = path.lastIndexOf('/');
  return at < 0 || at == path.length - 1 ? path : path.substring(at + 1);
}
