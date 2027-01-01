import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/auth_service.dart';
import '../backend/service_locator.dart';
import '../models/people.dart';
import '../models/schools.dart';
import '../models/user_profile.dart';
import '../widgets/expert_linkedin.dart';
import '../widgets/grade_picker.dart';
import '../widgets/headshot_field.dart';
import '../widgets/school_picker.dart';

/// Profile → Edit profile: change the name and the role's sign-up answers
/// (phone, school, grade, expertise, bio…) without re-running onboarding. The
/// fields come from [UserProfile.formFields], so each role edits what
/// it was asked at sign-up, with the same required rules and notes. Changing
/// the role itself stays under "Change role".
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  /// This account's fields, including grade for student volunteers and
  /// ambassadors ([UserProfile.formFields]).
  late final List<ProfileField> _roleFields = appState.profile!.formFields;

  /// Those, plus a parent's details while the grade picked is 8th.
  List<ProfileField> get _fields =>
      askedFields(_roleFields, _fieldControllers['grade']?.text);
  late final _nameController = TextEditingController(
    text: appState.profile!.fullName,
  );
  late final Map<String, TextEditingController> _fieldControllers = {
    for (final f in [..._roleFields, ...parentFields])
      f.key: TextEditingController(
        text: '${appState.profile!.details[f.key] ?? ''}',
      ),
  };

  bool _busy = false;
  String? _error;

  bool get _expert => appState.profile!.role == SummitRole.expert;

  /// Only organizers change an expert's name once it is set
  /// (expert_name_lock.sql).
  late final bool _nameLocked =
      _expert && appState.profile!.fullName.trim().isNotEmpty;

  /// The expert's LinkedIn answer and headshot.
  late String? _linkedInVisible =
      switch ('${appState.profile!.details[linkedInVisibleKey] ?? ''}') {
        'yes' => 'yes',
        'no' => 'no',
        _ => null,
      };
  late final _linkedInUrl = TextEditingController(
    text: '${appState.profile!.details[linkedInUrlKey] ?? ''}',
  );
  late String? _photoUrl = appState.profile!.details['photo_url'] as String?;
  String? _linkedInError;

  @override
  void dispose() {
    _nameController.dispose();
    _linkedInUrl.dispose();
    for (final c in _fieldControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your name.');
      return;
    }
    for (final f in _fields) {
      if (f.required && _fieldControllers[f.key]!.text.trim().isEmpty) {
        setState(() => _error = '${f.label} is required.');
        return;
      }
      if (f.schoolPicker &&
          f.required &&
          !isRealSchoolName(_fieldControllers[f.key]!.text)) {
        setState(() => _error = notASchoolMessage);
        return;
      }
      final problem = f.parentProblem(_fieldControllers[f.key]!.text);
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
    }
    if (_expert) {
      final problem = linkedInProblem(
        _linkedInVisible,
        _linkedInUrl.text,
        mustChoose: false,
      );
      if (problem != null) {
        setState(() => _linkedInError = problem);
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final changes = answerChanges(_fields, (key) => _fieldControllers[key]!.text);
    if (_expert) {
      if (_linkedInVisible != null) {
        changes.addAll(linkedInAnswers(_linkedInVisible, _linkedInUrl.text));
      }
      if (_photoUrl != null) changes['photo_url'] = _photoUrl;
    }

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await appState.saveAnswers(changes, fullName: name);
      final uid = appState.profile?.id;
      if (_expert && _photoUrl != null && uid != null) {
        peopleRepository.removeOtherPhotos('expert_photos', uid, _photoUrl);
      }
      if (!mounted) return;
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Profile saved.')));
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
    final profile = appState.profile!;
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_expert) ...[
                    HeadshotField(
                      url: _photoUrl,
                      enabled: !_busy,
                      onPhoto: (url, _) => setState(() => _photoUrl = url),
                      onBusy: (busy) => setState(() => _busy = busy),
                      onError: (error) => setState(() => _error = error),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _nameController,
                    enabled: !_busy,
                    readOnly: _nameLocked,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: 'Full name',
                      border: const OutlineInputBorder(),
                      helperText: _nameLocked
                          ? 'Your name is shown on your expert profile, so '
                                'only the Summit team can change it. If it is '
                                'wrong, email support@ehsacademics.org.'
                          : null,
                      helperMaxLines: 3,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final f in _fields) ...[
                    if (f.gradePicker)
                      GradePicker(
                        field: f,
                        onPicked: () => setState(() {}),
                        controller: _fieldControllers[f.key]!,
                        enabled: !_busy,
                      )
                    else if (f.schoolPicker)
                      SchoolPicker(
                        field: f,
                        controller: _fieldControllers[f.key]!,
                        enabled: !_busy,
                      )
                    else
                      TextField(
                        controller: _fieldControllers[f.key],
                        enabled: !_busy,
                        keyboardType: f.keyboard,
                        inputFormatters: f.inputFormatters,
                        minLines: f.lines,
                        maxLines: f.lines,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: f.label,
                          hintText:
                              f.hint ??
                              (f.hints.isEmpty ? null : f.hints.first),
                          hintMaxLines: f.lines,
                          helperText: f.helper,
                          helperMaxLines: 3,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],
                  if (_expert) ...[
                    LinkedInChoiceField(
                      visible: _linkedInVisible,
                      onVisible: (v) => setState(() {
                        _linkedInVisible = v;
                        _linkedInError = null;
                      }),
                      url: _linkedInUrl,
                      error: _linkedInError,
                    ),
                    const SizedBox(height: 14),
                  ],
                  _ReadOnlyRow(label: 'Email', value: profile.email),
                  if (isAppleRelayEmail(profile.email))
                    Text(
                      'Apple made this address to hide yours. To sign in on '
                      'the website, enter it there and the code comes to your '
                      'real inbox.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  _ReadOnlyRow(
                    label: 'Role',
                    value: [
                      profile.role.label,
                      if (profile.volunteerSubtype != null)
                        profile.volunteerSubtype!.label,
                    ].join(' · '),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 16),
                    child: Text(
                      'Your email is tied to your account. To switch roles, '
                      'use Change role on your profile.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (_expert)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        'If something on your profile looks wrong, you can '
                        'always email support@ehsacademics.org.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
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

class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}
