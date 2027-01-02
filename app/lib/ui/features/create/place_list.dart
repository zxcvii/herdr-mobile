import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../data/models/herdr_models.dart' show AgentStatus;
import '../../../data/models/places_for_form.dart';
import '../../../data/words/plural.dart';

import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/support/tap_guard.dart' show SettleGate;

/// One place as a row: a checkout of a repo, or a folder on its own.
///
/// The title is the folder (or `Main checkout`), the branch under it only where
/// it decides which place this is, and the label's shape carries what runs
/// there: a row that needs the person is the loud one, everything else is quiet.
class PlaceRow extends StatelessWidget {
  const PlaceRow({
    super.key,
    required this.place,
    required this.onPick,
    this.selected = false,
    this.onOpen,
    this.inset = formInset,
    this.deaf = false,
    this.openEnabled = true,
  });

  final PlaceEntry place;

  /// The row's own tap: fills the folder with [PlaceEntry.path]. A closed
  /// checkout has none (its [onOpen] is the only action).
  final ValueChanged<PlaceEntry> onPick;

  /// Whether this is the place the folder already names.
  final bool selected;

  /// Opens a checkout herdr has closed, then fills the folder.
  final ValueChanged<PlaceEntry>? onOpen;

  /// Where the row's text starts: 16 inside a form card, `Gap.gutter` in a
  /// sheet whose rows run edge to edge.
  final double inset;

  /// Its place in the list changed a moment ago: the row takes no tap until
  /// [Dwell.tapGuard] passes, so a finger aimed at the row that was here does
  /// not land on the one that moved up (`herdr-design`, nothing moves under
  /// the thumb and takes a tap).
  final bool deaf;

  /// Whether the `Open` of a closed checkout may be used now (offline and a
  /// running open say no): the word stays, dimmed, so the row never reads as
  /// one with nothing to offer.
  final bool openEnabled;

  /// A form card's inner inset: the fields above say where their text starts,
  /// so a row does not start anywhere else.
  static const formInset = Gap.lg;

  /// A row is never shorter than this, one line or two.
  static const minHeight = 56.0;

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    final closed = place.closed;
    final count = place.countLabel;
    // At the worst width and scale (320 dp, 1.6) the trailing marks are what
    // would push the place's own name off the row: the count yields first, and
    // so does the tick — the wash still says which row is chosen (`Main
    // checkout` wrapped to two lines with the tick beside it, and a row that
    // reads `Main` over `checkout` is worse than a row whose mark is only its
    // wash). Both stay in the row's one announced sentence.
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final big = MediaQuery.textScalerOf(context).scale(Type.row.fontSize!) > Type.row.fontSize! * 1.3;
    final yields = narrow && big;
    final showCount = count.isNotEmpty && !yields;
    final showTick = selected && !closed && !yields;
    final trailing = <Widget>[
      if (count.isNotEmpty && !showCount) Semantics(label: count, child: const SizedBox.shrink()),
      if (showCount)
        Text(
          count,
          style: Type.label.copyWith(color: place.needsYou ? ds.blockedText : ds.textMuted, fontFeatures: Type.tabular),
        ),
      if (closed) Text('closed', style: Type.label.copyWith(color: ds.textMuted)),
      if (closed && onOpen != null)
        // The guard takes no tap, but a word that vanishes and comes back is
        // chrome flicker: it stays, dimmed, and answers again after the guard.
        TextAction(
          label: 'Open',
          semanticLabel: 'Open ${place.title}',
          enabled: openEnabled && !deaf,
          onTap: () => onOpen!(place),
        ),
      if (selected && !closed && !showTick) Semantics(label: 'chosen', child: const SizedBox.shrink()),
      if (showTick) Icon(LucideIcons.check, size: IconSize.row, color: ds.accentText),
    ];
    // A checkout herdr closed is dimmed in its shape and stepped down in its
    // words, never faded as a whole row (its words still have to be read).
    return ListRow(
      title: place.title,
      leading: closed
          ? Semantics(
              label: 'Closed',
              excludeSemantics: true,
              child: StatusGlyph(status: AgentStatus.idle, size: IconSize.lead, dim: true),
            )
          : StatusGlyph(status: place.status, size: IconSize.lead),
      subtitle: place.secondLine,
      subtitleStyle: Mono.small,
      subtitleColor: ds.textMuted,
      trailing: trailing.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: spaced(trailing)),
      horizontalInset: inset,
      selected: selected && !closed,
      // Deaf rows are stepped down as well as inert: the app's other guards dim
      // what cannot be answered, and a row that stops answering silently reads
      // as a broken row.
      dim: closed || deaf,
      onTap: (closed || deaf) ? null : () => onPick(place),
      padding: const EdgeInsets.symmetric(vertical: Gap.md),
    );
  }
}

