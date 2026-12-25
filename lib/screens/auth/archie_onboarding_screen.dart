import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_state.dart';
import '../../backend/service_locator.dart';
import '../../models/archie_questions.dart';
import '../../models/schools.dart';
import '../../models/user_profile.dart';
import '../../widgets/grade_picker.dart';
import '../../widgets/school_picker.dart';
import '../../widgets/sign_up_progress.dart';
import '../team_profile_screen.dart' show pickShrunkPhoto;

/// Turns the Archie sign-up on. False falls back to the two-page form in
/// `onboarding_screen.dart`.
const kArchieSignUpEnabled = true;

/// One question on its own screen.
class _Step {
  const _Step.name() : kind = _Kind.name, field = null;
  const _Step.role() : kind = _Kind.role, field = null;
  const _Step.field(ProfileField this.field) : kind = _Kind.field;
  const _Step.photo() : kind = _Kind.photo, field = null;

  final _Kind kind;
  final ProfileField? field;
}

enum _Kind { name, role, field, photo }

/// First-run sign-up with Archie asking one question per screen, like the
/// step-by-step sign-ups in Duolingo or Amazon: a progress bar up top,
/// Archie and a speech bubble with the question, one answer, and a big
/// Continue. Optional questions can be skipped. Same answers and saving as
/// [OnboardingScreen]; Change role still uses that form.
class ArchieOnboardingScreen extends StatefulWidget {
  const ArchieOnboardingScreen({super.key});

  @override
  State<ArchieOnboardingScreen> createState() => _ArchieOnboardingScreenState();
}

class _ArchieOnboardingScreenState extends State<ArchieOnboardingScreen> {
  final _name = TextEditingController();
  late SummitRole _role;
  late final bool _askRole;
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

  @override
  void initState() {
    super.initState();
    // A saved name first, else the one Google or LinkedIn gave at sign-in.
    final saved = appState.profile?.fullName.trim() ?? '';
    _name.text = saved.isNotEmpty ? saved : authService.currentUser?.name ?? '';
    final pending = appState.pendingSignUpRole;
    _role = pending ?? appState.profile?.role ?? SummitRole.participant;
    _askRole = pending == null;
    _syncFields();
    _questionsWait = Timer(const Duration(seconds: 1), () {
      setState(() => _questionsReady = true);
    });
    _loadQuestions();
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
    const _Step.name(),
    if (_askRole) const _Step.role(),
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
    return index == 1 && _first.isNotEmpty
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
            : _role.notAllowedMessage;
      }
    });
    if (ok != true) HapticFeedback.heavyImpact();
    return ok == true;
  }

  Future<void> _pickPhoto() async {
    final uid = authService.currentUser?.id ?? appState.profile?.id;
    if (uid == null) return;
    final bytes = await pickShrunkPhoto();
    if (bytes == null || !mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = _steps;
    final step = steps[_index];
    return Scaffold(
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
                          askRole: _askRole,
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
                      final incoming =
                          child.key == ValueKey('step-$_index-${_role.id}');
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
                      key: ValueKey('step-$_index-${_role.id}'),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                        children: [
                          _ArchieSays(
                            text: _question(_index),
                            ready: _questionsReady,
                          ),
                          const SizedBox(height: 24),
                          _answer(step, theme),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ],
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
                      FilledButton(
                        onPressed: _busy ? null : () => _next(),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(54),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                ),
                              )
                            : const Text('Continue'),
                      ),
                      if (_optional)
                        TextButton(
                          onPressed: _busy ? null : () => _next(skip: true),
                          child: Text(
                            step.kind == _Kind.photo ? 'Skip for now' : 'Skip',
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
    );
  }

  Widget _answer(_Step step, ThemeData theme) {
    switch (step.kind) {
      case _Kind.name:
        return TextField(
          controller: _name,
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
            for (final r in SummitRole.values)
              _RoleChoice(
                role: r,
                selected: r == _role,
                onTap: _busy
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _role = r;
                          _error = null;
                          _syncFields();
                        });
                      },
              ),
            if (_role == SummitRole.parentSpectator)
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

/// Archie with a speech bubble. Archie hops in and breathes; the question
/// types itself out.
class _ArchieSays extends StatefulWidget {
  const _ArchieSays({required this.text, required this.ready});
  final String text;

  /// False holds the typing back while the words load.
  final bool ready;

  @override
  State<_ArchieSays> createState() => _ArchieSaysState();
}

class _ArchieSaysState extends State<_ArchieSays>
    with TickerProviderStateMixin {
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  )..forward();
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat(reverse: true);
  late final AnimationController _type = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    if (widget.ready) _startTyping();
  }

  @override
  void didUpdateWidget(_ArchieSays old) {
    super.didUpdateWidget(old);
    if (widget.ready && !old.ready) _startTyping();
  }

  void _startTyping() {
    _type.duration = Duration(milliseconds: 18 * widget.text.length + 200);
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (mounted) _type.forward();
    });
  }

  @override
  void dispose() {
    _hop.dispose();
    _breathe.dispose();
    _type.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        AnimatedBuilder(
          animation: Listenable.merge([_hop, _breathe]),
          builder: (context, child) {
            if (still) return child!;
            final h = Curves.elasticOut.transform(_hop.value);
            final b = Curves.easeInOut.transform(_breathe.value);
            return Transform.translate(
              offset: Offset(0, (1 - h) * 24 - b * 3),
              child: Transform.scale(
                scale: .85 + .15 * h + b * .02,
                alignment: Alignment.bottomCenter,
                child: child,
              ),
            );
          },
          child: Image.asset(
            'assets/branding/archie.png',
            width: 104,
            height: 104,
            semanticLabel: 'Archie',
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 30),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomRight: Radius.circular(18),
                bottomLeft: Radius.circular(4),
              ),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: AnimatedBuilder(
              animation: _type,
              builder: (context, _) {
                final n = still
                    ? widget.text.length
                    : (widget.text.length * _type.value).round();
                // Lay out the whole text so the bubble doesn't grow as it
                // types; the rest is drawn clear.
                return Text.rich(
                  TextSpan(
                    style: theme.textTheme.titleMedium?.copyWith(
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                    children: [
                      TextSpan(text: widget.text.substring(0, n)),
                      TextSpan(
                        text: widget.text.substring(n),
                        style: const TextStyle(color: Colors.transparent),
                      ),
                    ],
                  ),
                  semanticsLabel: widget.text,
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _RoleChoice extends StatelessWidget {
  const _RoleChoice({
    required this.role,
    required this.selected,
    required this.onTap,
  });

  final SummitRole role;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedScale(
        scale: selected ? 1 : .98,
        duration: const Duration(milliseconds: 180),
        child: Material(
          color: selected
              ? scheme.primaryContainer.withValues(alpha: .45)
              : scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1.2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    role.icon,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(role.label, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          role.blurb,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.check_circle, color: scheme.primary),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
