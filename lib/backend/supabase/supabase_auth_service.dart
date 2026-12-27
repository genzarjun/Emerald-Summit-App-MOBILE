import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
// Hide Supabase's own AuthUser so our backend-neutral AuthUser is unambiguous.
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthUser;

import '../auth_service.dart';
import 'supabase_config.dart';

/// Supabase implementation of [AuthService] (passwordless email OTP). Maps
/// Supabase's [AuthException] onto the neutral [AuthFailure] so callers never
/// see a backend-specific error type.
class SupabaseAuthService implements LinkedInPhoto, AppleSignIn {
  SupabaseAuthService(this._client);

  final SupabaseClient _client;

  // Cached once so the getter always returns the SAME stream instance. Returning
  // a fresh `.map(...)` on every read made StreamBuilder think the stream had
  // changed on every rebuild (e.g. when the iOS keyboard shows/dismisses and the
  // ancestor MediaQuery rebuilds), so it would cancel and re-subscribe. Since
  // onAuthStateChange is a broadcast stream with no replay, a sign-in event
  // emitted during that re-subscribe gap was lost — leaving the app stuck on the
  // sign-in screen (black over the splash background) until an app resume made
  // Supabase re-emit. A stable instance keeps one live subscription throughout.
  late final Stream<void> _authStateChanges = _client.auth.onAuthStateChange
      .map((_) {})
      .handleError((Object e) => throw linkedInFailure(e));

  @override
  Stream<void> get authStateChanges => _authStateChanges;

  @override
  AuthUser? get currentUser {
    final u = _client.auth.currentUser;
    return u == null
        ? null
        : AuthUser(
            id: u.id,
            email: u.email,
            name:
                signInName(
                  u.userMetadata,
                  u.identities?.map((i) => i.identityData),
                ) ??
                _appleName,
          );
  }

  /// The name Apple just gave. Apple sends it only the first time, and not in
  /// the token, so it is kept here until it's saved on the account.
  String? _appleName;

  /// The person's name from the account's metadata, else from any sign-in
  /// connected to it: someone who first used an emailed code and later
  /// connected Google or LinkedIn has the name only there.
  @visibleForTesting
  static String? signInName(
    Map<String, dynamic>? metadata,
    Iterable<Map<String, dynamic>?>? identities,
  ) {
    for (final m in [metadata, ...?identities]) {
      final name = nameFromMetadata(m);
      if (name != null) return name;
    }
    return null;
  }

  /// The person's name from the sign-in provider: Google sends `full_name`
  /// and `name`, LinkedIn `name` or `given_name` + `family_name`. Null when
  /// there is none, as after an emailed code.
  @visibleForTesting
  static String? nameFromMetadata(Map<String, dynamic>? m) {
    if (m == null) return null;
    String s(String key) => (m[key] is String ? m[key] as String : '').trim();
    for (final key in const ['full_name', 'name']) {
      if (s(key).isNotEmpty) return s(key);
    }
    final joined = '${s('given_name')} ${s('family_name')}'.trim();
    return joined.isEmpty ? null : joined;
  }

  @override
  bool get isSignedIn => _client.auth.currentSession != null;

