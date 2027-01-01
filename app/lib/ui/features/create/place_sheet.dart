import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/models/herdr_models.dart' show AgentStatus;
import '../../../data/models/places_for_form.dart';
import '../../../data/repositories/machine_connection.dart';
import '../../../data/words/error_words.dart' show describeError;
import '../../../data/words/plural.dart';

import 'package:herdr_mobile/ui/core/kit.dart';

import 'place_list.dart';

/// The one `Open in` sheet: every place the machine offers, the same groups and
/// order as the form's two rows, plus the checkouts herdr has closed and a way
/// out for a folder no list knows.
///
/// Reads the branches of every repo once, on a live link, so a repo with a
/// single checkout can name its branch and its closed checkout: the sheet is
/// where the person is choosing deliberately, so one round of
/// `worktree.list` is spent here and nowhere else.
///
/// [groups] is asked for on every build, not handed over once: the rows are
/// painted before that read lands, and a branch line has to appear in place
/// when it does rather than leave a sheet that never catches up.
Future<void> openPlaceSheet(
  BuildContext context, {
  required MachineConnection machine,
  required List<PlaceGroup> Function() groups,
  required String selected,
  required ValueChanged<PlaceEntry> onPick,
  required ValueChanged<String> onNewWorktree,
  required VoidCallback onTypePath,
}) {
  // Read here, outside the route: a sheet route reports no view padding, so the
  // last place was drawn under the gesture bar. The opener still sees it.
  final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
  return showAppSheet<void>(
    context,
    builder: (_) => _PlaceSheet(
      machine: machine,
      groups: groups,
      selected: selected,
      onPick: onPick,
      onNewWorktree: onNewWorktree,
      onTypePath: onTypePath,
      bottomInset: bottomInset,
    ),
  );
}

class _PlaceSheet extends StatefulWidget {
  const _PlaceSheet({
    required this.machine,
    required this.groups,
    required this.selected,
    required this.onPick,
    required this.onNewWorktree,
    required this.onTypePath,
    required this.bottomInset,
  });

  final MachineConnection machine;
  final List<PlaceGroup> Function() groups;
  final String selected;
  final ValueChanged<PlaceEntry> onPick;
  final ValueChanged<String> onNewWorktree;
  final VoidCallback onTypePath;

  /// The gesture bar's height, read before the route opened: a sheet route
  /// reports no view padding, so the last place has to clear it by hand.
  final double bottomInset;

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  final _query = TextEditingController();
  String _q = '';
  String? _error;
  String? _opening;

  @override
  void initState() {
    super.initState();
    widget.machine.addListener(_onMachine);
    if (widget.machine.isLive && !widget.machine.branchesEveryAsked) {
      unawaited(widget.machine.loadBranches(every: true));
    }
  }

  @override
  void dispose() {
    widget.machine.removeListener(_onMachine);
    _query.dispose();
    super.dispose();
  }

  /// Branches and closed checkouts arriving changes the list, not its order.
  void _onMachine() {
    if (mounted) setState(() {});
  }

  /// The places to list: the form's groups, with the checkouts herdr reports
  /// closed appended under the repo that owns them. Nothing is guessed: a
  /// checkout is listed as closed only once herdr said so.
  List<PlaceGroup> _withClosed() => [
    for (final group in widget.groups())
      if (_closedOf(group) case final closed when closed.isNotEmpty)
        PlaceGroup(
          label: group.label,
          repoKey: group.repoKey,
          rows: [...group.rows, ...closed],
          // A repo whose primary checkout is closed has no row to name it:
          // herdr's own list does, and the sheet just read it.
          mainCheckout:
              group.mainCheckout ?? (group.repoKey == null ? null : widget.machine.repoRootOf(group.repoKey!)),
        )
      else
        group,
  ];

  List<PlaceEntry> _closedOf(PlaceGroup group) {
    final machine = widget.machine;
    final keys = <String>{?group.repoKey, for (final row in group.rows) ?row.repoKey};
    final rows = <PlaceEntry>[];
    for (final key in keys) {
      for (final worktree in machine.closedCheckouts(key)) {
        if (group.rows.any((r) => r.path == worktree.path)) continue;
        rows.add(
          PlaceEntry(
            title: worktree.name,
            path: worktree.path,
            kind: PlaceKind.checkout,
            status: AgentStatus.idle,
            agentCount: 0,
            rank: 1 << 30,
            repoKey: key,
            branch: worktree.branch,
            isLinked: worktree.isLinked,
            closed: true,
          ),
        );
      }
    }
    return rows;
  }

  /// The groups that match the search, keeping each group's own count: the
  /// header says how many checkouts a repo has, not how many matched.
  List<PlaceGroup> _visible(List<PlaceGroup> groups) {
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return groups;
    return [
      for (final group in groups)
        if (group.rows.where((r) => _matches(group, r, q)).toList() case final rows when rows.isNotEmpty)
          PlaceGroup(label: group.label, repoKey: group.repoKey, rows: rows, mainCheckout: group.mainCheckout),
    ];
  }

