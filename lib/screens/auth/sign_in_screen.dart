import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart'
    show AppleLogoPainter;

import '../../app_state.dart';
import '../../backend/backend.dart';
import '../../backend/service_locator.dart';
import '../../models/people.dart';
import '../../widgets/agreement_popup.dart';
import '../../widgets/archie_says.dart';
import '../../widgets/chunky_button.dart';
import '../../widgets/summit_logo.dart';

/// The one way in, for everyone (Dec 26, 2026): Apple, Google or email. Nobody
/// says who they are or whether they are new. A new account picks its role in
/// Archie's first question; a finished one goes straight in. The website's
/// `src/pages/LoginPage.tsx` is the same.
///
/// The three ways are on one screen, with the email box right there. After an
/// email, the next step asks for the code sent to it. A test account (DEV_LOGIN builds) and the App Store reviewer's account
/// type a password instead of a code. The auth gate moves on by itself once a
/// session exists.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

enum _Step { choose, code, password }

/// Scrolls the box up far enough that its button, and a message under it, are
/// not behind the keyboard.
const _aboveKeyboard = EdgeInsets.fromLTRB(20, 20, 20, 156);

class _SignInScreenState extends State<SignInScreen> {
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  late final _policyTap = TapGestureRecognizer()
    ..onTap = () => openPrivacyPolicy(context);

  _Step _step = _Step.choose;
  bool _busy = false;