  @override
  Future<void> sendEmailOtp(String email) async {
    try {
      await _client.auth.signInWithOtp(email: email, shouldCreateUser: true);
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<void> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    try {
      await _client.auth.verifyOTP(
        type: OtpType.email,
        email: email,
        token: code,
      );
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  Future<bool> isTestAccount(String email) async {
    if (_isAppReview(email)) return true;
    // First guard: only ever ask in a build explicitly flagged for it.
    if (!SupabaseConfig.devLoginEnabled) return false;
    try {
      final res = await _client.functions.invoke(
        'dev-login',
        body: {'email': email.trim().toLowerCase(), 'check': true},
      );
      final data = res.data;
      return data is Map && data['test'] == true;
    } catch (_) {
      // Function absent or turned off, or a network hiccup: normal OTP.
      return false;
    }
  }

  @override
  Future<void> signInWithTestAccount({
    required String email,
    required String password,
  }) async {
    if (_isAppReview(email)) {
      try {
        await _client.auth.signInWithPassword(
          email: SupabaseConfig.appReviewEmail,
          password: password,
        );
        return;
      } on AuthException {
        throw const AuthFailure('Wrong email or password.');
      }
    }
    // First guard: only ever attempt this in a build explicitly flagged for it.
    if (!SupabaseConfig.devLoginEnabled) {
      throw const AuthFailure('Test accounts are off in this build.');
    }
    final e = email.trim().toLowerCase();
    final Object? data;
    try {
      // The dev-login function checks the shared password and the
      // test_accounts table and, for a code email, returns the OTP to complete
      // the normal verify flow, so this is a real Supabase session.
      final res = await _client.functions.invoke(
        'dev-login',
        body: {'email': e, 'password': password},
      );
      data = res.data;
    } on FunctionException catch (ex) {
      throw AuthFailure(switch (ex.status) {
        401 => 'Wrong email or password.',
        429 => 'Too many wrong passwords. Try again later.',
        403 || 404 => 'Test accounts are turned off on this server.',
        _ => 'Could not reach the test sign-in. Try again.',
      });
    } catch (_) {
      throw const AuthFailure('Could not reach the test sign-in. Try again.');
    }
    final otp = data is Map ? data['otp'] as String? : null;
    if (otp == null || otp.isEmpty) {
      throw const AuthFailure('Could not reach the test sign-in. Try again.');
    }
    final type = data is Map && data['type'] == 'magiclink'
        ? OtpType.magiclink
        : OtpType.email;
    try {
      await _client.auth.verifyOTP(type: type, email: e, token: otp);
    } on AuthException catch (ex) {
      throw AuthFailure(ex.message);
    }
  }

  static bool _isAppReview(String email) =>
      email.trim().toLowerCase() == SupabaseConfig.appReviewEmail;

  @override
  bool get supportsAppleSignIn =>
      SupabaseConfig.appleSignInEnabled &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<void> signInWithApple() async {
    // Apple puts the hash in its token; Supabase hashes the raw value and
    // compares, so a stolen token can't be used for another sign-in.
    final rawNonce = _generateNonce();
    try {
      final apple = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: sha256.convert(utf8.encode(rawNonce)).toString(),
      );
      final idToken = apple.identityToken;
      if (idToken == null) {
        throw const AuthFailure('Apple sign-in failed. Please try again.');
      }
      final name = '${apple.givenName ?? ''} ${apple.familyName ?? ''}'.trim();
      _appleName = name.isEmpty ? null : name;
      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );
      if (name.isNotEmpty) {
        try {
          await _client.auth.updateUser(
            UserAttributes(data: {'full_name': name}),
          );
        } catch (_) {
          // Still filled in on this phone; they can type it anywhere else.
        }
      }
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return;
      throw const AuthFailure('Apple sign-in did not work. Please try again.');
    } on SignInWithAppleException {
      throw const AuthFailure('Apple sign-in did not work. Please try again.');
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  @override
  bool get hasAppleSignIn =>
      _client.auth.currentUser?.identities?.any((i) => i.provider == 'apple') ??
      false;

  @override
  Future<void> disconnectApple() async {
    if (!supportsAppleSignIn || !hasAppleSignIn) return;
    try {
      final apple = await SignInWithApple.getAppleIDCredential(
        scopes: const [],
      );
      // apple-revoke swaps this one-time code for a token and revokes it.
      await _client.functions.invoke(
        'apple-revoke',
        body: {'code': apple.authorizationCode},
      );
    } catch (_) {
      // They can also remove it in Settings > Apple Account.
    }
  }

  @override
  bool get supportsLinkedIn => SupabaseConfig.linkedInPhotoEnabled;

  Map<String, dynamic>? get _linkedIn {
    for (final i in _client.auth.currentUser?.identities ?? const []) {
      if (i.provider == 'linkedin_oidc') return i.identityData ?? const {};
    }
    return null;
  }

  @override
  bool get hasLinkedIn => _linkedIn != null;

  @override
  bool get hasLinkedInPhoto => linkedInPhotoUrl(_linkedIn) != null;

  /// The photo's address in what LinkedIn shared, or null.
  @visibleForTesting
  static Uri? linkedInPhotoUrl(Map<String, dynamic>? shared) {
    for (final key in const ['picture', 'avatar_url']) {
      final url = Uri.tryParse('${shared?[key] ?? ''}'.trim());
      if (url != null && url.isScheme('https')) return url;
    }
    return null;
  }

  /// What to say when LinkedIn sends someone back with an error. Other errors
  /// on the stream (a token refresh with no network) come through here too and
  /// are only shown while someone is connecting LinkedIn.
  @visibleForTesting
  static AuthFailure linkedInFailure(Object error) {
    final reason = error is AuthException ? error.message : '$error';
    return AuthFailure(
      RegExp('already (linked|exists)', caseSensitive: false).hasMatch(reason)
          ? 'That LinkedIn account is already used by another Summit account. '
                'Choose a photo instead.'
          : "Couldn't connect LinkedIn. Try again, or choose a photo.",
    );
  }

  @override
  Future<void> connectLinkedIn() async {
    const failed = AuthFailure(
      "Couldn't open LinkedIn. Try again, or choose a photo.",
    );
    final bool opened;
    try {
      opened = await _client.auth.linkIdentity(
        OAuthProvider.linkedinOidc,
        redirectTo: SupabaseConfig.linkedInRedirect,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
    } catch (_) {
      throw failed;
    }
    if (!opened) throw failed;
  }

  @override
  Future<Uint8List> fetchLinkedInPhoto() async {
    final url = linkedInPhotoUrl(_linkedIn);
    try {
      final res = await http.get(url!).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        return res.bodyBytes;
      }
    } catch (_) {
      // Told below.
    }
    throw const AuthFailure(
      "Couldn't get your LinkedIn photo. Choose one instead.",
    );
  }

  @override
  bool get supportsGoogleSignIn => SupabaseConfig.googleSignInEnabled;

  @override
  Future<void> signInWithGoogle() async {
    if (!SupabaseConfig.googleSignInEnabled) {
      throw const AuthFailure('Google sign-in is not configured.');
    }
    try {
      final google = GoogleSignIn.instance;

      // Bind the ID token to THIS sign-in with a fresh nonce (replay protection,
      // so Supabase's Google provider keeps "skip nonce checks" OFF). Google
      // accepts the nonce only via initialize(), so we generate a new one and
      // re-initialize on every attempt: the SHA-256 hash goes into the ID token
      // via Google, the raw value goes to Supabase, and Supabase re-hashes and
      // compares them. Re-initializing each time is cheap and safe here — the
      // plugin exposes no auth-event stream, so init only updates stored config
      // (client IDs + nonce), it does not re-subscribe anything.
      final rawNonce = _generateNonce();
      final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();

      // The iOS client ID is only valid as `clientId` on iOS. On Android the app
      // is identified by its package name + signing SHA-1, so `clientId` must be
      // null there (env.json ships a single iOS ID for both platforms).
      final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
      await google.initialize(
        // Web client ID = the audience Supabase's Google provider expects.
        serverClientId: SupabaseConfig.googleWebClientId,
        clientId: isIOS && SupabaseConfig.googleIosClientId.isNotEmpty
            ? SupabaseConfig.googleIosClientId
            : null,
        nonce: hashedNonce,
      );

      // Interactive sign-in. Throws GoogleSignInException(canceled) if the user
      // dismisses the sheet.
      final account = await google.authenticate();

      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AuthFailure('Google sign-in failed: no identity token.');
      }

      // Pass the ID token + the RAW nonce (matching the hashed nonce embedded in
      // the token above); no access token. In google_sign_in v7, authentication
      // (the ID token) and authorization (an access token from authorizeScopes)
      // are separate steps whose tokens don't match, so supplying the authorized
      // access token makes Supabase reject the ID token on iOS with "access token
      // hash does not match value in ID token" — identity is all we need. Supabase
      // verifies the ID token + nonce and, when the email matches an existing
      // confirmed account, links this Google identity to it (same user, same data).
      await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        nonce: rawNonce,
      );
    } on GoogleSignInException catch (e) {
      // User-cancelled is a silent no-op, not an error to surface.
      if (e.code == GoogleSignInExceptionCode.canceled) return;
      throw AuthFailure(e.description ?? 'Google sign-in was interrupted.');
    } on AuthException catch (e) {
      throw AuthFailure(e.message);
    }
  }

  // A cryptographically-random, URL-safe nonce used to bind a Google ID token to
  // a single sign-in attempt.
  static String _generateNonce([int length = 32]) {
    const charset =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => charset[random.nextInt(charset.length)],
    ).join();
  }

  @override
  Future<void> signOut() {
    _appleName = null;
    return _client.auth.signOut();
  }
}