  static bool _matches(PlaceGroup group, PlaceEntry place, String q) =>
      group.label.toLowerCase().contains(q) ||
      place.title.toLowerCase().contains(q) ||
      (place.branch?.toLowerCase().contains(q) ?? false) ||
      place.path.toLowerCase().contains(q);

  void _choose(PlaceEntry place) {
    Haptics.tick();
    Navigator.of(context).pop();
    widget.onPick(place);
  }

  void _newWorktree(String mainCheckout) {
    Haptics.tick();
    Navigator.of(context).pop();
    widget.onNewWorktree(mainCheckout);
  }

  Future<void> _open(PlaceEntry place) async {
    final machine = widget.machine;
    final repoKey = place.repoKey;
    final root = repoKey == null ? null : machine.repoRootOf(repoKey);
    if (root == null) {
      setState(() => _error = 'herdr has not said where that repo lives. Open it from Machines.');
      return;
    }
    Haptics.tick();
    setState(() {
      _error = null;
      _opening = place.path;
    });
    try {
      await machine.api.openWorktree(repoPath: root, path: place.path);
      if (!mounted) return;
      unawaited(
        machine.refresh().timeout(Dwell.refreshTimeout).catchError((Object _) {
          // Events bring the lists up to date when the link returns.
        }),
      );
      Navigator.of(context).pop();
      widget.onPick(place);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _opening = null;
        _error = describeError(e);
      });
    }
  }

  void _typePath() {
    Navigator.of(context).pop();
    widget.onTypePath();
  }

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    final machine = widget.machine;
    final withClosed = _withClosed();
    // The header says how many checkouts a repo has, not how many matched.
    final counts = {for (final g in withClosed) '${g.repoKey}|${g.label}': g.rows.length};
    final groups = _visible(withClosed);
    // The same number the form's `Show all N places` gave: a closed checkout
    // is counted by its repo header (herdr's own count), not by this total.
    final total = withClosed.fold<int>(0, (n, g) => n + g.rows.where((r) => !r.closed).length);
    return SheetScaffold(
      title: 'Open in',
      kind: SheetKind.list,
      scrolls: true,
      bleed: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Opaque, because the list scrolls under it: a header drawn over
          // moving rows leaves their words showing through the padding.
          ColoredBox(
            color: ds.surface,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(bottom: Gap.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(Gap.gutter, 0, Gap.gutter, Gap.sm),
                    child: Text(
                      machine.isLive
                          ? '${machine.profile.label} · ${countOf(total, 'place')}'
                          : '${machine.profile.label} is offline · these places are from the last read',
                      maxLines: 2,
                      style: Type.secondary.copyWith(color: machine.isLive ? ds.textMuted : ds.textSecondary),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(Gap.gutter, 0, Gap.gutter, 0),
                    child: SearchField(
                      controller: _query,
                      hint: 'Search places',
                      onChanged: (v) => setState(() => _q = v),
                    ),
                  ),
                  if (_error case final error?)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(Gap.gutter, Gap.sm, Gap.gutter, 0),
                      child: Text(error, style: Type.secondary.copyWith(color: ds.dangerText)),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              // The sheet reaches the screen's edge, so the last place has to
              // clear the home indicator: a half-height sheet put it over the
              // final row's path and count.
              padding: EdgeInsets.only(bottom: Gap.xl + widget.bottomInset),
              children: [
                if (groups.isEmpty)
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(Gap.gutter, Gap.sm, Gap.gutter, Gap.md),
                    child: Text(
                      'No place matches “${_q.trim()}”',
                      style: Type.secondary.copyWith(color: ds.textSecondary),
                    ),
                  ),
                for (final (i, group) in groups.indexed) ...[
                  if (i > 0) const SizedBox(height: Gap.md),
                  PlaceGroupView(
                    group: group,
                    count: counts['${group.repoKey}|${group.label}'] ?? group.rows.length,
                    inset: Gap.gutter,
                    rail: group.isRepo,
                    selected: widget.selected,
                    onPick: _choose,
                    onNewWorktree: _newWorktree,
                    // The word stays when the action cannot be used (offline, or
                    // an open already on its way): dimmed, never gone.
                    onOpen: _open,
                    openEnabled: machine.isLive && _opening == null,
                  ),
                ],
                const SizedBox(height: Gap.md),
                Hairline(indent: Gap.gutter, endIndent: Gap.gutter),
                PressRow(
                  onTap: _typePath,
                  minHeight: PlaceRow.minHeight,
                  padding: EdgeInsetsDirectional.only(
                    start: Gap.gutter - PressRow.inset,
                    end: Gap.gutter - PressRow.inset,
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.folder, size: IconSize.row, color: ds.textSecondary),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: Text(
                          'Type a path instead',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Type.row.copyWith(color: ds.text),
                        ),
                      ),
                      Icon(LucideIcons.chevronRight, size: IconSize.row, color: ds.textTertiary),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