/// The trailing parts of a row, [Gap.sm] apart: a count, a word, a tick are
/// three facts and must not run into one another.
List<Widget> spaced(List<Widget> parts) => [
  for (final (i, w) in parts.indexed) ...[if (i > 0) const SizedBox(width: Gap.sm), w],
];

/// The header over a run of places: a repo's — or a folder's — name once, its
/// count where there is one to give, then either
/// a `＋` (into a card, where a word would compete with the form) or the word
/// `New worktree` (in the sheet, where the person is choosing deliberately).
///
/// A compact sibling of [SectionLabel]: same type tokens, but its padding fits
/// a form card's 16 dp inset instead of a screen's gutter.
class PlaceGroupHeader extends StatelessWidget {
  const PlaceGroupHeader({
    super.key,
    required this.label,
    required this.count,
    this.inset = PlaceRow.formInset,
    this.trailing,
  });

  final String label;

  /// How many checkouts the repo has. Null for a place with none to count (a
  /// folder no repo owns): a `· 1` over a single row says nothing, and `· 0`
  /// would be a count of something that does not exist.
  final int? count;

  final double inset;

  /// A repo's `＋` or `New worktree`; null for a section's header.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: inset, end: inset, top: Gap.sm, bottom: Gap.hair),
        child: Row(
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Type.labelStrong.copyWith(color: ds.textSecondary),
              ),
            ),
            if (count case final n?) ...[
              const SizedBox(width: Gap.sm),
              Text(
                '· $n',
                style: Type.label.copyWith(color: ds.textMuted, fontFeatures: Type.tabular),
              ),
            ],
            if (trailing case final t?) ...[const SizedBox(width: Gap.sm), t],
          ],
        ),
      ),
    );
  }
}

/// A group of places: its header, then its rows behind one hairline rail so a
/// repo reads as one thing without a card. A folder no repo owns is a group of
/// one with [rail] false and no `＋`: it has nothing hanging off it.
class PlaceGroupView extends StatelessWidget {
  const PlaceGroupView({
    super.key,
    required this.group,
    required this.onPick,
    required this.selected,
    this.onOpen,
    this.onNewWorktree,
    this.inset = PlaceRow.formInset,
    this.rail = true,
    this.count,
    this.deafPaths = const {},
    this.openEnabled = true,
  });

  final PlaceGroup group;
  final ValueChanged<PlaceEntry> onPick;
  final String selected;

  /// How many places the repo has, when the rows shown are a search's subset:
  /// a header says what the repo holds, not what matched.
  final int? count;

  /// The paths that changed place a moment ago: only those take no tap, so a
  /// reorder the person cannot even see never deadens the rows on screen.
  final Set<String> deafPaths;

  /// Whether a closed checkout's `Open` may be used (offline and a running
  /// open say no): the word stays, dimmed.
  final bool openEnabled;

  /// Opens a closed checkout of this group.
  final ValueChanged<PlaceEntry>? onOpen;

  /// Prefills the form with a new worktree of this group's repo, from the
  /// repo's own main checkout (a path, never a row that a filter left in front).
  final ValueChanged<String>? onNewWorktree;

  final double inset;

  /// A repo's checkouts hang off a rail; a section's rows line up with it.
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    final rows = <Widget>[
      for (final (i, place) in group.rows.indexed) ...[
        if (i > 0) Hairline(indent: inset + 32 + Gap.md, endIndent: inset),
        PlaceRow(
          place: place,
          selected: place.path == selected && !place.closed,
          onPick: onPick,
          onOpen: onOpen,
          inset: inset,
          deaf: deafPaths.contains(place.path),
          openEnabled: openEnabled,
        ),
      ],
    ];
    final newWorktree = onNewWorktree;
    // The repo's own main checkout, not whatever row a search or the cap left
    // in front of the person: `worktree.create` starts from the repo.
    final primary = group.mainCheckout;
    final header = PlaceGroupHeader(
      label: group.label,
      // A folder no repo owns has no checkouts to count; herdr closed none of
      // its one row either.
      count: group.isRepo ? (count ?? group.rows.length) : null,
      inset: inset,
      trailing: group.isRepo && newWorktree != null && primary != null
          // One control on both surfaces: the word `New worktree` took 141 dp
          // of a 320 dp x1.6 sheet header and cut the repo's own name.
          ? CircleButton(
              icon: LucideIcons.plus,
              tooltip: 'New worktree in ${group.label}',
              filled: false,
              size: CircleButton.compact,
              onPressed: () => newWorktree(primary),
            )
          : null,
    );
    if (!rail) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [header, ...rows]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // One layer per group, stretched to the rows it ties together.
              // design-lint: allow(raw-size) a hairline rail, 1 dp, like the terminal's outline
              SizedBox(width: 1, child: ColoredBox(color: ds.hairline)),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The place list inside the form: two rows, then `Show all N places`.
///
/// Capped because the form's height is the scarcest thing it has (the Start bar
/// owns the bottom), and the sheet is the same list with room to breathe.
class PlaceList extends StatefulWidget {
  const PlaceList({
    super.key,
    required this.groups,
    required this.selected,
    required this.onPick,
    required this.onShowAll,
    this.onOpen,
    this.onNewWorktree,
    this.staleLine,
    this.limit = 2,
  });

