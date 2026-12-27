/// Backend-neutral authentication contract.
///
/// The app talks ONLY to this interface — it never imports a backend SDK. The
/// active backend (Supabase today) provides an implementation under its own
/// folder. To move to a different backend, implement this once there; no screen
/// or app-state code changes.
library;

import 'dart:typed_data';

/// A signed-in user, stripped of any backend-specific type.
class AuthUser {
  const AuthUser({required this.id, this.email, this.name});

  final String id;
  final String? email;

  /// The full name Google or Apple sent at sign-in, or null (an emailed
  /// code carries no name). Fills in the first sign-up question.
  final String? name;
}

/// Thrown by [AuthService] when a sign-in step fails, carrying a message that is
/// safe to show the user. Backends map their own error types onto this so
/// callers never catch a backend-specific exception.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Passwordless (email one-time-code) auth surface the app needs.
abstract interface class AuthService {
  /// Emits whenever the auth state changes (sign-in, sign-out, token refresh).
  /// Carries no payload — listeners re-read [currentUser] / [isSignedIn].
  Stream<void> get authStateChanges;

  /// The current user, or null if nobody is signed in.
  AuthUser? get currentUser;

  /// Whether a session currently exists.
  bool get isSignedIn;

  /// Sends a one-time login code to [email], making the account if it's new.
  /// Throws [AuthFailure] with a user-safe message on failure.
  Future<void> sendEmailOtp(String email);

  /// Verifies the [code] emailed to [email], establishing a session.
  /// Throws [AuthFailure] with a user-safe message on failure.
  Future<void> verifyEmailOtp({required String email, required String code});

  /// TEST/DEV ONLY. Whether [email] is a registered "code email" (a test
  /// account), so the sign-in screen asks for the test-account password instead
  /// of emailing a code. Always false in a build without `DEV_LOGIN=true`, and
  /// false when the check can't be made, so the caller falls back to normal OTP.
  Future<bool> isTestAccount(String email);

  /// TEST/DEV ONLY. Signs in as a registered "code email" (a test account)
  /// WITHOUT an emailed OTP, using the shared test-account [password]. Returns
  /// once a real session exists. Throws [AuthFailure] with a user-safe message
  /// for a wrong email or password, or when test accounts are turned off.
  ///
  /// Guarded three ways (see the dev-login Edge Function + [SUPABASE.md]): the
  /// app must be built with `--dart-define DEV_LOGIN=true`, the function must
  /// have `DEV_LOGIN_ENABLED=true`, and it checks `DEV_LOGIN_PASSWORD`. It must
  /// never be enabled in production.
  Future<void> signInWithTestAccount({
    required String email,
    required String password,
  });

  /// Whether native Google sign-in is available in this build (provider
  /// configured, client IDs present). The sign-in screen shows the Google
  /// button only when this is true.
  bool get supportsGoogleSignIn;

  /// Signs in with Google via the native flow. Because accounts are keyed to a
  /// confirmed email, a Google identity whose email matches an existing account
  /// links to it — same user, same profile and data. Returns without error once
  /// a session is established; the auth-state stream drives navigation.
  ///
  /// Throws [AuthFailure] with a user-safe message on failure. A user who
  /// dismisses the Google sheet is a silent no-op (no session, no error).
  Future<void> signInWithGoogle();

  /// Ends the current session.
  Future<void> signOut();
}

/// Sign in with Apple. Optional, like [LinkedInPhoto]: screens check
/// `authService is AppleSignIn`. Apple asks for it in an app that offers
/// Google, because it lets people hide their email.
abstract interface class AppleSignIn implements AuthService {
  /// Whether it is set up and this is an iPhone or iPad.
  bool get supportsAppleSignIn;

  /// Shows Apple's sheet. Dismissing it is a silent no-op, like Google's.
  /// Throws [AuthFailure] with a user-safe message on failure.
  Future<void> signInWithApple();

  /// Whether this account has used Apple to sign in.
  bool get hasAppleSignIn;

  /// Before an account is deleted: ends Apple's record of the connection, as
  /// Apple requires. Shows Apple's sheet once more. Never throws; deleting
  /// the account goes on either way.
  Future<void> disconnectApple();
}

/// Whether [email] is one Apple made to hide the person's real address.
bool isAppleRelayEmail(String email) =>
    email.trim().toLowerCase().endsWith('@privaterelay.appleid.com');

/// An expert's LinkedIn, connected to an account they are already signed in
/// to, for its photo. It is not a way to sign in (that ended Dec 26, 2026).
/// Optional: screens check `authService is LinkedInPhoto`.
abstract interface class LinkedInPhoto implements AuthService {
  /// Whether connecting LinkedIn is set up.
  bool get supportsLinkedIn;

  /// Whether LinkedIn is connected to this account.
  bool get hasLinkedIn;

  /// Whether it came with a photo.
  bool get hasLinkedInPhoto;

  /// Opens LinkedIn in the browser. Returns once the page is open. The answer
  /// arrives later through the auth-state stream, when LinkedIn sends the
  /// person back: an event when it worked, an [AuthFailure] error when it
  /// didn't. Throws [AuthFailure] if it can't start.
  Future<void> connectLinkedIn();

  /// The photo itself, to keep our own copy: LinkedIn's links expire. Throws
  /// [AuthFailure] when it can't be fetched.
  Future<Uint8List> fetchLinkedInPhoto();
}
