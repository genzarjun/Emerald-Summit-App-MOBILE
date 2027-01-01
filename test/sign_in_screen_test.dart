import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/screens/auth/sign_in_screen.dart';
import 'package:emerald_summit/theme.dart';

/// Signed out. `test@example.com` is the only account with a password, and it
/// is either right or wrong. Records what the screen asked for.
class _Auth implements AppleSignIn {
  _Auth({required this.apple, required this.google});

  final bool apple;
  final bool google;
  final asked = <String>[];
  AuthFailure? failure;

  Future<void> _ask(String what) async {
    asked.add(what);
    if (failure != null) throw failure!;
  }

  @override
  bool get supportsAppleSignIn => apple;
  @override
  bool get supportsGoogleSignIn => google;
  @override
  Future<void> signInWithApple() => _ask('apple');
  @override
  Future<void> signInWithGoogle() => _ask('google');
  @override
  Future<void> sendEmailOtp(String email) => _ask('code $email');
  @override
  Future<void> verifyEmailOtp({required String email, required String code}) =>
      _ask('verify $email $code');
  @override
  Future<bool> isTestAccount(String email) async =>
      email.trim().toLowerCase() == 'test@example.com';
  @override
  Future<void> signInWithTestAccount({
    required String email,
    required String password,
  }) async {
    asked.add('password $email $password');
    if (password == 'right') return;
    throw const AuthFailure('Wrong email or password.');
  }

  @override
  bool get hasAppleSignIn => false;
  @override
  Future<void> disconnectApple() async {}
  @override
  Stream<void> get authStateChanges => const Stream.empty();
  @override
  AuthUser? get currentUser => null;
  @override
  bool get isSignedIn => false;
  @override
  Future<void> signOut() async {}
}

/// Archie never stops moving, so wait a fixed time instead of pumpAndSettle.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder says(String words) => find.textContaining(words, findRichText: true);

Future<_Auth> _open(
  WidgetTester tester, {
  bool apple = true,
  bool google = true,
  Brightness brightness = Brightness.light,
}) async {
  // An iPhone SE, the smallest one: nothing may overflow.
  tester.view.physicalSize = const Size(320 * 2, 568 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await getIt.reset();
  await configureBackend();
  final auth = _Auth(apple: apple, google: google);
  getIt
    ..unregister<AuthService>()
    ..registerSingleton<AuthService>(auth);
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark
          ? EmeraldTheme.dark()
          : EmeraldTheme.light(),
      home: const SignInScreen(),
    ),
  );
  await settle(tester);
  return auth;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pump();
  await tester.tap(find.text(label));
  await settle(tester);
}

Future<void> _email(WidgetTester tester, String email) async {
  await tester.enterText(find.byType(TextField), email);
  await _tap(tester, 'Continue with email');
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('asks only how to sign in: no role, no sign in or sign up, no '
        'LinkedIn (${brightness.name})', (tester) async {
      final auth = await _open(tester, brightness: brightness);
      expect(find.text('Welcome to the Summit'), findsOneWidget);
      expect(find.bySemanticsLabel('Emerald Summit logo'), findsOneWidget);
      expect(
        find.bySemanticsLabel('EHS Academic Foundation logo'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Archie'), findsNothing);
      expect(find.text('Continue with email'), findsOneWidget);
      // The email box is right here, not on a step of its own.
      expect(find.widgetWithText(TextField, 'Your email'), findsOneWidget);
      // One line says the same buttons do both; neither is a choice.
      expect(find.text('Sign in or create an account.'), findsOneWidget);
      expect(find.textContaining('Sign in'), findsOneWidget);
      for (final gone in ['LinkedIn', 'Sign up', 'Participant']) {
        expect(find.textContaining(gone), findsNothing);
      }
      // Dismissing Apple's or Google's sheet leaves the buttons working.
      await _tap(tester, 'Continue with Apple');
      await _tap(tester, 'Continue with Google');
      await _tap(tester, 'Continue with Apple');
      expect(auth.asked, ['apple', 'google', 'apple']);
    });
  }

  testWidgets('Apple only on an iPhone, Google only when it is set up', (
    tester,
  ) async {
    await _open(tester, apple: false, google: false);
    expect(find.text('Continue with Apple'), findsNothing);
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with email'), findsOneWidget);
  });

  testWidgets('a failure is shown and goes away on the next try', (
    tester,
  ) async {
    final auth = await _open(tester);
    auth.failure = const AuthFailure('Apple sign-in did not work.');
    await _tap(tester, 'Continue with Apple');
    expect(find.text('Apple sign-in did not work.'), findsOneWidget);
    auth.failure = null;
    await _tap(tester, 'Continue with Google');
    expect(find.text('Apple sign-in did not work.'), findsNothing);
  });

  testWidgets('email: the address, then the code', (tester) async {
    final auth = await _open(tester);
    await _email(tester, 'not an email');
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(auth.asked, isEmpty);
    // The message goes away as they fix it.
    await tester.enterText(find.byType(TextField), 'maya@example.com');
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsNothing);
    await _tap(tester, 'Continue with email');
    expect(auth.asked, ['code maya@example.com']);
    expect(find.text('Check your email'), findsOneWidget);
    expect(
      find.text('Type the code we sent to maya@example.com.'),
      findsOneWidget,
    );

    await _tap(tester, 'Send a new code');
    expect(find.text('Sent. Use the newest code.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await _tap(tester, 'Continue');
    expect(auth.asked.last, 'verify maya@example.com 123456');
  });

  testWidgets('the keyboard does not cover the email button', (tester) async {
    await _open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 253 * 2);
    await tester.showKeyboard(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'maya');
    await settle(tester);
    await tester.tap(find.text('Continue with email'));
    await settle(tester);
    expect(
      tester.getBottomLeft(find.text('Enter a valid email address.')).dy,
      lessThan(568 - 253),
    );
  });

  testWidgets('Back returns to the first screen and keeps the email', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byTooltip('Back'), findsNothing);
    await _email(tester, 'maya@example.com');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.text('maya@example.com'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    // Android's own back does the same.
    await _tap(tester, 'Continue with email');
    expect(find.text('Check your email'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Continue with Google'), findsOneWidget);
  });

  testWidgets('a test account types its password instead of getting a code', (
    tester,
  ) async {
    final auth = await _open(tester);
    await _email(tester, 'Test@Example.com');
    expect(auth.asked, isEmpty);
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'guess');
    await _tap(tester, 'Continue');
    expect(auth.asked, ['password Test@Example.com guess']);
    expect(find.text('Wrong email or password.'), findsOneWidget);
    // Going back clears it.
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    await _tap(tester, 'Continue with email');
    expect(find.text('guess'), findsNothing);
  });

  testWidgets('people are told what they agree to', (tester) async {
    await _open(tester);
    expect(
      says('By continuing, you agree to our Privacy Policy and '),
      findsOneWidget,
    );
  });
}
