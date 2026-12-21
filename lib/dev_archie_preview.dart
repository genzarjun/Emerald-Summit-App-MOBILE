// DEV ONLY, not part of the app: runs Archie's sign-up on the in-memory
// sample backend, so it can be tried for any role without making a real
// account. Pick a role on the first screen (and whether the sign-in gave a
// name); when sign-up ends, or you tap Sign out, you come back to that list.
//
//   flutter run -t lib/dev_archie_preview.dart
import 'package:flutter/material.dart';

import 'app_state.dart';
import 'backend/sample/sample_backend.dart';
import 'backend/service_locator.dart';
import 'models/user_profile.dart';
import 'screens/auth/archie_onboarding_screen.dart';
import 'screens/auth/beamentor_screen.dart';
import 'screens/auth/code_of_conduct_screen.dart';
import 'screens/auth/expert_tracks_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SampleBackend.register(getIt);
  await appState.loadCatalog();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: EmeraldTheme.light(),
      darkTheme: EmeraldTheme.dark(),
      home: const _Preview(),
    ),
  );
}

class _Preview extends StatefulWidget {
  const _Preview();

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  int _run = 0;

  /// On: as after Google or LinkedIn, which send the person's name.
  /// Off: as after an emailed code, which sends none.
  bool _nameFromSignIn = true;

  /// A brand-new account. [role] null means Archie asks for it, which the
  /// real app only does when no role was picked before sign-in.
  Future<void> _start(SummitRole? role) async {
    appState.pendingSignUpRole = role;
    appState.expertTrackPickPending = false;
    final fresh = UserProfile(
      id: 'archie-preview-${++_run}',
      email: 'preview@example.com',
      fullName: _nameFromSignIn ? 'Maya Chen' : '',
      role: role ?? SummitRole.participant,
      tracksCodeOfConduct: true,
    );
    // Seed the sample store so the sign-up's save keeps the server-side
    // flags, and the Code of Conduct shows after it like in the real app.
    await profileRepository.save(fresh);
    appState.profile = fresh;
    setState(() {});
  }

  void _reset() => setState(() => appState.profile = null);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        // Same order as the auth gate, up to the app itself.
        if (appState.profile == null) {
          return _RolePicker(
            onPick: _start,
            nameFromSignIn: _nameFromSignIn,
            onNameFromSignIn: (v) => setState(() => _nameFromSignIn = v),
          );
        }
        if (!appState.isOnboarded) {
          return ArchieOnboardingScreen(key: ValueKey(_run));
        }
        if (appState.needsCodeOfConduct) return const CodeOfConductScreen();
        // The demo account has no BeAMentor flag, so send experts through
        // it here; ticking it opens Pick your tracks, as in the real app.
        final p = appState.profile!;
        if (p.role == SummitRole.expert && p.beamentorSubmittedAt == null) {
          return const BeAMentorScreen();
        }
        if (appState.expertTrackPickPending && appState.isExpert) {
          return const ExpertTracksScreen();
        }
        return _Done(onRestart: _reset);
      },
    );
  }
}

class _RolePicker extends StatelessWidget {
  const _RolePicker({
    required this.onPick,
    required this.nameFromSignIn,
    required this.onNameFromSignIn,
  });

  final void Function(SummitRole?) onPick;
  final bool nameFromSignIn;
  final ValueChanged<bool> onNameFromSignIn;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Archie sign-up preview')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Signed in with Google or LinkedIn'),
            subtitle: const Text(
              'Fills in the name. Off is an emailed code, which has no name.',
            ),
            value: nameFromSignIn,
            onChanged: onNameFromSignIn,
          ),
          const SizedBox(height: 8),
          for (final r in SummitRole.values)
            Card(
              child: ListTile(
                title: Text(r.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onPick(r),
              ),
            ),
          Card(
            child: ListTile(
              title: const Text('Let Archie ask for the role'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onPick(null),
            ),
          ),
        ],
      ),
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.onRestart});

  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final p = appState.profile!;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Signed up as ${p.role.label}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'The real app opens Home here.\n${p.fullName} · ${p.details}',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onRestart,
                child: const Text('Try another role'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
