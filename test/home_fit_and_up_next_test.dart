import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/screens/summit27_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/home_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// A narrow phone with large text, like a Galaxy S10e at a bigger font size.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 2000);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
    await appState.loadCatalog();
    await appState.loadSchedule();
  });

  test('Up next shows from the day before the Summit', () {
    appState.summitStatus = SummitStatus(date: DateTime(2027, 1, 23));
    expect(upNextShownOn(DateTime(2027, 1, 21, 23, 59)), isFalse);
    expect(upNextShownOn(DateTime(2027, 1, 22)), isTrue);
    expect(upNextShownOn(DateTime(2027, 1, 23, 10)), isTrue);
    appState.summitStatus = SummitStatus.unknown;
    expect(upNextShownOn(DateTime(2027, 1, 22)), isFalse);
  });

  testWidgets('Your day heading gets all the room the button leaves', (
    tester,
  ) async {
    // The test font draws every letter as a wide block, so this width only
    // fits the heading if it gets all the spare room. Before, it split that
    // room with an empty spacer and was cut to "Your d...".
    tester.view.physicalSize = const Size(500, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = appState.disciplines.first.sessions.first;
    await tester.runAsync(() => appState.toggle(session));
    addTearDown(() => appState.toggle(session));
    expect(appState.scheduleEntries, isNotEmpty);
    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.dark(),
        home: const Scaffold(body: SingleChildScrollView(child: YourDayCard())),
      ),
    );
    final heading = tester.renderObject<RenderParagraph>(find.text('Your day'));
    expect(heading.didExceedMaxLines, isFalse);
    // Before the day before the Summit nothing is marked Up next.
    expect(find.text('Up next'), findsNothing);
  });

  testWidgets("Summit '27 tab labels stay on one line", (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.dark(), home: const Summit27Screen()),
    );
    await tester.pump(const Duration(seconds: 1));
    for (final label in ['Keynote', 'Sponsors', 'Experts', 'Team']) {
      final p = tester.renderObject<RenderParagraph>(find.text(label));
      final line = p.getFullHeightForCaret(const TextPosition(offset: 0));
      expect(p.size.height, lessThan(line * 1.5), reason: label);
    }
  });
}
