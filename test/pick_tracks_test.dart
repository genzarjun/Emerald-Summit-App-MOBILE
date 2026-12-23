import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/pick_tracks_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/discipline_vibe.dart';
import 'package:emerald_summit/widgets/how_the_summit_works.dart';

/// The discipline worlds never stop moving, so pumpAndSettle would time out.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> signIn(Map<String, dynamic> details) async {
  await profileRepository.save(
    UserProfile.fromMap({
      'id': 'u1',
      'email': 'dana@example.com',
      'full_name': 'Dana Expert',
      'role': 'expert',
      'onboarded': true,
      'expert_status': 'approved',
      'details': {'linkedin_visible': 'no', ...details},
    }),
  );
  await appState.loadProfile();
  await appState.loadCatalog();
  await appState.loadSchedule();
}

Future<void> open(WidgetTester tester, {bool dark = false}) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? EmeraldTheme.dark() : EmeraldTheme.light(),
      home: const PickTracksScreen(),
    ),
  );
  await settle(tester);
}

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
  });
  tearDown(() => appState.profile = null);

  testWidgets('picking a track they spectate keeps it on their day', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await profileRepository.save(
        UserProfile.fromMap({
          'id': 'u1',
          'email': 'dana@example.com',
          'full_name': 'Dana Expert',
          'role': 'expert',
          'onboarded': true,
          'expert_status': 'approved',
          'details': {'linkedin_visible': 'no'},
        }),
      );
      await appState.loadProfile();
      await appState.loadCatalog();
      await appState.loadSchedule();
    });
    final track = appState.allSessions.firstWhere(
      (s) => appState.participationOf(s.id) == null,
    );
    await tester.runAsync(
      () => appState.toggle(track, type: ParticipationType.spectator),
    );
    expect(appState.participationOf(track.id), ParticipationType.spectator);

    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.light(), home: const PickTracksScreen()),
    );
    await settle(tester);

    // No area of expertise, so it asks for the discipline first.
    expect(find.text('Which discipline fits you best?'), findsOneWidget);
    await tester.tap(
      find.text(
        appState.disciplines.firstWhere((d) => d.id == track.disciplineId).name,
      ),
    );
    await settle(tester);

    final tile = find.byKey(ValueKey('track-${track.id}'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pump();
    await tester.ensureVisible(find.text('Continue to the app'));
    await tester.tap(find.text('Continue to the app'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    // The saves run on the sample backend's real timers.
    for (
      var i = 0;
      i < 40 && appState.participationOf(track.id) != ParticipationType.expert;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }

    expect(appState.participationOf(track.id), ParticipationType.expert);
  });

  testWidgets('opens in the discipline their area of expertise points to', (
    tester,
  ) async {
    // The demo catalog has TechVerse and BioSphere.
    await tester.runAsync(() => signIn({'expertise': 'Genetics'}));
    await open(tester);
    expect(find.text('Your discipline'), findsOneWidget);
    expect(find.text('Tracks in BioSphere'), findsOneWidget);
    expect(
      find.text('Based on your area of expertise: Genetics'),
      findsOneWidget,
    );

    // New to the Summit: the three steps sit on top.
    expect(find.text('How the Summit works'), findsOneWidget);
    expect(find.text('1. Choose a discipline'), findsOneWidget);
    expect(find.text('2. Choose some tracks'), findsOneWidget);
    expect(find.text('3. Make your own schedule'), findsOneWidget);
    // In a BioSphere screen, the diagram itself stays emerald.
    expect(
      Theme.of(tester.element(find.text('How the Summit works'))).colorScheme,
      DisciplineVibe.emerald.by(Brightness.light).theme.colorScheme,
    );

    // They can still choose another.
    await tester.tap(find.text('Not your discipline? Choose another'));
    await settle(tester);
    expect(find.text('Which discipline fits you best?'), findsOneWidget);
    // The diagram was already shown, so it doesn't come back.
    expect(find.text('How the Summit works'), findsNothing);
    await tester.tap(find.text('TechVerse'));
    await settle(tester);
    expect(find.text('Tracks in TechVerse'), findsOneWidget);
    expect(find.text('How the Summit works'), findsNothing);
  });

  testWidgets('follows the light or dark setting', (tester) async {
    await tester.runAsync(() => signIn({'expertise': 'Genetics'}));
    for (final brightness in Brightness.values) {
      await open(tester, dark: brightness == Brightness.dark);
      for (final text in ['How the Summit works', 'Tracks in BioSphere']) {
        final context = tester.element(find.text(text));
        expect(Theme.of(context).brightness, brightness, reason: text);
      }
    }
  });

  test('daytime text reads on its background in every discipline', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
      return x > y ? x / y : y / x;
    }

    for (final dark in [
      DisciplineVibe.techVerse,
      DisciplineVibe.ventureVerse,
      DisciplineVibe.bioSphere,
      DisciplineVibe.novaSphere,
      DisciplineVibe.civicVerse,
      DisciplineVibe.imagineX,
      DisciplineVibe.emerald,
    ]) {
      final v = dark.by(Brightness.light);
      expect(v.brightness, Brightness.light);
      for (final (text, under) in [
        (v.text, v.background),
        (v.textDim, v.background),
        (v.textDim, v.page),
        (v.accent, v.page),
        (v.accent, v.card),
        (v.onAccent, v.accent),
      ]) {
        expect(contrast(text, under), greaterThan(4.5), reason: '$v $text');
      }
    }
  });

  testWidgets('asks when the answers fit more than one discipline', (
    tester,
  ) async {
    await tester.runAsync(
      () => signIn({'expertise': 'Bioengineering', 'title': 'Lab lead'}),
    );
    await open(tester);
    expect(find.text('Which discipline fits you best?'), findsOneWidget);
    expect(find.text('Fits your profile'), findsNWidgets(2));
  });

  testWidgets('a discipline missing from the catalog is never guessed', (
    tester,
  ) async {
    // Music is ImagineX, which the demo catalog does not have.
    await tester.runAsync(() => signIn({'expertise': 'Music'}));
    await open(tester);
    expect(find.text('Which discipline fits you best?'), findsOneWidget);
    expect(find.text('How the Summit works'), findsOneWidget);
    expect(find.text('Fits your profile'), findsNothing);

    // Shown on the choice, so not again on the tracks.
    await tester.ensureVisible(find.text('TechVerse'));
    await tester.tap(find.text('TechVerse'));
    await settle(tester);
    expect(find.text('Tracks in TechVerse'), findsOneWidget);
    expect(find.text('How the Summit works'), findsNothing);
  });

  testWidgets('How the Summit works fits a small phone with large text', (
    tester,
  ) async {
    await tester.runAsync(() => signIn({'expertise': 'Genetics'}));
    tester.view.physicalSize = const Size(320, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.light(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 3000),
            textScaler: TextScaler.linear(1.6),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: HowTheSummitWorks(
                disciplines: appState.disciplines,
                current: 1,
                role: SummitRole.participant,
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('3. Make your own schedule'), findsOneWidget);
  });

  group('everyone but experts', () {
    Future<void> signInAs(String role, {String grade = '11'}) async {
      await profileRepository.save(
        UserProfile.fromMap({
          'id': 'u1',
          'email': 'maya@example.com',
          'full_name': 'Maya Chen',
          'role': role,
          'onboarded': true,
          'details': {'school': 'Emerald High School', 'grade': grade},
        }),
      );
      await appState.loadProfile();
      await appState.loadCatalog();
      await appState.loadSchedule();
      for (final id in [
        for (final e in appState.scheduleEntries) e.session.id,
      ]) {
        final s = appState.allSessions.firstWhere((s) => s.id == id);
        if (appState.isRegistered(id)) await appState.toggle(s);
      }
      appState.trackPickPending = true;
    }

    Session free() => appState.allSessions.firstWhere(
      (s) => !s.isFull && s.registrationAsksAnything && s.teamsAllowed,
    );

    Future<void> pickOne(WidgetTester tester, Session s) async {
      await tester.tap(find.text(s.disciplineName).first);
      await settle(tester);
      final tile = find.byKey(ValueKey('track-${s.id}'));
      await tester.ensureVisible(tile);
      await tester.tap(find.text(s.title).first);
      await settle(tester);
    }

    Future<void> waitFor(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 80 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
    }

    for (final role in [SummitRole.participant, SummitRole.volunteer]) {
      testWidgets('a ${role.id} starts on Participate and answers the '
          'project question', (tester) async {
        await tester.runAsync(() => signInAs(role.id));
        await open(tester);
        expect(find.text('Which discipline interests you most?'), findsOne);
        expect(
          find.textContaining(
            'Participate: Take part in the activity, present your project, '
            'and engage.',
          ),
          findsOne,
        );
        expect(find.textContaining('Spectate: Watch'), findsOne);
        final track = free();
        await pickOne(tester, track);
        expect(find.text('Participate'), findsOne);

        await tester.ensureVisible(find.text('Continue'));
        await tester.tap(find.text('Continue'));
        await settle(tester);
        await tester.tap(find.text('Solo'));
        await settle(tester);
        await tester.enterText(find.byType(TextField).first, 'Rain Garden');
        for (final f in find.byType(TextField).evaluate().skip(1).toList()) {
          await tester.enterText(find.byWidget(f.widget), 'Yes');
        }
        await tester.tap(find.text('Confirm & add'));
        await settle(tester);
        await waitFor(tester, () => !appState.trackPickPending);
        expect(
          appState.participationOf(track.id),
          ParticipationType.participant,
        );
        expect(appState.trackPickPending, isFalse);
      });
    }

    testWidgets('switching to Spectate asks nothing', (tester) async {
      await tester.runAsync(() => signInAs('participant'));
      await open(tester);
      final track = free();
      await pickOne(tester, track);
      await tester.tap(find.text('Spectate'));
      await settle(tester);
      await tester.ensureVisible(find.text('Continue to the app'));
      await tester.tap(find.text('Continue to the app'));
      await waitFor(tester, () => !appState.trackPickPending);
      expect(appState.participationOf(track.id), ParticipationType.spectator);
    });

    testWidgets('with no project yet, they can spectate from the questions', (
      tester,
    ) async {
      await tester.runAsync(() => signInAs('participant'));
      await open(tester);
      final track = free();
      await pickOne(tester, track);
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await settle(tester);
      await tester.tap(find.text('Spectate instead'));
      await settle(tester);
      await waitFor(tester, () => !appState.trackPickPending);
      expect(appState.participationOf(track.id), ParticipationType.spectator);
    });

    testWidgets('spectators have no switch and always spectate', (
      tester,
    ) async {
      await tester.runAsync(() => signInAs(SummitRole.parentSpectator.id));
      await open(tester);
      expect(find.textContaining('Participate: '), findsNothing);
      final track = free();
      await pickOne(tester, track);
      expect(find.text('Participate'), findsNothing);
      await tester.ensureVisible(find.text('Continue to the app'));
      await tester.tap(find.text('Continue to the app'));
      await waitFor(tester, () => !appState.trackPickPending);
      expect(appState.participationOf(track.id), ParticipationType.spectator);
    });

    testWidgets(
      'an 8th grader spectates where they cannot participate, with no switch',
      (tester) async {
        await tester.runAsync(() => signInAs('participant', grade: '8'));
        await open(tester);
        await pickOne(tester, free());
        expect(find.text("You'll spectate this track."), findsOne);
        expect(find.text('Participate'), findsNothing);
        expect(find.textContaining('8th grade'), findsNothing);
        expect(find.text('Continue to the app'), findsOne);
      },
    );

    testWidgets('the switch fits a small phone with large text', (
      tester,
    ) async {
      await tester.runAsync(() => signInAs('participant'));
      tester.view.physicalSize = const Size(320, 6000);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: EmeraldTheme.light(),
          home: const PickTracksScreen(),
        ),
      );
      await settle(tester);
      await pickOne(tester, free());
      expect(tester.takeException(), isNull);
    });

    testWidgets('Details opens the description and picks nothing', (
      tester,
    ) async {
      await tester.runAsync(() => signInAs('participant'));
      await open(tester);
      final s = free();
      await tester.tap(find.text(s.disciplineName).first);
      await settle(tester);
      final tile = find.byKey(ValueKey('track-${s.id}'));
      final details = find.descendant(of: tile, matching: find.text('Details'));
      final about = find.descendant(
        of: tile,
        matching: find.text(s.description.trim()),
      );
      expect(about, findsNothing);
      await tester.ensureVisible(details);
      await tester.tap(details);
      await settle(tester);
      expect(about, findsOneWidget);
      expect(find.text('None picked yet'), findsOneWidget);
      expect(find.bySemanticsLabel('Details for ${s.title}'), findsOneWidget);

      // Opening another track's closes this one.
      final other = appState.allSessions.firstWhere(
        (o) =>
            o.id != s.id &&
            o.disciplineId == s.disciplineId &&
            o.description.trim().isNotEmpty,
      );
      final otherDetails = find.descendant(
        of: find.byKey(ValueKey('track-${other.id}')),
        matching: find.text('Details'),
      );
      await tester.ensureVisible(otherDetails);
      await tester.tap(otherDetails);
      await settle(tester);
      expect(find.text(other.description.trim()), findsOneWidget);
      expect(about, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
