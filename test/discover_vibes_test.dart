import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/screens/discipline_screen.dart';
import 'package:emerald_summit/screens/discover_screen.dart';
import 'package:emerald_summit/screens/schedule_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/discipline_effects.dart';
import 'package:emerald_summit/widgets/discipline_intros.dart';
import 'package:emerald_summit/widgets/discipline_vibe.dart';
import 'package:emerald_summit/widgets/discipline_worlds.dart';

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
    await appState.loadCatalog();
  });

  Widget host(Widget child) =>
      MaterialApp(theme: EmeraldTheme.light(), home: child);

  testWidgets('every live discipline id has its own personality', (_) async {
    const ids = [
      'techverse',
      'ventureverse',
      'biosphere',
      'novasphere',
      'civicverse',
      'imaginex',
    ];
    final vibes = {for (final id in ids) DisciplineVibe.forKey(id)};
    expect(vibes.length, ids.length);
    expect(vibes.contains(DisciplineVibe.emerald), isFalse);
    expect(DisciplineVibe.forKey('something-new'), DisciplineVibe.emerald);
  });

  testWidgets('Discover lays out the portal cards and finds sessions', (
    tester,
  ) async {
    await tester.pumpWidget(host(const DiscoverScreen()));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
    expect(find.text('TechVerse'), findsWidgets);

    final session = appState.disciplines.first.sessions.first;
    await tester.enterText(find.byType(TextField), session.title);
    await tester.pump();
    expect(find.text(session.title), findsWidgets);

    await tester.enterText(find.byType(TextField), 'zzzz no match');
    await tester.pump();
    expect(find.textContaining('No tracks match'), findsOneWidget);
  });

  // Runs first: an opening plays only once per discipline per run.
  testWidgets('a discipline opening covers the page from the first frame', (
    tester,
  ) async {
    final d = appState.disciplines.firstWhere(
      (d) => worldFor(DisciplineVibe.of(d)) != WorldKind.emerald,
    );
    await tester.pumpWidget(host(DisciplineScreen(discipline: d)));
    await tester.pump(const Duration(milliseconds: 16));
    // The scene is already drawing, over a solid cover that hides the
    // tracks until it clears.
    expect(find.byType(DisciplineIntro), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DisciplineIntro),
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is IntroPainter,
        ),
      ),
      findsOneWidget,
    );
    final cover = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(DisciplineIntro),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(cover.color.a, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(DisciplineIntro), findsNothing);
  });

  testWidgets('discipline cards and badges show 3D worlds, never icons', (
    tester,
  ) async {
    await tester.pumpWidget(host(const DiscoverScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AmbientMotif), findsNothing);
    expect(find.byType(DisciplineWorld), findsWidgets);
    final badges = find.byType(DisciplineBadge);
    expect(badges, findsWidgets);
    expect(
      find.descendant(of: badges, matching: find.byType(Icon)),
      findsNothing,
    );
  });

  testWidgets('each discipline page renders without filters or side border', (
    tester,
  ) async {
    for (final Discipline d in appState.disciplines) {
      await tester.pumpWidget(host(DisciplineScreen(discipline: d)));
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull, reason: d.name);
      expect(find.text('Tracks'), findsOneWidget, reason: d.name);
      expect(find.text('Open seats'), findsNothing, reason: d.name);
      expect(find.text('Afternoon'), findsNothing, reason: d.name);
      expect(find.byType(FlowingBorder), findsNothing, reason: d.name);
      expect(find.byType(AmbientMotif), findsNothing, reason: d.name);
    }
  });

  testWidgets('My Day sums up the day above the sessions', (tester) async {
    final session = appState.disciplines.first.sessions.first;
    await appState.toggle(session);
    await tester.pumpWidget(host(const ScheduleScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('1 track', findRichText: true), findsOneWidget);
    expect(find.text('First up'), findsNothing);
    await appState.toggle(session); // tidy up
  });
}