  /// Said once over the rows when the machine is not live: these places are
  /// the last read, not the truth now. Nothing spins and nothing is retried.
  final String? staleLine;

  final List<PlaceGroup> groups;
  final String selected;
  final ValueChanged<PlaceEntry> onPick;
  final VoidCallback onShowAll;
  final ValueChanged<PlaceEntry>? onOpen;
  final ValueChanged<String>? onNewWorktree;
  final int limit;

  /// The places in the order the groups give them.
  static List<PlaceEntry> placesOf(List<PlaceGroup> groups) => [for (final g in groups) ...g.rows];

  @override
  State<PlaceList> createState() => _PlaceListState();
}

class _PlaceListState extends State<PlaceList> {
  final Map<String, int> _order = {};
  final SettleGate _gate = SettleGate();
  Set<String> _moved = const {};

  @override
  void initState() {
    super.initState();
    _gate.addListener(_onGate);
    _note(widget.groups);
  }

  void _onGate() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(PlaceList old) {
    super.didUpdateWidget(old);
    _note(widget.groups);
  }

  /// A row that changed place is deaf for [Dwell.tapGuard]: the machine
  /// reorders this list on every event, and a finger aimed at the row that
  /// was here must not land on the one that moved up.
  void _note(List<PlaceGroup> groups) {
    final next = {for (final (i, p) in PlaceList.placesOf(groups).indexed) p.path: i};
    final moved = {
      for (final e in next.entries)
        if (_order[e.key] != null && _order[e.key] != e.value) e.key,
    };
    _order
      ..clear()
      ..addAll(next);
    if (moved.isEmpty) return;
    _moved = moved;
    _gate.arm();
  }

  @override
  void dispose() {
    _gate.dispose();
    super.dispose();
  }

  Set<String> get _deafPaths => _gate.closed ? _moved : const {};

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    final all = PlaceList.placesOf(widget.groups);
    if (all.isEmpty) return const SizedBox.shrink();
    // The groups that contribute a row, with only the rows that fit.
    var left = widget.limit;
    final shown = <(PlaceGroup, List<PlaceEntry>)>[];
    for (final g in widget.groups) {
      if (left <= 0) break;
      final rows = g.rows.take(left).toList();
      if (rows.isEmpty) continue;
      shown.add((g, rows));
      left -= rows.length;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(bottom: Gap.hair),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  'Open on this machine',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Type.label.copyWith(color: ds.textSecondary),
                ),
              ),

              // No count here: capped, `Show all N places` says it; uncapped,
              // there are one or two rows to count. Beside the label it
              // squeezed `Open on this machine` at 320 dp x1.6.
            ],
          ),
        ),
        if (widget.staleLine case final line?)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: Gap.xs),
            child: Text(line, style: Type.caption.copyWith(color: ds.textSecondary)),
          ),
        for (final (i, (group, rows)) in shown.indexed) ...[
          if (i > 0) const SizedBox(height: Gap.sm),
          PlaceGroupView(
            group: PlaceGroup(label: group.label, repoKey: group.repoKey, rows: rows, mainCheckout: group.mainCheckout),
            // The header says how many checkouts the repo has, not how many of
            // them the cap had room for.
            count: group.rows.length,
            onPick: widget.onPick,
            selected: widget.selected,
            onOpen: widget.onOpen,
            onNewWorktree: widget.onNewWorktree,
            rail: group.isRepo,
            deafPaths: _deafPaths,
            openEnabled: widget.onOpen != null,
          ),
        ],
        if (all.length > widget.limit) PlaceShowAllRow(count: all.length, onTap: widget.onShowAll),
      ],
    );
  }
}

/// `Show all 10 places ›`: the row that opens the sheet.
class PlaceShowAllRow extends StatelessWidget {
  const PlaceShowAllRow({super.key, required this.count, required this.onTap, this.inset = PlaceRow.formInset});

  final int count;
  final VoidCallback onTap;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final ds = context.ds;
    return PressRow(
      onTap: onTap,
      minHeight: kMinTap,
      padding: EdgeInsetsDirectional.only(start: inset - PressRow.inset, end: inset - PressRow.inset),
      semanticLabel: 'Show all ${countOf(count, 'place')}',
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Show all ${countOf(count, 'place')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Type.labelStrong.copyWith(color: ds.textSecondary),
            ),
          ),
          Icon(LucideIcons.chevronRight, size: IconSize.row, color: ds.textTertiary),
        ],
      ),
    );
  }
}
