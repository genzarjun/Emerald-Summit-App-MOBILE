import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_state.dart';
import '../../backend/auth_service.dart';
import '../../backend/service_locator.dart';
import '../../models/archie_questions.dart';
import '../../models/schools.dart';
import '../../models/user_profile.dart';
import '../../widgets/archie_says.dart';
import '../../widgets/chunky_button.dart';
import '../../widgets/grade_picker.dart';
import '../../widgets/role_choice.dart';
import '../../widgets/school_picker.dart';
import '../../widgets/sign_up_progress.dart';
import '../team_profile_screen.dart' show pickShrunkPhoto;

/// Turns the Archie sign-up on. False falls back to the two-page form in
/// `onboarding_screen.dart`.
const kArchieSignUpEnabled = true;

/// One question on its own screen.
class _Step {
  const _Step.role() : kind = _Kind.role, field = null;
  const _Step.name() : kind = _Kind.name, field = null;
  const _Step.field(ProfileField this.field) : kind = _Kind.field;
  const _Step.photo() : kind = _Kind.photo, field = null;

  final _Kind kind;
  final ProfileField? field;
}

enum _Kind { role, name, field, photo }

/// First-run sign-up with Archie asking one question per screen, like the
/// step-by-step sign-ups in Duolingo or Amazon: a progress bar up top,
/// Archie and a speech bubble with the question, one answer, and a big
/// Continue. The first question is how they are joining (their role), which
/// decides the rest. Optional questions can be skipped. Same answers and
/// saving as [OnboardingScreen]; Change role still uses that form.
class ArchieOnboardingScreen extends StatefulWidget {
  const ArchieOnboardingScreen({super.key});

  @override
  State<ArchieOnboardingScreen> createState() => _ArchieOnboardingScreenState();
}

class _ArchieOnboardingScreenState extends State<ArchieOnboardingScreen> {
  final _name = TextEditingController();

  /// The role ticked in the first question; null until they pick one.
  SummitRole? _picked;
  SummitRole get _role => _picked ?? SummitRole.participant;

  /// Their email is on the organizer list, so Organizer is a choice too.
  bool _organizer = false;
  final Map<String, TextEditingController> _fields = {};
  Uint8List? _photo;
  String? _photoUrl;

  /// The words Archie asks in. He starts talking once they're in, or after a
  /// second in the built-in ones.
  ArchieQuestions _questions = ArchieQuestions.builtIn;
  bool _questionsReady = false;
  late final Timer _questionsWait;

  int _index = 0;
  bool _forward = true;
  bool _busy = false;
  String? _error;

  /// LinkedIn is open in the browser, for its photo.
  bool _connecting = false;
  late final StreamSubscription<void> _auth;

  @override
  void initState() {
    super.initState();
    // A saved name first, else the one Google or Apple gave at sign-in.
    final saved = appState.profile?.fullName.trim() ?? '';
    _name.text = saved.isNotEmpty ? saved : authService.currentUser?.name ?? '';
    // Every new account starts out as a participant in the database, so that
    // one isn't ticked. Any other role was picked before, say on the website.
    final role = appState.profile?.role;
    if (role != SummitRole.participant) _picked = role;
    _syncFields();
    _checkOrganizer();
    _auth = authService.authStateChanges.listen(
      (_) => _linkedInBack(),
      onError: (Object e) {
        if (!_connecting || !mounted) return;
        setState(() {
          _connecting = false;
          _error = e is AuthFailure ? e.message : "Couldn't connect LinkedIn.";
        });
      },
    );
    _questionsWait = Timer(const Duration(seconds: 1), () {
      setState(() => _questionsReady = true);
    });
    _loadQuestions();
  }

  Future<void> _checkOrganizer() async {
    try {
      final listed = await allowlistRepository.isEligible(SummitRole.admin);
      if (listed && mounted) setState(() => _organizer = true);
    } catch (_) {
      // Offline: an organizer can still sign up and change role later.
    }
  }

