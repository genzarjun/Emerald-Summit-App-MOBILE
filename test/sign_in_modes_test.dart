import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/sign_in_screen.dart';
import 'package:emerald_summit/screens/auth/welcome_screen.dart';

/// Signed out. Records every code request.
class _Auth implements AuthService {
  final requests = <String>[];

  @override
  Stream<void> get authStateChanges => const Stream.empty();
  @override
  AuthUser? get currentUser => null;
  @override
  bool get isSignedIn => false;
  @override
  Future<void> sendEmailOtp(String email) async => requests.add(email);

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

/// [_Auth] with Google sign-in on.
class _GoogleAuth extends _Auth {
  @override
  bool get supportsGoogleSignIn => true;
}

Future<_Auth> _setUp({bool google = false}) async {
  await getIt.reset();
  await configureBackend();
  final auth = google ? _GoogleAuth() : _Auth();
  getIt
    ..unregister<AuthService>()
    ..registerSingleton<AuthService>(auth);
  appState.pendingSignUpRole = null;
  return auth;
}

Future<void> _sendCode(WidgetTester tester, String email) async {
  await tester.enterText(find.byType(TextField), email);
  await tester.tap(find.text('Email me a code'));
  await tester.pumpAndSettle();
}

void main() {
  for (final signUp in [false, true]) {
    testWidgets('${signUp ? 'sign up' : 'sign in'} sends a new email a code '
        'and remembers the role', (tester) async {
      final auth = await _setUp();
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(
            role: SummitRole.parentSpectator,
            signUp: signUp,
            emailCode: true,
          ),
        ),
      );
      expect(
        find.text(signUp ? 'Sign up as Spectator' : 'Sign in as Spectator'),
        findsOneWidget,
      );
      await _sendCode(tester, 'new@example.com');
      expect(auth.requests, ['new@example.com']);
      expect(appState.pendingSignUpRole, SummitRole.parentSpectator);
      expect(
        find.text('Enter the code we emailed to new@example.com.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('role screens can hide the email code', (tester) async {
    await _setUp(google: true);
    await tester.pumpWidget(
      const MaterialApp(
        home: SignInScreen(role: SummitRole.participant, emailCode: false),
      ),
    );
    expect(find.text('Email me a code'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(
      find.text('Continue with Google, using the email on your account.'),
      findsOneWidget,
    );

    // Organizer sign in keeps it: test accounts sign in through that box.
    await tester.pumpWidget(
      const MaterialApp(
        home: SignInScreen(
          key: ValueKey(2),
          role: SummitRole.admin,
          emailCode: false,
        ),
      ),
    );
    expect(find.text('Email me a code'), findsOneWidget);

    // Switched on (the default), role screens show it too.
    await tester.pumpWidget(
      const MaterialApp(
        home: SignInScreen(key: ValueKey(3), role: SummitRole.participant),
      ),
    );
    expect(find.text('Email me a code'), findsOneWidget);
  });

  testWidgets('sign in and sign up link to each other', (tester) async {
    await _setUp();
    await tester.pumpWidget(
      const MaterialApp(
        home: SignInScreen(role: SummitRole.expert, emailCode: true),
      ),
    );
    expect(find.text('New to the Summit?'), findsOneWidget);
    await tester.ensureVisible(find.text('Sign up'));
    await tester.tap(find.text('Sign up'));
    await tester.pumpAndSettle();
    expect(find.text('Sign up as Expert'), findsOneWidget);
    expect(find.text('Already have an account?'), findsOneWidget);
  });

  testWidgets('the role list opens sign in for a role and goes back', (
    tester,
  ) async {
    await _setUp();
    await tester.pumpWidget(const MaterialApp(home: WelcomeScreen()));
    expect(find.text('How are you joining the Summit?'), findsOneWidget);
    expect(find.text('ATTENDING THE SUMMIT'), findsOneWidget);
    expect(find.text('HELPING RUN THE SUMMIT'), findsOneWidget);
    expect(find.text('Admin'), findsNothing);

    final volunteerSignIn = find.bySemanticsLabel('Sign in as Volunteer');
    await tester.ensureVisible(volunteerSignIn);
    await tester.tap(volunteerSignIn);
    await tester.pumpAndSettle();
    expect(find.text('Sign in as Volunteer'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Organizer sign in'));
    await tester.tap(find.text('Organizer sign in'));
    await tester.pumpAndSettle();
    expect(
      find.text('For Summit organizers and test accounts.'),
      findsOneWidget,
    );
    expect(find.text('New to the Summit?'), findsNothing);
  });
}
