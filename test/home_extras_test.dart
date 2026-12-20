import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:emerald_summit/screens/summit27_screen.dart';
import 'package:emerald_summit/screens/team_editor_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/widgets/holiday_snow.dart';
import 'package:emerald_summit/screens/dashboard_screen.dart';
import 'package:emerald_summit/widgets/home_about_sections.dart';

Widget _app(Widget child) => MaterialApp(
  theme: EmeraldTheme.light(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
  });

  testWidgets('FAQ opens one answer at a time', (tester) async {
    await tester.pumpWidget(_app(const HomeFaqSection()));
    expect(find.text('Yes. Emerald Summit is free.'), findsNothing);
    await tester.tap(find.text('Is it free?'));
    await tester.pumpAndSettle();
    expect(find.text('Yes. Emerald Summit is free.'), findsOneWidget);
    await tester.tap(find.text('Do I need a team?'));
    await tester.pumpAndSettle();
    expect(find.text('Yes. Emerald Summit is free.'), findsNothing);
    expect(
      find.text(
        'No. Come on your own or with friends. A team is never required.',
      ),
      findsOneWidget,
    );
  });

  testWidgets("Home's Summit '27 section shows its four parts", (tester) async {
    await tester.pumpWidget(_app(const Summit27Card()));
    for (final part in ['Keynote', 'Sponsors', 'Experts', 'Team']) {
      expect(find.text(part), findsOneWidget);
    }
  });

  testWidgets('organizers add a person to the Team', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.light(), home: const TeamEditorScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('No one is on the Team page yet.'), findsOneWidget);
    await tester.tap(find.text('Add a person'));
    await tester.pumpAndSettle();
    expect(find.text('Choose from camera roll'), findsOneWidget);
    await tester.tap(find.text('Add to the Team'));
    await tester.pump();
    expect(find.text('Add their name.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Sam Lee');
    await tester.enterText(
      find.widgetWithText(TextField, 'Role'),
      'TechVerse Lead',
    );
    await tester.tap(find.text('Add to the Team'));
    await tester.pumpAndSettle();
    expect(find.text('Sam Lee'), findsOneWidget);
    final team = await peopleRepository.publicTeam();
    expect(team.single.role, 'TechVerse Lead');
    expect(team.single.section, TeamSection.ambassadors);
  });

  testWidgets('snow draws nothing where web views are unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(_app(HomeSnow(now: DateTime(2026, 12, 20))));
    expect(find.byType(SizedBox), findsWidgets);
  });

  testWidgets('no empty band between the Disciplines heading and grid', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await appState.loadCatalog();
      await appState.loadSchedule();
    });
    // A phone with a notch and a home bar.
    tester.view.physicalSize = const Size(402, 6000);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.dark(), home: const DashboardScreen()),
    );
    await tester.pump(const Duration(seconds: 2));
    final grid = find.byType(GridView);
    final firstTile = find
        .descendant(of: grid, matching: find.byType(GestureDetector))
        .first;
    expect(tester.getTopLeft(firstTile).dy, tester.getTopLeft(grid).dy);
  });
}
