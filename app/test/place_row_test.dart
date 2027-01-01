// The row that names a place, and that a repo hangs its checkouts off.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/herdr_models.dart' show AgentStatus;
import 'package:herdr_mobile/data/models/places_for_form.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/features/create/place_list.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
  theme: AppTheme.dark(),
  builder: (context, inner) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
    child: inner!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 372, child: child),
    ),
  ),
);

PlaceEntry _entry({
  String title = 'tab-sync',
  String path = '/w/herdr-mobile/.herdr/tab-sync',
  String? branch = 'feat/tab-sync',
  AgentStatus status = AgentStatus.working,
  int agents = 1,
  bool closed = false,
}) => PlaceEntry(
  title: title,
  path: path,
  kind: PlaceKind.checkout,
  status: status,
  agentCount: agents,
  rank: 0,
  repoKey: '/w/herdr-mobile/.git',
  workspaceId: 'w2',
  branch: branch,
  isLinked: true,
  closed: closed,
);

void main() {
  testWidgets('a row with one line still meets the 56 dp target', (tester) async {
    await tester.pumpWidget(_app(PlaceRow(place: _entry(branch: null, agents: 0), onPick: (_) {})));
    expect(tester.getSize(find.byType(PlaceRow)).height, greaterThanOrEqualTo(PlaceRow.minHeight));
  });

  testWidgets('the chosen place carries a tick and the others do not', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'workspace-lists'),
          onPick: (_) {},
          selected: true,
        ),
      ),
    );
    expect(find.byIcon(LucideIcons.check), findsOneWidget);

    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'workspace-lists'),
          onPick: (_) {},
        ),
      ),
    );
    expect(find.byIcon(LucideIcons.check), findsNothing);
  });

  testWidgets('a checkout herdr closed takes no tap and offers Open instead', (tester) async {
    final picked = <String>[];
    final opened = <String>[];
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'audit-loop', closed: true),
          onPick: (p) => picked.add(p.path),
          onOpen: (p) => opened.add(p.path),
        ),
      ),
    );

    expect(find.text('closed'), findsOneWidget);
    await tester.tap(find.text('audit-loop'));
    await tester.pump();
    expect(picked, isEmpty, reason: 'a closed checkout is not chosen, it is opened');

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(opened, ['/w/herdr-mobile/.herdr/tab-sync']);
  });

  testWidgets('a count that needs the person is in its own colour', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(agents: 2, status: AgentStatus.blocked),
          onPick: (_) {},
        ),
      ),
    );
    final count = tester.widget<Text>(find.text('2 agents'));
    final ds = AppTheme.dark().extension<Ds>()!;
    expect(count.style?.color, ds.blockedText);
  });

  testWidgets('a quiet count is muted, not loud', (tester) async {
    await tester.pumpWidget(_app(PlaceRow(place: _entry(agents: 1), onPick: (_) {})));
    final count = tester.widget<Text>(find.text('1 agent'));
    final ds = AppTheme.dark().extension<Ds>()!;
    expect(count.style?.color, ds.textMuted);
  });

  testWidgets('at 1.6 text scale a long title wraps and the count stays whole', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'workspace-list-rail-and-the-long-name-of-it', agents: 2, status: AgentStatus.blocked),
          onPick: (_) {},
        ),
        textScale: 1.6,
      ),
    );
    expect(tester.takeException(), isNull, reason: 'no overflow at the largest scale');
    expect(find.text('2 agents'), findsOneWidget);
  });

  test('a custom horizontal inset moves the text, not the divider indent', () {
    // The form's card inset is 16 and the screen's is 20: the text follows the
    // row, the divider a caller draws stays on the screen's grid.
    expect(ListRow.textIndent(), Gap.gutter + 32 + Gap.md);
    expect(const ListRow(title: 'x', horizontalInset: 16, leading: SizedBox()).horizontalInset, 16);
  });

  testWidgets('a row in a card starts where the fields above it do', (tester) async {
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            PlaceRow(place: _entry(), onPick: (_) {}),
            ListRow(title: 'default inset row', onTap: () {}),
          ],
        ),
      ),
    );
    final inCard = tester.getTopLeft(find.text('tab-sync')).dx;
    final onScreen = tester.getTopLeft(find.text('default inset row')).dx;
    // A place's title follows its 32 dp status glyph; a row without a leading
    // slot starts on the inset itself.
    expect(inCard, Gap.lg + 32 + Gap.md);
    expect(onScreen, Gap.gutter);
  });
}
