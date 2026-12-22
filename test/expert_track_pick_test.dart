import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/expert_tracks_screen.dart';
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

Future<void> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(theme: EmeraldTheme.light(), home: const ExpertTracksScreen()),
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
      MaterialApp(
        theme: EmeraldTheme.light(),
        home: const ExpertTracksScreen(),
      ),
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
      DisciplineVibe.emerald.theme.colorScheme,
    );

    // They can still choose another.
    await tester.tap(find.text('Not your discipline? Choose another'));
    await settle(tester);
    expect(find.text('Which discipline fits you best?'), findsOneWidget);
    await tester.tap(find.text('TechVerse'));
    await settle(tester);
    expect(find.text('Tracks in TechVerse'), findsOneWidget);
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
}
