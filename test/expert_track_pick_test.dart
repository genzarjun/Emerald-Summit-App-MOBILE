import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/expert_tracks_screen.dart';
import 'package:emerald_summit/theme.dart';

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
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.widgetWithText(CheckboxListTile, track.title),
    );
    await tester.tap(find.widgetWithText(CheckboxListTile, track.title));
    await tester.pump();
    await tester.tap(find.text('Continue to the app'));
    await tester.pumpAndSettle();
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
}
