import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/backend/supabase/supabase_auth_service.dart';
import 'package:emerald_summit/backend/supabase/supabase_config.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/widgets/delete_account_dialog.dart';

class _Auth implements AppleSignIn {
  _Auth(this.supportsAppleSignIn);

  @override
  final bool supportsAppleSignIn;
  int disconnects = 0;

  @override
  Future<void> signInWithApple() async {}

  @override
  bool get hasAppleSignIn => true;
  @override
  Future<void> disconnectApple() async => disconnects++;
  @override
  Stream<void> get authStateChanges => const Stream.empty();
  @override
  AuthUser? get currentUser => null;
  @override
  bool get isSignedIn => false;
  @override
  Future<void> sendEmailOtp(String email) async {}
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
  bool get supportsGoogleSignIn => true;
  @override
  Future<void> signInWithGoogle() async {}
  @override
  Future<void> signOut() async {}
}

Future<_Auth> _setUp({required bool on}) async {
  await getIt.reset();
  await configureBackend();
  final auth = _Auth(on);
  getIt
    ..unregister<AuthService>()
    ..registerSingleton<AuthService>(auth);
  return auth;
}

void main() {
  tearDown(() => appState.profile = null);

  test('only the App Store reviewer gets a password box in a normal '
      'build', () async {
    final client = SupabaseClient('http://localhost:1', 'key');
    addTearDown(client.dispose);
    final auth = SupabaseAuthService(client);
    expect(SupabaseConfig.devLoginEnabled, isFalse);
    expect(
      await auth.isTestAccount(' ${SupabaseConfig.appReviewEmail} '),
      isTrue,
    );
    expect(await auth.isTestAccount('admin@ehsacademics.org'), isFalse);
  });

  test('Apple relay addresses', () {
    expect(isAppleRelayEmail('x7@PrivateRelay.appleid.com '), isTrue);
    expect(isAppleRelayEmail('maya@example.com'), isFalse);
  });

  testWidgets('deleting with a hidden email asks for DELETE and disconnects '
      'Apple first', (tester) async {
    final auth = await _setUp(on: true);
    appState.profile = UserProfile(
      id: 'u1',
      email: 'x7@privaterelay.appleid.com',
      onboarded: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmDeleteAccount(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, delete my account'));
    await tester.pumpAndSettle();
    expect(find.text('To confirm, type DELETE.'), findsOneWidget);
    expect(auth.disconnects, 0);
    await tester.enterText(find.byType(TextField), 'delete');
    await tester.pump();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Delete account forever'),
    );
    await tester.pumpAndSettle();
    expect(auth.disconnects, 1);
  });
}
