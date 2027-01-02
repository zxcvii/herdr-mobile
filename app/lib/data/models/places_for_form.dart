import 'package:flutter/foundation.dart' show immutable;

import '../words/plural.dart';
import '../words/place_name.dart' show shortPath;
import 'herdr_models.dart';
import 'places.dart';
import 'repo_facts.dart';

/// What kind of place a row is: a checkout a repo owns, or a folder on its own.
enum PlaceKind {
  checkout,

  /// A working folder no git checkout owns (a scratch folder, notes).
  folder,
}

/// One row of a place list: a herdr space's checkout, or a plain folder.
/// Built once per snapshot by [placesForForm], so the row a person tapped is
/// the row they saw (the board and the start form name one folder the same way).
@immutable
class PlaceEntry {
  const PlaceEntry({
    required this.title,
    required this.path,
    required this.kind,
    required this.status,
    required this.agentCount,
    required this.rank,
    this.repoKey,
    this.workspaceId,
    this.branch,
    this.isLinked = false,
    this.closed = false,
  });

  /// What the person reads: the workspace label they gave, `Main checkout` for
  /// a repo's primary one, or the folder's own name.
  final String title;

  /// The folder to start in, when the row is chosen.
  final String path;

  final PlaceKind kind;

  /// The roll-up of the agents working in this place.
  final AgentStatus status;

  /// How many agents work here. Zero means nothing to say about it.
  final int agentCount;

  /// Last use, lowest first (see [placesForForm]).
  final int rank;

  /// The repo whose group this row belongs to, null for a plain folder.
  final String? repoKey;

  /// The herdr workspace this checkout is open in, null for a plain folder.
  final String? workspaceId;

  /// The branch, named only where it decides which place this is (a repo with
  /// several open checkouts, or a checkout herdr has closed).
  final String? branch;

  /// What the row's second line says: the branch where it decides something,
  /// and the folder's own path tail for a folder no repo owns (two `notes`
  /// folders are otherwise the same row).
  String? get secondLine => branch ?? (kind == PlaceKind.folder ? shortPath(path) : null);

  /// True for a linked worktree, false for a repo's primary checkout.
  final bool isLinked;

  /// True for a checkout herdr reported closed: it is not open, and choosing it
  /// opens it first.
  final bool closed;

  /// `2 agents`, `1 agent`, or empty when nothing runs here.
  String get countLabel => agentCount == 0 ? '' : countOf(agentCount, 'agent');

  /// The one thing that is allowed to be loud in this list.
  bool get needsYou => status == AgentStatus.blocked;
}

/// A run of rows under one header: a repo's checkouts, or the folder no repo
/// owns (a group of one whose row says `No checkout`).
@immutable
class PlaceGroup {
  const PlaceGroup({required this.label, required this.rows, this.repoKey, this.mainCheckout});

  /// The repo's primary checkout, whatever rows this group is currently
  /// showing: a search filter or the two-row cap hands over a subset, and
  /// `New worktree` must still start from the repo.
  final String? mainCheckout;

  /// The repo's name, or a folder's own name when no repo owns it.
  final String label;

  final List<PlaceEntry> rows;

  /// Non-null when this group is one repo, which is what offers `New worktree`.
  final String? repoKey;

  bool get isRepo => repoKey != null;
}

/// The name the app gives one checkout: what the machine screen already shows,
/// so the board, its repo section and this list cannot disagree.
String placeTitle({
  required String label,
  required String repoName,
  required String checkoutName,
  required bool isLinked,
  String? machineUser,
}) {
  final given = label.trim();
  // A workspace's own label (herdr names it after the folder, so a name that
  // differs is one the person typed) wins, as on the machine screen. Not one
  // herdr-core filled in itself: it names a space after the machine's user
  // (`switch`), and four spaces called `switch` name nothing.
  final typed = given.isNotEmpty && given != checkoutName && given != repoName && given != (machineUser ?? '');
  if (typed) return given;
  // Every repo's own checkout reads the same, whether or not a worktree sits
  // beside it: a list where four of them say `Main checkout` and one says its
  // folder name makes the person check each row to learn which it is.
  return isLinked ? checkoutName : 'Main checkout';
}