  Future<void> _loadQuestions() async {
    var questions = ArchieQuestions.builtIn;
    try {
      questions = ArchieQuestions.from(
        await summitRepository.fetchArchieQuestions(),
      );
    } catch (_) {
      // Offline, or no table yet: the built-in words.
    }
    if (!mounted) return;
    _questionsWait.cancel();
    setState(() {
      _questions = questions;
      _questionsReady = true;
    });
  }

  @override
  void dispose() {
    _questionsWait.cancel();
    _auth.cancel();
    _name.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncFields() {
    final saved = appState.profile?.details ?? const {};
    for (final f in [..._role.onboardingFields, ...parentFields]) {
      _fields.putIfAbsent(
        f.key,
        () => TextEditingController(text: '${saved[f.key] ?? ''}'),
      );
    }
  }

  /// This role's questions, with a parent's details for an 8th grader.
  List<ProfileField> get _asked =>
      askedFields(_role.onboardingFields, _fields['grade']?.text);

  List<_Step> get _steps => [
    const _Step.role(),
    const _Step.name(),
    for (final f in _asked) _Step.field(f),
    if (_role == SummitRole.expert) const _Step.photo(),
  ];

  String get _first {
    final n = _name.text.trim();
    return n.isEmpty ? '' : n.split(RegExp(r'\s+')).first;
  }

  /// What Archie says on the step at [index]: the step right after the name
  /// greets the person by the first name they just gave.
  String _question(int index) {
    final ask = _ask(_steps[index]);
    return index > 0 &&
            _steps[index - 1].kind == _Kind.name &&
            _first.isNotEmpty
        ? '${_questions.greeting(_first)} $ask'
        : ask;
  }

  /// The question for [step] on its own.
  String _ask(_Step step) => switch (step.kind) {
    _Kind.name => _questions.name(_role),
    _Kind.role => _questions['role'],
    _Kind.photo => _questions['photo'],
    _Kind.field => _questions.field(step.field!, _role),
  };

  bool get _optional {
    final step = _steps[_index];
    return switch (step.kind) {
      _Kind.photo => true,
      _Kind.field => !step.field!.required,
      _ => false,
    };
  }

  /// Why the current answer can't go on, or null.
  String? _problem() {
    final step = _steps[_index];
    switch (step.kind) {
      case _Kind.name:
        return _name.text.trim().isEmpty ? 'Please enter your name.' : null;
      case _Kind.role:
        return _picked == null ? 'Pick the one that fits you best.' : null;
      case _Kind.photo:
        return null;
      case _Kind.field:
        final f = step.field!;
        final v = _fields[f.key]!.text.trim();
        if (f.required && v.isEmpty) return '${f.label} is required.';
        if (f.schoolPicker && f.required && !isRealSchoolName(v)) {
          return notASchoolMessage;
        }
        return f.parentProblem(v);
    }
  }

  void _back() {
    if (_busy || _index == 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      _forward = false;
      _error = null;
      _index--;
    });
  }

  Future<void> _next({bool skip = false}) async {
    final step = _steps[_index];
    if (skip && step.kind == _Kind.field) {
      _fields[step.field!.key]!.clear();
    }
    if (skip && step.kind == _Kind.photo) {
      _photo = null;
      _photoUrl = null;
    }
    if (!skip) {
      final problem = _problem();
      if (problem != null) {
        HapticFeedback.heavyImpact();
        setState(() => _error = problem);
        return;
      }
    }
    if (step.kind == _Kind.role && _role.isGated) {
      if (!await _checkAllowlist()) return;
    }
    HapticFeedback.lightImpact();
    if (_index == _steps.length - 1) {
      await _finish();
      return;
    }
    setState(() {
      _forward = true;
      _error = null;
      _index++;
    });
  }

