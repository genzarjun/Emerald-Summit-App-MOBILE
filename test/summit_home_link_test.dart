import 'package:emerald_summit/app_navigation.dart';
import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/screens/discipline_screen.dart';
import 'package:emerald_summit/screens/session_detail_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/summit_home_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Discipline and track pages cover the tab bar; the logo goes straight Home.
void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
    await appState.loadCatalog();
  });
  tearDown(() => rootTab.value = 0);

  Future<BuildContext> explore(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    rootTab.value = kDiscoverTabIndex;
    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.light(),
        home: const Scaffold(body: Text('tabs')),
      ),
    );
    return tester.element(find.text('tabs'));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  for (final size in [const Size(320, 568), const Size(402, 874)]) {
    testWidgets('from a track to Home in one tap at ${size.width}', (
      tester,
    ) async {
      final context = await explore(tester, size);
      final discipline = appState.disciplines.first;
      openDiscipline(context, discipline);
      await settle(tester);
      expect(find.text('Emerald Summit ’27'), findsOneWidget);
      expect(
        tester.getSize(find.byType(SummitHomeLink)).height,
        greaterThanOrEqualTo(44),
      );

      openSession(
        tester.element(find.byType(DisciplineScreen)),
        discipline.sessions.first,
      );
      await settle(tester);
      // The track's bar is full, so it shows just the logo.
      expect(find.text('Emerald Summit ’27'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(SummitHomeLink));
      await settle(tester);
      expect(find.byType(DisciplineScreen), findsNothing);
      expect(find.text('tabs'), findsOneWidget);
      expect(rootTab.value, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
