import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/auth_gate.dart';
import 'package:emerald_summit/screens/auth/onboarding_screen.dart';
import 'package:emerald_summit/screens/auth/pick_tracks_screen.dart';
import 'package:emerald_summit/screens/root_nav.dart';
import 'package:emerald_summit/theme.dart';

/// A signed-in session on the sample backend, so the gate runs its live path.
class _SignedInAuth implements AuthService {
  @override
  Stream<void> get authStateChanges => const Stream.empty();
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'u1', email: 'new@example.com');
  @override
  bool get isSignedIn => true;
  @override
  Future<void> sendEmailOtp(String email, {bool createAccount = true}) async {}
  @override
  Future<void> verifyEmailOtp({
    required String email,
    required String code,
  }) async {}
  @override
  Future<bool> isTestAccount(String email) async => false;
  @override
  Future<void> signInWithTestAccount({
    required String email,
    required String password,
  }) async {}
  @override
  bool get supportsGoogleSignIn => false;
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
}

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
    getIt
      ..unregister<AuthService>()
      ..registerSingleton<AuthService>(_SignedInAuth());
    // A brand-new account: the blank profile row sign-up leaves behind.
    await profileRepository.save(
      UserProfile(
        id: 'u1',
        email: 'new@example.com',
        fullName: '',
        role: SummitRole.participant,
      ),
    );
    appState.profile = null;
  });
  tearDown(() => appState.profile = null);

  testWidgets('finishing onboarding goes to Pick your tracks, then the app', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.light(), home: const AuthGate()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Archie asks one question per screen.
    Future<void> next() async {
      final finish = find.text('Finish');
      await tester.tap(
        finish.evaluate().isEmpty ? find.text('Continue') : finish,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
    }

    await tester.enterText(find.byType(TextField).first, 'Sam Lee');
    await next(); // name
    for (
      var i = 0;
      i < 12 && find.byType(PickTracksScreen).evaluate().isEmpty;
      i++
    ) {
      if (find.text('School').evaluate().isNotEmpty) {
        await tester.tap(find.text('School'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Emerald High School').last);
        await tester.pump(const Duration(milliseconds: 500));
      } else if (find.text('Grade').evaluate().isNotEmpty) {
        await tester.tap(find.text('Grade'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('11th grade').last);
        await tester.pump(const Duration(milliseconds: 500));
      }
      await next();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PickTracksScreen), findsOneWidget);
    expect(find.byType(RootNav), findsNothing);

    await tester.scrollUntilVisible(
      find.text('Skip for now'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Skip for now'));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.byType(RootNav), findsOneWidget);
  });

  testWidgets('changing role from Profile closes back to Profile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    appState.profile = UserProfile(
      id: 'u1',
      email: 'new@example.com',
      fullName: 'Sam Lee',
      role: SummitRole.parentSpectator,
      onboarded: true,
      details: {'school': 'Dublin High School'},
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OnboardingScreen(),
                ),
              ),
              child: const Text('profile'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('profile'));
    await tester.pumpAndSettle();
    // The name on file is kept, not asked again.
    expect(find.text('Full name'), findsNothing);

    await tester.ensureVisible(find.text('Continue'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save role'));
    await tester.tap(find.text('Save role'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.text('profile'), findsOneWidget);
    expect(appState.profile!.fullName, 'Sam Lee');
  });
}