  Future<bool> _checkAllowlist() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    bool? ok;
    try {
      ok = await allowlistRepository.isEligible(_role);
    } catch (_) {
      ok = null;
    }
    if (!mounted) return false;
    setState(() {
      _busy = false;
      if (ok != true) {
        _error = ok == null
            ? SummitRoleX.allowlistCheckFailedMessage
            : isAppleRelayEmail(
                authService.currentUser?.email ?? appState.profile?.email ?? '',
              )
            ? _hiddenEmailMessage
            : _role.notAllowedMessage;
      }
    });
    if (ok != true) HapticFeedback.heavyImpact();
    return ok == true;
  }

  Future<void> _pickPhoto() async {
    final bytes = await pickShrunkPhoto();
    if (bytes != null) await _upload(bytes);
  }

  LinkedInPhoto? get _linkedIn {
    final auth = authService;
    return auth is LinkedInPhoto && auth.supportsLinkedIn ? auth : null;
  }

  /// "Use my LinkedIn photo": connects LinkedIn first if it isn't yet.
  Future<void> _useLinkedIn() async {
    final linkedIn = _linkedIn!;
    if (linkedIn.hasLinkedIn) return _copyLinkedInPhoto();
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await linkedIn.connectLinkedIn();
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = e.message;
      });
    }
  }

  /// Back from LinkedIn, signed in as before and with LinkedIn connected.
  void _linkedInBack() {
    if (!_connecting || !mounted || !(_linkedIn?.hasLinkedIn ?? false)) return;
    setState(() => _connecting = false);
    _copyLinkedInPhoto();
  }

  Future<void> _copyLinkedInPhoto() async {
    final linkedIn = _linkedIn!;
    if (!linkedIn.hasLinkedInPhoto) {
      setState(
        () => _error = 'Your LinkedIn has no photo to use. Choose one instead.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    Uint8List? bytes;
    String? error;
    try {
      bytes = await linkedIn.fetchLinkedInPhoto();
    } on AuthFailure catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (bytes != null) await _upload(bytes);
  }

  Future<void> _upload(Uint8List bytes) async {
    final uid = authService.currentUser?.id ?? appState.profile?.id;
    if (uid == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _photo = bytes;
    });
    try {
      final url = await peopleRepository.uploadPhoto(
        'expert_photos',
        uid,
        bytes,
      );
      if (mounted) setState(() => _photoUrl = url);
      HapticFeedback.mediumImpact();
    } catch (_) {
      if (mounted) {
        setState(() {
          _photo = null;
          _error = "Couldn't upload that photo. Try again, or skip for now.";
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final user = authService.currentUser;
    final details = <String, dynamic>{
      for (final f in _asked)
        if ((_fields[f.key]?.text.trim() ?? '').isNotEmpty)
          f.key: _fields[f.key]!.text.trim(),
      if (_role == SummitRole.expert && _photoUrl != null)
        'photo_url': _photoUrl,
    };
    try {
      await appState.completeOnboarding(
        UserProfile(
          id: user?.id ?? appState.profile?.id ?? '',
          email: user?.email ?? appState.profile?.email ?? '',
          fullName: _name.text.trim(),
          role: _role,
          details: details,
        ),
      );
      HapticFeedback.heavyImpact();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save your profile. Please try again.';
      });
    }
  }

  /// A message about the last try goes away once they fix it.
  void _typed(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = _steps;
    final step = steps[_index];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusBarOver(theme),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _index == 0 || _busy ? null : _back,
                          icon: const Icon(Icons.arrow_back),
                          tooltip: 'Back',
                        ),
                        Expanded(
                          child: SignUpProgressBar(
                            role: _role,
                            stage: SignUpStage.questions,
                            question: _index,
                            grade: _fields['grade']?.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 360),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final incoming = child.key == ValueKey('step-$_index');
                        final dx = (_forward == incoming ? 1 : -1) * .25;
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: Offset(dx, 0),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey('step-$_index'),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                          children: [
                            ArchieSays(
                              text: _question(_index),
                              ready: _questionsReady,
                            ),
                            const SizedBox(height: 24),
                            _answer(step, theme),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Next to the button, so a long list can't hide it.
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ChunkyButton(
                          label: 'Continue',
                          busy: _busy,
                          onPressed: step.kind == _Kind.role && _picked == null
                              ? null
                              : _next,
                        ),
                        if (_optional)
                          TextButton(
                            onPressed: _busy ? null : () => _next(skip: true),
                            child: Text(
                              step.kind == _Kind.photo
                                  ? 'Skip for now'
                                  : 'Skip',
                            ),
                          )
                        else
                          TextButton(
                            onPressed: _busy ? null : appState.signOut,
                            child: const Text('Sign out'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _answer(_Step step, ThemeData theme) {
    switch (step.kind) {
      case _Kind.name:
        return TextField(
          controller: _name,
          onChanged: _typed,
          autofocus: _name.text.isEmpty,
          enabled: !_busy,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _next(),
          style: theme.textTheme.titleLarge,
          decoration: const InputDecoration(
            hintText: 'Your full name',
            border: OutlineInputBorder(),
          ),
        );
      case _Kind.role:
        return Column(
          children: [
            for (final r in RoleChoice.offered(organizer: _organizer))
              RoleChoice(
                role: r,
                selected: r == _picked,
                onTap: _busy
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _picked = r;
                          _error = null;
                          _syncFields();
                        });
                      },
              ),
            if (_picked == SummitRole.parentSpectator)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  SummitRoleX.spectatorAgesNote,
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        );
      case _Kind.photo:
        return Column(
          children: [
            GestureDetector(
              onTap: _busy ? null : _pickPhoto,
              child: Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  color: theme.colorScheme.primary.withValues(alpha: .1),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: .4),
                    width: 2,
                  ),
                  image: _photo == null
                      ? null
                      : DecorationImage(
                          image: MemoryImage(_photo!),
                          fit: BoxFit.cover,
                        ),
                ),
                child: _photo == null
                    ? Icon(
                        Icons.add_a_photo_outlined,
                        size: 44,
                        color: theme.colorScheme.primary,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _busy ? null : _pickPhoto,
              child: Text(_photo == null ? 'Choose a photo' : 'Change photo'),
            ),
            if (_linkedIn != null)
              TextButton.icon(
                onPressed: _busy ? null : _useLinkedIn,
                icon: const _LinkedInMark(),
                label: const Text('Use my LinkedIn photo'),
              ),
          ],
        );
      case _Kind.field:
        final f = step.field!;
        final c = _fields[f.key]!;
        if (f.gradePicker) {
          return GradePicker(
            field: f,
            controller: c,
            enabled: !_busy,
            onPicked: () => setState(() {}),
          );
        }
        if (f.schoolPicker) {
          return SchoolPicker(field: f, controller: c, enabled: !_busy);
        }
        return TextField(
          controller: c,
          onChanged: _typed,
          autofocus: c.text.isEmpty,
          enabled: !_busy,
          // A Return key that adds a line needs the multiline keyboard.
          keyboardType: f.lines > 1 ? TextInputType.multiline : f.keyboard,
          inputFormatters: f.inputFormatters,
          minLines: f.lines,
          maxLines: math.max(f.lines, f.key == 'bio' ? 10 : 1),
          textCapitalization: f.key == 'parent_name'
              ? TextCapitalization.words
              : f.keyboard == TextInputType.text
              ? TextCapitalization.sentences
              : TextCapitalization.none,
          textInputAction: f.lines > 1
              ? TextInputAction.newline
              : TextInputAction.done,
          onSubmitted: f.lines > 1 ? null : (_) => _next(),
          style: theme.textTheme.titleMedium,
          decoration: InputDecoration(
            labelText: f.label,
            hintText: f.hint ?? (f.hints.isEmpty ? null : f.hints.first),
            hintMaxLines: 3,
            helperText: f.helper,
            helperMaxLines: 4,
            border: const OutlineInputBorder(),
          ),
        );
    }
  }
}

/// Apple's Hide My Email can't be matched to the volunteer or organizer list.
const _hiddenEmailMessage =
    "Apple is hiding your email from us, so we can't check the list. Sign "
    'out, then continue with Google or with the email you gave the Summit '
    'team.';

/// LinkedIn's "in", drawn small beside the words.
class _LinkedInMark extends StatelessWidget {
  const _LinkedInMark();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF0A66C2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        'in',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontSize: 13,
          height: 1,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}
