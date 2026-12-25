/// Supabase connection settings — the ONLY place credentials live.
///
/// Values are injected at build time from a gitignored `env.json` file via
/// `--dart-define-from-file=env.json`, so no keys ever live in source control.
/// See `env.example.json` for the template and README "Configuration".
///
/// The publishable key is safe to ship in the app (Row Level Security protects
/// the data). NEVER put a `secret` key (`sb_secret_...`, formerly
/// `service_role`) in `env.json` — that key bypasses RLS and belongs on a
/// server only.
///
/// This file is Supabase-specific by design: swapping backends means adding a
/// sibling config under the new backend's folder, not editing app code.
class SupabaseConfig {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  /// Whether real credentials were provided at build time. When false, the app
  /// falls back to the in-memory sample backend — e.g. if you forget the
  /// `--dart-define-from-file=env.json` flag.
  static bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  /// Google Sign-In client IDs, injected at build time from `env.json`.
  ///
  /// The native flow (`signInWithIdToken`) needs the **Web** client ID as the
  /// `serverClientId` on both platforms — that is the audience Supabase's Google
  /// provider is configured against — plus the platform's own client ID
  /// (`clientId`). iOS uses [googleIosClientId]; Android needs no `clientId`
  /// (Google resolves it from the package name + SHA-1). When [googleWebClientId]
  /// is empty the sign-in screen hides the Google button and only OTP is shown.
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  /// Whether native Google sign-in is wired up (the Web client ID is present).
  static bool get googleSignInEnabled => googleWebClientId.isNotEmpty;

  /// "Continue with Apple" on iPhone and iPad. Off until Supabase's Apple
  /// provider is on with the bundle ID as its client ID; then set
  /// `"APPLE_SIGN_IN": true` in `env.json` (README, **Sign in with Apple**).
  static const bool appleSignInEnabled = bool.fromEnvironment(
    'APPLE_SIGN_IN',
    defaultValue: false,
  );

  /// The one account Apple's reviewers use, since they can't open an emailed
  /// code. A plain participant with its own password, not the shared
  /// test-account one, so it can't reach anyone's information. Works in every
  /// build. Made by `tool/create_review_account.py`.
  static const String appReviewEmail = 'app-review@ehsacademics.org';

  /// TEST/DEV ONLY. When true, the sign-in screen offers the password-gated
  /// test-account sign-in (the `dev-login` function; see [SUPABASE.md]). Off unless the build passes `--dart-define DEV_LOGIN=true`
  /// (e.g. a `"DEV_LOGIN": true` entry in a dev `env.json`). NEVER enable it in
  /// a production build; the Edge Function has its own second guard.
  static const bool devLoginEnabled = bool.fromEnvironment(
    'DEV_LOGIN',
    defaultValue: false,
  );

  /// "Continue with LinkedIn" for experts (the website's button). Off until
  /// the Supabase dashboard is set up, which only the project owner can do:
  ///   1. Authentication > Providers > LinkedIn (OIDC): turned on, with the
  ///      LinkedIn app's client ID and secret (the website already uses it).
  ///   2. Authentication > URL Configuration > Redirect URLs: add
  ///      [linkedInRedirect].
  /// Then set this to true. The app's URL scheme is already registered in
  /// ios/Runner/Info.plist and android/app/src/main/AndroidManifest.xml.
  static const bool linkedInSignInEnabled = true;

  /// Where LinkedIn sends the browser back to; Supabase reads the session
  /// from this link when the app opens it.
  static const String linkedInRedirect =
      'com.emeraldsummit.app://login-callback';
}
