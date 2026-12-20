import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/sign_in_screen.dart';

class _Auth implements LinkedInSignIn {
  _Auth({required this.supportsLinkedInSignIn});

  @override
  final bool supportsLinkedInSignIn;
  int linkedInStarts = 0;

  @override
  Future<void> signInWithLinkedIn() async => linkedInStarts++;
  @override
  Stream<void> get authStateChanges => const Stream.empty();
  @override
  AuthUser? get currentUser => null;
  @override
  bool get isSignedIn => false;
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

Future<_Auth> _setUp({required bool on}) async {
  await getIt.reset();
  await configureBackend();
  final auth = _Auth(supportsLinkedInSignIn: on);
  getIt
    ..unregister<AuthService>()
    ..registerSingleton<AuthService>(auth);
  appState.pendingSignUpRole = null;
  appState.signInOnlyExisting = false;
  return auth;
}

void main() {
  testWidgets('experts can continue with LinkedIn once it is set up', (
    tester,
  ) async {
    final auth = await _setUp(on: true);
    await tester.pumpWidget(
      const MaterialApp(home: SignInScreen(role: SummitRole.expert)),
    );
    await tester.tap(find.text('Continue with LinkedIn'));
    await tester.pumpAndSettle();
    expect(auth.linkedInStarts, 1);
    // Sign in (not sign up) only reaches finished accounts.
    expect(appState.signInOnlyExisting, isTrue);
  });

  testWidgets('no LinkedIn button for other roles or before set up', (
    tester,
  ) async {
    await _setUp(on: true);
    await tester.pumpWidget(
      const MaterialApp(home: SignInScreen(role: SummitRole.participant)),
    );
    expect(find.text('Continue with LinkedIn'), findsNothing);

    await _setUp(on: false);
    await tester.pumpWidget(
      const MaterialApp(
        home: SignInScreen(key: ValueKey(2), role: SummitRole.expert),
      ),
    );
    expect(find.text('Continue with LinkedIn'), findsNothing);
  });
}