  /// The wait is for the email button, so the spinner goes there.
  bool _emailing = false;
  String? _error;
  String? _note;

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _policyTap.dispose();
    super.dispose();
  }

  String get _email => _emailController.text.trim();

  /// Apple shows on an iPhone or iPad only.
  bool get _offerApple {
    final auth = authService;
    return auth is AppleSignIn && auth.supportsAppleSignIn;
  }

  /// Runs one thing at a time, and says why when it can't. [failed] is for an
  /// error with no message of its own.
  Future<void> _run(Future<void> Function() task, String failed) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    String? error;
    try {
      await task();
    } on AuthFailure catch (e) {
      error = e.message;
    } catch (_) {
      error = failed;
    }
    if (!mounted) return;
    setState(() {
      _emailing = false;
      _error = error;
      // Signed in: the auth gate is about to take over, so keep the spinner.
      _busy = error == null && authService.isSignedIn;
    });
  }

  void _show(_Step step) => setState(() {
    _step = step;
    _error = null;
    _note = null;
  });

  void _back() {
    if (_busy) return;
    _codeController.clear();
    _passwordController.clear();
    _show(_Step.choose);
  }

  void _apple() => _run(() async {
    final auth = authService;
    if (auth is AppleSignIn) await auth.signInWithApple();
  }, 'Could not sign in with Apple. Please try again.');

  void _google() => _run(
    () => authService.signInWithGoogle(),
    'Could not sign in with Google. Please try again.',
  );

  void _submit() {
    switch (_step) {
      case _Step.choose:
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email)) {
          setState(() => _error = 'Enter a valid email address.');
          return;
        }
        _emailing = true;
        _run(() async {
          if (await authService.isTestAccount(_email)) {
            if (mounted) _show(_Step.password);
            return;
          }
          await authService.sendEmailOtp(_email);
          if (mounted) _show(_Step.code);
        }, 'Could not send the code. Please try again.');
      case _Step.code:
        final code = _codeController.text.trim();
        if (code.length < 6) {
          setState(() => _error = 'Enter the code from your email.');
          return;
        }
        _run(
          () => authService.verifyEmailOtp(email: _email, code: code),
          'That code did not work. Check it and try again.',
        );
      case _Step.password:
        if (_passwordController.text.isEmpty) {
          setState(() => _error = 'Enter the password.');
          return;
        }
        _run(() async {
          // Set before the session lands: the gate reads it as soon as it
          // loads the profile, to give the account its role by itself.
          appState.markTestAccountSignIn();
          try {
            await authService.signInWithTestAccount(
              email: _email,
              password: _passwordController.text,
            );
          } catch (_) {
            appState.clearTestAccountSignIn();
            rethrow;
          }
        }, 'Could not sign in. Please try again.');
    }
  }

  void _resend() => _run(() async {
    await authService.sendEmailOtp(_email);
    _codeController.clear();
    if (mounted) setState(() => _note = 'Sent. Use the newest code.');
  }, 'Could not send the code. Please try again.');

  /// A message about the last try goes away once they fix it.
  void _typed(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final first = _step == _Step.choose;
    return PopScope(
      canPop: first,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusBarOver(theme),
        child: Scaffold(
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 52,
                  child: first
                      ? null
                      : Padding(
                          padding: const EdgeInsets.only(left: 8, top: 4),
                          child: IconButton(
                            icon: const Icon(Icons.arrow_back),
                            tooltip: 'Back',
                            onPressed: _busy ? null : _back,
                          ),
                        ),
                ),
                Expanded(
                  child: Align(
                    // The first screen sits in the middle; the others start at
                    // the top, clear of the keyboard.
                    alignment: first ? Alignment.center : Alignment.topCenter,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: AnimatedSwitcher(
                          duration: Duration(milliseconds: still ? 0 : 320),
                          switchInCurve: Curves.easeOutCubic,
                          // The last step goes at once; the new one slides in.
                          switchOutCurve: const Threshold(1),
                          layoutBuilder: (child, _) => child!,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween(
                                    begin: Offset(first ? 0 : .12, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: Column(
                            key: ValueKey(_step),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ...first ? _choose(theme) : _form(theme),
                              if (_error != null) ...[
                                const SizedBox(height: 16),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              _agreement(theme),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _choose(ThemeData theme) => [
    _logos(),
    const SizedBox(height: 24),
    Semantics(
      header: true,
      child: Text(
        'Welcome to the Summit',
        textAlign: TextAlign.center,
        style: theme.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
    ),
    const SizedBox(height: 8),
    Text(
      'New or coming back?\nPick one and you’re in.',
      textAlign: TextAlign.center,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    ),
    const SizedBox(height: 26),
    if (_offerApple) ...[
      ChunkyButton.apple(
        label: 'Continue with Apple',
        icon: SizedBox(
          width: 18,
          height: 22,
          child: CustomPaint(
            painter: AppleLogoPainter(
              color: theme.brightness == Brightness.dark
                  ? Colors.black
                  : Colors.white,
            ),
          ),
        ),
        onPressed: _busy ? null : _apple,
      ),
      const SizedBox(height: 12),
    ],
    if (authService.supportsGoogleSignIn) ...[
      ChunkyButton.plain(
        label: 'Continue with Google',
        icon: Image.asset(
          'assets/branding/google_g.png',
          width: 22,
          height: 22,
          filterQuality: FilterQuality.medium,
        ),
        onPressed: _busy ? null : _google,
      ),
      const SizedBox(height: 12),
    ],
    if (_offerApple || authService.supportsGoogleSignIn) _or(theme),
    TextField(
      controller: _emailController,
      enabled: !_busy,
      onChanged: _typed,
      autocorrect: false,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      scrollPadding: _aboveKeyboard,
      style: theme.textTheme.titleMedium,
      decoration: _look(theme, 'Your email'),
    ),
    const SizedBox(height: 12),
    ChunkyButton(
      label: 'Continue with email',
      busy: _busy && _emailing,
      onPressed: _busy ? null : _submit,
    ),
  ];

  Widget _or(ThemeData theme) {
    final line = Expanded(
      child: Divider(thickness: 2, color: theme.colorScheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'or',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          line,
        ],
      ),
    );
  }

  InputDecoration _look(ThemeData theme, String label) {
    final scheme = theme.colorScheme;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: 2),
    );
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: scheme.surface,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: border(scheme.outlineVariant),
      enabledBorder: border(scheme.outlineVariant),
      focusedBorder: border(scheme.primary),
    );
  }

  List<Widget> _form(ThemeData theme) {
    final scheme = theme.colorScheme;
    final code = _step == _Step.code;
    return [
      _logos(size: 84),
      const SizedBox(height: 20),
      Semantics(
        header: true,
        child: Text(
          code ? 'Check your email' : 'Test account',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        code
            ? 'Type the code we sent to $_email.'
            : 'Type the password for $_email.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 22),
      switch (_step) {
        _Step.code => TextField(
          controller: _codeController,
          enabled: !_busy,
          onChanged: _typed,
          autofocus: true,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textInputAction: TextInputAction.done,
          // The code's length can vary by backend (6 to 10).
          maxLength: 10,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => _submit(),
          scrollPadding: _aboveKeyboard,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: 6,
          ),
          textAlign: TextAlign.center,
          decoration: _look(theme, 'Sign-in code'),
        ),
        _ => TextField(
          controller: _passwordController,
          enabled: !_busy,
          onChanged: _typed,
          autofocus: true,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.password],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          scrollPadding: _aboveKeyboard,
          style: theme.textTheme.titleLarge,
          decoration: _look(theme, 'Password'),
        ),
      },
      if (_note != null) ...[
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
            _note!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
      const SizedBox(height: 18),
      ChunkyButton(label: 'Continue', busy: _busy, onPressed: _submit),
      if (_step == _Step.code) ...[
        const SizedBox(height: 6),
        TextButton(
          onPressed: _busy ? null : _resend,
          child: const Text('Send a new code'),
        ),
      ],
    ];
  }

  /// The Summit's logo and the foundation's, side by side.
  Widget _logos({double size = 104}) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      SummitLogo(size: size),
      const SizedBox(width: 20),
      SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: ClipOval(
              child: Image.asset(
                'assets/branding/eaf_logo.png',
                fit: BoxFit.cover,
                semanticLabel: 'EHS Academic Foundation logo',
              ),
            ),
          ),
        ),
      ),
    ],
  );

  /// Resend only allows email to people who agreed to it.
  Widget _agreement(ThemeData theme) => Text.rich(
    TextSpan(
      children: [
        const TextSpan(text: 'By continuing, you agree '),
        if (kPrivacyPolicyPublished) ...[
          const TextSpan(text: 'to our '),
          TextSpan(
            text: 'Privacy Policy',
            recognizer: _policyTap,
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
          const TextSpan(text: ' and '),
        ],
        const TextSpan(text: '$agreementEmails.'),
      ],
    ),
    textAlign: TextAlign.center,
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.5,
    ),
  );
}
