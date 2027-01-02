// The row that names a place, and that a repo hangs its checkouts off.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:herdr_mobile/data/models/herdr_models.dart' show AgentStatus;
import 'package:herdr_mobile/data/models/places_for_form.dart';
import 'package:herdr_mobile/ui/core/kit.dart';
import 'package:herdr_mobile/ui/features/create/place_list.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'support/shot.dart' show loadAppFonts;

Widget _app(Widget child, {double textScale = 1, double width = 372}) => MaterialApp(
  theme: AppTheme.dark(),
  builder: (context, inner) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
    child: inner!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, child: child),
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
  bool isLinked = true,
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
  isLinked: isLinked,
  closed: closed,
);

void main() {
  // Real fonts: with the test's square placeholder every title is wider than
  // the phone's, and a width assertion would prove nothing.
  setUpAll(loadAppFonts);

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

  testWidgets('on a 320 dp phone at 1.6 the place keeps its own name', (tester) async {
    // A real 320 dp phone, and the form card's inner width on it (320 - 2*16).
    tester.view
      ..physicalSize = const Size(320, 640) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'workspace-lists', agents: 2, status: AgentStatus.blocked),
          onPick: (_) {},
        ),
        width: 288,
        textScale: 1.6,
      ),
    );
    expect(tester.takeException(), isNull, reason: 'no overflow at the largest scale');
    final title = tester.renderObject<RenderParagraph>(find.text('workspace-lists'));
    expect(title.didExceedMaxLines, isFalse, reason: 'the loudest row must still say which place it is');
    // The count yields the room, and stays in the row's one announced sentence.
    expect(find.text('2 agents'), findsNothing);
    expect(tester.getSemantics(find.byType(PlaceRow)).label, contains('2 agents'));
  });

  testWidgets('in a group at 320 dp x1.6 the chosen row still says Main checkout on one line', (tester) async {
    // A repo with one checkout is a group of one, and the group's rail takes
    // 9 dp off the row: with the tick beside it, `Main checkout` wrapped to
    // `Main` over `checkout`, which reads as two places.
    tester.view
      ..physicalSize = const Size(320, 640) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        PlaceGroupView(
          group: PlaceGroup(
            label: 'amba-router',
            repoKey: '/w/herdr-mobile/.git',
            rows: [_entry(title: 'Main checkout', isLinked: false, branch: null, agents: 0)],
            mainCheckout: '/w/herdr-mobile/.herdr/tab-sync',
          ),
          selected: '/w/herdr-mobile/.herdr/tab-sync',
          onPick: (_) {},
        ),
        width: 288,
        textScale: 1.6,
      ),
    );
    expect(tester.takeException(), isNull, reason: 'no overflow at the largest scale');
    final title = tester.renderObject<RenderParagraph>(find.text('Main checkout'));
    expect(title.didExceedMaxLines, isFalse, reason: 'the phrase must not break into two words');
    expect(title.size.height, lessThan(40), reason: 'one line, not two');
    // The tick yields the room, and the row still says it is the chosen one.
    expect(find.byIcon(LucideIcons.check), findsNothing);
    expect(tester.getSemantics(find.byType(PressRow)).label, contains('chosen'));
  });

  testWidgets('a row announces the status, the place, its branch and its count', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(agents: 2, status: AgentStatus.blocked),
          onPick: (_) {},
        ),
      ),
    );
    final label = tester.getSemantics(find.byType(PressRow)).label;
    expect(label, contains('Needs you'), reason: 'needs you is the first fact');
    expect(label, contains('tab-sync'));
    expect(label, contains('feat/tab-sync'), reason: 'the branch is what tells twins apart');
    expect(label, contains('2 agents'));
  });

  testWidgets('a closed row says closed, never idle', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'audit-loop', closed: true),
          onPick: (_) {},
          onOpen: (_) {},
        ),
      ),
    );
    final label = tester.getSemantics(find.byType(PressRow)).label;
    expect(label, contains('Closed'));
    expect(label, isNot(contains('Idle')), reason: 'a closed checkout is not an idle open one');
  });

  testWidgets('an unavailable Open keeps its word, dimmed', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      _app(
        PlaceRow(
          place: _entry(title: 'audit-loop', closed: true),
          onPick: (_) {},
          onOpen: (p) => opened.add(p.path),
          openEnabled: false,
        ),
      ),
    );
    expect(find.text('Open'), findsOneWidget, reason: 'a word that vanishes reads as a row with nothing to offer');
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(opened, isEmpty);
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
