import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import '../../models/people.dart';
import '../../models/user_profile.dart';
import '../../widgets/sign_up_progress.dart';
import '../edit_profile_screen.dart';

/// The expert's step after the Guest Expert Policy: apply for BeAMentor
/// clearance (a Dublin Unified requirement), then tick that it was
/// submitted. Ticking gives full access and approves the expert; a banner
/// then waits for an organizer to verify it. Next comes Pick your tracks.
/// Website: `src/pages/BeAMentorPage.tsx`.
class BeAMentorScreen extends StatefulWidget {
  const BeAMentorScreen({super.key});

  static const contactEmail = 'contact@ehsacademics.org';

  @override
  State<BeAMentorScreen> createState() => _BeAMentorScreenState();
}

class _BeAMentorScreenState extends State<BeAMentorScreen> {
  final _boxKey = GlobalKey();
  bool _submitted = false;
  bool _busy = false;
  String? _error;

  Future<void> _open(String url) async {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Couldn't open that link.")));
    }
  }

  void _skipToBox() {
    final box = _boxKey.currentContext;
    if (box != null) {
      Scrollable.ensureVisible(
        box,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _continue() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await appState.markBeamentorSubmitted();
      // The auth gate moves on once the profile shows the tick. If it still
      // doesn't (the re-read failed), they can press it again.
      if (!mounted || !appState.needsBeamentor) return;
      setState(() {
        _busy = false;
        _error = "Couldn't save that. Check your connection and try again.";
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = "Couldn't save that. Check your connection and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dim = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      height: 1.45,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expert'),
        // Back to their details, to fix one before applying.
        leading: IconButton(
          tooltip: 'Back to your details',
          icon: const Icon(Icons.arrow_back),
          onPressed: _busy
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const EditProfileScreen(),
                  ),
                ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                const SignUpProgressBar(
                  role: SummitRole.expert,
                  stage: SignUpStage.beamentor,
                ),
                const SizedBox(height: 16),
                Text(
                  'BeAMentor clearance',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Dublin Unified School District requires every adult '
                  'volunteer on campus to be cleared through BeAMentor, and '
                  'that includes Summit experts. Apply now so you are cleared '
                  'before the Summit.',
                  style: dim,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: scheme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Been a Summit expert before?',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(beamentorPastExpert, style: dim),
                      TextButton(
                        onPressed: _skipToBox,
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: const Text('Skip to the box'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 12),
                Text('How to apply', style: theme.textTheme.titleLarge),
                const SizedBox(height: 12),
                for (var i = 0; i < beamentorSteps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: scheme.primary.withValues(
                            alpha: 0.15,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            beamentorSteps[i],
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          beamentorTiming,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => _open(beamentorUrl),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Open BeAMentor'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _open(beamentorGuideUrl),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Step-by-step guide with screenshots'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () =>
                      _open('mailto:${BeAMentorScreen.contactEmail}'),
                  icon: const Icon(Icons.mail_outline, size: 18),
                  label: const Text(
                    'Questions? ${BeAMentorScreen.contactEmail}',
                  ),
                ),
                const SizedBox(height: 20),
                const Divider(),
                const SizedBox(height: 12),
                Text(
                  'When you are done',
                  key: _boxKey,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  'Come back here and tick the box. If you applied for a past '
                  'Summit, tick it now. You can use the app straight away, and '
                  'a Summit organizer will verify your expert profile.',
                  style: dim,
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: _submitted,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _submitted = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(beamentorCheckbox),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _submitted && !_busy ? _continue : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Continue'),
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
    );
  }
}
