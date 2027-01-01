import 'herdr_models.dart';
import 'repo_facts.dart';

/// A checkout of a repo that herdr has open as a workspace: where a folder
/// "lives" for a person who thinks in repos and worktrees, not paths.
class Place {
  const Place({
    required this.repoKey,
    required this.repoName,
    required this.checkoutPath,
    required this.workspaceId,
    required this.isLinked,
  });

  final String repoKey;
  final String repoName;
  final String checkoutPath;

  /// The herdr workspace that is this checkout.
  final String workspaceId;

  /// True for a linked worktree, false for the repo's primary checkout.
  final bool isLinked;

  /// The folder's own name: what the person sees on disk.
  String get checkoutName => folderNameOf(checkoutPath);
}

/// The workspaces of one repo that herdr groups together.
class RepoGroup {
  const RepoGroup({required this.repoKey, required this.repoName, required this.checkouts});

  final String repoKey;
  final String repoName;

  /// Primary first, then linked checkouts in herdr's order.
  final List<Workspace> checkouts;
}

/// The last segment of [path]: what the person sees on disk.
String folderNameOf(String path) {
  final parts = path.split('/').where((s) => s.isNotEmpty);
  return parts.isEmpty ? '/' : parts.last;
}

/// [path] without the trailing slash a pasted folder often carries, so two
/// spellings of one folder compare equal.
String trimTrailingSlash(String path) =>
    path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path;

/// Characters that never belong in a path the phone types into a shell.
final controlChars = RegExp(r'[\x00-\x1f\x7f]');

/// Most working directories offered as places on their own.
const maxRecentFolders = 8;

/// Working directories already in use on the machine, for one-tap reuse:
/// distinct absolute paths, those of agents first. Newest first is herdr's
/// order, which is what a place list wants: where I was, on top.
List<String> recentFolders(Snapshot snapshot, {int max = maxRecentFolders}) {
  final seen = <String>{};
  final out = <String>[];
  void add(Pane p) {
    final cwd = p.cwd;
    if (cwd == null || !cwd.startsWith('/') || cwd == '/' || controlChars.hasMatch(cwd)) {
      return;
    }
    if (out.length < max && seen.add(cwd)) {
      out.add(cwd);
    }
  }

  for (final p in snapshot.panes) {
    if (p.isAgent) add(p);
  }
  for (final p in snapshot.panes) {
    if (!p.isAgent) add(p);
  }
  return out;
}

/// The facts of the checkout [cwd] is in (the deepest one that contains it).
RepoFacts? _factsAt(String? cwd, Map<String, RepoFacts> facts) {
  if (cwd == null || facts.isEmpty) return null;
  final dir = trimTrailingSlash(cwd);
  RepoFacts? best;
  for (final f in facts.values) {
    final inside = dir == f.path || dir.startsWith('${f.path}/');
    if (inside && (best == null || f.path.length > best.path.length)) best = f;
  }
  return best;
}

/// Which repo and checkout a folder belongs to, read from the workspaces' git
/// provenance, or from the machine's own `.git` files ([repoFacts]) when herdr
/// reports none: herdr-core sends `worktree: null` for every workspace, and then
/// this is the only way a repo's checkouts find each other. Built per snapshot; one instance answers every where-line, so
/// the board, the notification and the toast name a folder the same way.
class PlaceIndex {
  PlaceIndex._(this.repos, this._places, this._groupOf, this.anchors);

  factory PlaceIndex.of(Snapshot s, {Map<String, RepoFacts> repoFacts = const {}}) {
    final byRepo = <String, List<Workspace>>{};
    final places = <Place>[];
    final anchors = <String, Place>{};
    // Where each workspace works, for a workspace herdr gives no provenance:
    // its first pane that knows its folder.
    final cwdOf = <String, String>{};
    for (final p in s.panes) {
      final cwd = p.cwd;
      if (cwd != null && cwd.isNotEmpty) cwdOf.putIfAbsent(p.workspaceId, () => cwd);
    }
    final nameOfRepo = <String, String>{};
    final linkedOf = <String, bool>{};
    for (final w in s.workspaces) {
      final wt = w.worktree;
      final facts = wt == null ? _factsAt(cwdOf[w.id], repoFacts) : null;
      final repoKey = wt?.repoKey ?? facts?.commonDir;
      if (repoKey == null) continue;
      final checkoutPath = trimTrailingSlash(wt?.checkoutPath ?? facts!.path);
      final place = Place(
        repoKey: repoKey,
        repoName: wt?.repoName ?? facts!.repoName,
        checkoutPath: checkoutPath,
        workspaceId: w.id,
        isLinked: wt?.isLinked ?? facts!.isLinked,
      );
      byRepo.putIfAbsent(repoKey, () => []).add(w);
      places.add(place);
      nameOfRepo[repoKey] = place.repoName;
      linkedOf[w.id] = place.isLinked;
      anchors.putIfAbsent(repoKey, () => place);
    }
    final repos = <RepoGroup>[];
    final groupOf = <String, RepoGroup>{};
    for (final entry in byRepo.entries) {
      final ws = entry.value;
      if (ws.length < 2) continue;
      final group = RepoGroup(
        repoKey: entry.key,
        repoName: nameOfRepo[entry.key] ?? folderNameOf(entry.key),
        // The repo's own checkout first, then its linked worktrees: the same
        // order the machine screen shows. Read from the places built above,
        // since herdr no longer states it.
        checkouts: [...ws.where((w) => linkedOf[w.id] == false), ...ws.where((w) => linkedOf[w.id] == true)],
      );
      repos.add(group);
      for (final w in ws) {
        groupOf[w.id] = group;
      }
    }
    return PlaceIndex._(repos, places, groupOf, anchors.values.toList(growable: false));
  }

  /// Repos with two or more open checkouts, in the order herdr lists them.
  /// A repo with one is an ordinary workspace.
  final List<RepoGroup> repos;
  final List<Place> _places;
  final Map<String, RepoGroup> _groupOf;

  /// One checkout per repo herdr knows by its git provenance, repos with a
  /// single open checkout included: a workspace to ask `worktree.list` about.
  final List<Place> anchors;

  /// The workspace herdr has open for the checkout at [path]; null when none.
  String? workspaceAt(String path) {
    final dir = trimTrailingSlash(path);
    for (final p in _places) {
      if (p.checkoutPath == dir) return p.workspaceId;
    }
    return null;
  }

  /// Whether herdr has a workspace open for the checkout at [path].
  bool isOpenCheckout(String path) => workspaceAt(path) != null;

  /// The checkout [cwd] is in: the longest checkout path that is [cwd] or a
  /// parent of it at a `/` boundary (`/r/app` does not contain `/r/app-2`).
  /// Null for no cwd, a relative one, or a folder in no known checkout.
  Place? of(String? cwd) {
    if (cwd == null || !cwd.startsWith('/')) return null;
    final dir = trimTrailingSlash(cwd);
    Place? best;
    for (final p in _places) {
      final path = p.checkoutPath;
      final inside = dir == path || (path == '/' ? true : dir.startsWith('$path/'));
      if (inside && (best == null || path.length > best.checkoutPath.length)) {
        best = p;
      }
    }
    return best;
  }

  /// The checkout a workspace is, null for a plain workspace.
  Place? ofWorkspace(String workspaceId) {
    for (final p in _places) {
      if (p.workspaceId == workspaceId) return p;
    }
    return null;
  }

  /// The group a workspace is shown in, null for a plain workspace or a repo
  /// with a single open checkout.
  RepoGroup? groupOf(String workspaceId) => _groupOf[workspaceId];
}
