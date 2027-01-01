import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../models/schools.dart';
import '../../models/user_profile.dart';
import '../../widgets/school_picker.dart';

/// Shown by the auth gate when a participant or spectator has no real school
/// on file (an account from before school was required, or "." typed in
/// Other). Website: the Add your school step in `ProfileSetupPage.tsx`.
class SchoolRequiredScreen extends StatefulWidget {
  const SchoolRequiredScreen({super.key});

  @override
  State<SchoolRequiredScreen> createState() => _SchoolRequiredScreenState();
}

class _SchoolRequiredScreenState extends State<SchoolRequiredScreen> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!isRealSchoolName(_controller.text)) {
      setState(
        () => _error = _controller.text.trim().isEmpty
            ? 'Please pick your school.'
            : notASchoolMessage,
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await appState.saveSchool(_controller.text);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save your school. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final role = appState.profile?.role ?? SummitRole.participant;
    final field = role.onboardingFields.firstWhere((f) => f.key == 'school');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add your school'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${appState.profile?.role == SummitRole.parentSpectator ? 'Spectators' : 'Participants'} '
                    'tell us their school. Pick it from the list, or choose '
                    'Other and type its full name.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  SchoolPicker(
                    field: field,
                    controller: _controller,
                    enabled: !_busy,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save and continue'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : appState.signOut,
                    child: const Text('Sign out'),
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