/// Every place the start form can offer, grouped the way a person thinks:
/// one group per repo (its own checkout and the worktrees beside it, even when
/// that is a single row), then the folders no repo owns.
///
/// [branchOf] reads the branch the machine already knows (the connection's
/// `branchOf`), and is asked only where the branch decides something: inside a
/// repo with two or more open checkouts. Nothing here asks the machine
/// anything, so this is cheap enough to build from every snapshot.
///
/// Order: newest first, since the list answers "where was I". Inside a repo the
/// place that needs the person comes first, then the primary checkout, then the
/// linked ones.
List<PlaceGroup> placesForForm(
  Snapshot snapshot, {
  String? Function(String path)? branchOf,
  Map<String, RepoFacts> repoFacts = const {},
  String? machineUser,
  int maxFolders = maxRecentFolders,
}) {
  final index = PlaceIndex.of(snapshot, repoFacts: repoFacts);
  final recent = recentFolders(snapshot, max: maxFolders);
  // Rank by every folder a pane worked in, not only the ones the cap keeps:
  // otherwise the repo whose agent is working (and is thus asked about most)
  // sinks below folders nobody touched, because its place fell outside the cap.
  final allRecent = recentFolders(snapshot, max: 1 << 20);
  final workspaces = {for (final w in snapshot.workspaces) w.id: w};

  final plainPaths = [
    for (final cwd in recent)
      if (index.of(cwd) == null) cwd,
  ];

  // What runs where: a pane's folder is its checkout, or the longest plain
  // folder it sits in. One pass over the panes, not one per row.
  final rollups = <String, _Rollup>{};
  for (final p in snapshot.panes) {
    if (!p.isAgent) continue;
    final cwd = p.cwd;
    if (cwd == null) continue;
    final place = index.of(cwd);
    final at = place?.checkoutPath ?? _plainFolderOf(cwd, plainPaths);
    if (at == null) continue;
    (rollups[at] ??= _Rollup()).add(p.status);
  }

  int rankOf(String path, {String? workspaceId}) {
    // The same containment rule as everywhere else here: a pane working in
    // `<checkout>/app/lib` is a pane in that checkout, so that repo is the
    // newest one, not the last.
    final i = allRecent.indexWhere((cwd) => cwd == path || cwd.startsWith('$path/'));
    if (i >= 0) return i;
    final w = workspaceId == null ? null : workspaces[workspaceId];
    // No pane sits there: fall back to herdr's own order, after everywhere a
    // pane actually was.
    final at = w == null ? -1 : snapshot.workspaces.indexOf(w);
    return allRecent.length + (at < 0 ? snapshot.workspaces.length : at);
  }

  final repoGroups = <PlaceGroup>[];
  for (final g in index.repos) {
    // Both where the repo and checkout came from (herdr's provenance, or the
    // machine's own `.git` files when it reports none): the index already
    // resolved which workspace is which checkout, so it is asked rather than
    // read off `w.worktree`, which is null on herdr-core.
    final rows = <PlaceEntry>[
      for (final w in g.checkouts)
        if (index.ofWorkspace(w.id) case final place?)
          () {
            final path = place.checkoutPath;
            final r = rollups[path];
            return PlaceEntry(
              title: placeTitle(
                label: w.label,
                repoName: g.repoName,
                checkoutName: folderNameOf(path),
                isLinked: place.isLinked,
                machineUser: machineUser,
              ),
              path: path,
              kind: PlaceKind.checkout,
              status: r?.status ?? w.status,
              agentCount: r?.count ?? 0,
              rank: rankOf(path, workspaceId: w.id),
              repoKey: g.repoKey,
              workspaceId: w.id,
              isLinked: place.isLinked,
              // Two checkouts of one repo share a folder name often enough
              // that the branch is the only thing that tells them apart.
              branch: g.checkouts.length > 1 ? branchOf?.call(path) : null,
            );
          }(),
    ];
    if (rows.isEmpty) continue;
    rows.sort(_insideRepo);
    repoGroups.add(
      PlaceGroup(
        label: g.repoName,
        repoKey: g.repoKey,
        rows: rows,
        // The primary checkout, from the whole repo rather than from what a
        // caller later shows.
        mainCheckout: rows.firstWhere((r) => !r.isLinked, orElse: () => rows.first).path,
      ),
    );
  }

  // A repo with one open checkout is a group of one, not a bare row: the
  // header names the repo once and the row says which checkout it is, which is
  // how a repo with a worktree beside it reads. `PlaceIndex` only groups repos
  // with two or more (the machine screen shows the rest flat), so the ones it
  // leaves alone get their group here, from the anchor it kept for them.
  final singleGroups = <PlaceGroup>[
    for (final place in index.anchors)
      if (index.groupOf(place.workspaceId) == null)
        () {
          final row = _entryOf(machineUser, place, workspaces, rollups, rankOf);
          return PlaceGroup(label: place.repoName, repoKey: place.repoKey, rows: [row], mainCheckout: row.path);
        }(),
  ];

  // A folder no repo owns is a group too, headed by its own name: the header
  // names the place and the row says what kind of place it is, the same shape
  // as a repo whose row says `Main checkout`. Its row says `No checkout` —
  // there is no repo, so the phrase says what is true here rather than
  // borrowing the words of a repo's own checkout. No `＋` is offered on it: a
  // folder with no `.git` has no worktree to start.
  final folderGroups = <PlaceGroup>[
    for (final path in plainPaths)
      PlaceGroup(
        label: folderNameOf(path),
        rows: [
          PlaceEntry(
            title: 'No checkout',
            path: path,
            kind: PlaceKind.folder,
            status: rollups[path]?.status ?? AgentStatus.idle,
            agentCount: rollups[path]?.count ?? 0,
            rank: rankOf(path),
          ),
        ],
      ),
  ];

  final groups = <PlaceGroup>[...repoGroups, ...singleGroups, ...folderGroups];
  // Which group is alive comes before which was touched last: a supervisor
  // opens this form to work where something is running, and the two rows the
  // form shows must not be spent on folders nobody is in. Then the group whose
  // place the person was in most recently.
  final ordered =
      [
        for (final (i, g) in groups.indexed)
          (
            i,
            g,
            g.rows.fold<int>(0, (m, r) => r.status.rollupRank > m ? r.status.rollupRank : m),
            g.rows.fold<int>(1 << 30, (m, r) => r.rank < m ? r.rank : m),
          ),
      ]..sort((a, b) {
        if (a.$3 != b.$3) return b.$3.compareTo(a.$3);
        return a.$4 != b.$4 ? a.$4.compareTo(b.$4) : a.$1.compareTo(b.$1);
      });
  return [for (final e in ordered) e.$2];
}

