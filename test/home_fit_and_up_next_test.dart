import 'dart:io';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/screens/schedule_screen.dart';
import 'package:emerald_summit/screens/summit27_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/home_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

  testWidgets('Your day times stay on one line', (tester) async {
    // The real font: the test font is far wider than any phone's.
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    await tester.runAsync(() async {
      final loader = FontLoader('Roboto');
      for (final f in ['Regular', 'Medium', 'Bold', 'Black']) {
        final bytes = File('$fonts/Roboto-$f.ttf').readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    });
    _phone(tester);
    final session = appState.allSessions.firstWhere(
      (s) => s.timeLabel.split(' – ').first.length == '10:30 AM'.length,
    );
    await tester.runAsync(() => appState.toggle(session));
    addTearDown(() => appState.toggle(session));
    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.dark(),
        home: const Scaffold(body: SingleChildScrollView(child: YourDayCard())),
      ),
    );
    final time = tester.renderObject<RenderParagraph>(
      find.text(session.timeLabel.split(' – ').first),
    );
    expect(
      time.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(time.size.width),
    );
  });

  testWidgets('My Day counts a track added while it is open', (tester) async {
    final open = appState.allSessions.where(
      (s) => !s.isFull && !s.participationClosed,
    );
    final first = open.first;
    final second = open.firstWhere((s) => !s.overlaps(first));
    await tester.runAsync(() => appState.toggle(first));
    addTearDown(() => appState.toggle(first));
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.dark(), home: const ScheduleScreen()),
    );
    await tester.pump();
    expect(find.textContaining('1 track ', findRichText: true), findsOneWidget);
    await tester.runAsync(() => appState.toggle(second));
    addTearDown(() => appState.toggle(second));
    expect(appState.scheduleEntries, hasLength(2));
    await tester.pump();
    expect(find.textContaining('2 tracks', findRichText: true), findsOneWidget);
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