PlaceEntry _entryOf(
  String? machineUser,
  Place place,
  Map<String, Workspace> workspaces,
  Map<String, _Rollup> rollups,
  int Function(String path, {String? workspaceId}) rankOf,
) {
  final w = workspaces[place.workspaceId];
  final r = rollups[place.checkoutPath];
  return PlaceEntry(
    title: placeTitle(
      label: w?.label ?? '',
      repoName: place.repoName,
      checkoutName: place.checkoutName,
      isLinked: place.isLinked,
      machineUser: machineUser,
    ),
    path: place.checkoutPath,
    kind: PlaceKind.checkout,
    status: r?.status ?? w?.status ?? AgentStatus.idle,
    agentCount: r?.count ?? 0,
    rank: rankOf(place.checkoutPath, workspaceId: place.workspaceId),
    repoKey: place.repoKey,
    workspaceId: place.workspaceId,
    isLinked: place.isLinked,
  );
}

/// Inside one repo: what needs the person, then the primary checkout, then the
/// linked ones, newest first.
int _insideRepo(PlaceEntry a, PlaceEntry b) {
  if (a.needsYou != b.needsYou) return a.needsYou ? -1 : 1;
  if (a.isLinked != b.isLinked) return a.isLinked ? 1 : -1;
  return a.rank.compareTo(b.rank);
}

/// The longest of [folders] that is [cwd] or a parent of it at a `/` boundary.
String? _plainFolderOf(String cwd, List<String> folders) {
  String? best;
  for (final f in folders) {
    final inside = cwd == f || cwd.startsWith('$f/');
    if (inside && (best == null || f.length > best.length)) best = f;
  }
  return best;
}

class _Rollup {
  AgentStatus status = AgentStatus.unknown;
  int count = 0;

  void add(AgentStatus s) {
    count++;
    // The app's own roll-up: what needs the person, then what finished and
    // awaits a look, then what still runs (`AgentStatus.rollupRank`).
    if (s.rollupRank > status.rollupRank) status = s;
  }
}
