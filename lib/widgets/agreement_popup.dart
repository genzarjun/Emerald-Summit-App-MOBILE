import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/people.dart';

/// Opens the policy on the website.
Future<void> openPrivacyPolicy(BuildContext context) async {
  final ok = await launchUrl(
    Uri.parse(privacyPolicyUrl),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('The policy is at $privacyPolicyUrl')),
    );
  }
}

/// Wraps the app for a signed-in person. Before going on they agree to the
/// privacy policy and its emails: "I agree" or Sign out, with no other way to
/// close it. Saved on the account, like the website's `AgreementPopup`, so it
/// is asked once across both.
///
/// It asks only after the account itself has been read and has no answer, so
/// a bad connection never locks anyone out of their schedule or check-in pass.
class AgreementGate extends StatefulWidget {
  const AgreementGate({
    super.key,
    required this.child,
    this.policyPublished = kPrivacyPolicyPublished,
  });

  final Widget child;
  final bool policyPublished;

  @override
  State<AgreementGate> createState() => _AgreementGateState();
}

class _AgreementGateState extends State<AgreementGate> {
  bool get _agreed =>
      peopleRepository.authMetadata[privacyAgreementKey] != null;

  @override
  void initState() {
    super.initState();
    if (widget.policyPublished) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
    }
  }

  Future<void> _ask() async {
    if (_agreed) return;
    try {
      await peopleRepository.refreshAuthMetadata();
    } catch (_) {
      return; // Offline: asked the next time the app opens.
    }
    if (!mounted || _agreed) return;
    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          scrollable: true,
          title: const Text('Before you go on'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'To use Emerald Summit, you need to agree to our Privacy '
                'Policy and $agreementEmails.',
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => openPrivacyPolicy(ctx),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Read the Privacy Policy'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Sign out'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('I agree'),
            ),
          ],
        ),
      ),
    );
    if (agreed == false) {
      await appState.signOut();
    } else if (agreed == true) {
      try {
        await peopleRepository.setAuthFlag(
          privacyAgreementKey,
          DateTime.now().toUtc().toIso8601String(),
        );
      } catch (_) {
        // Not saved: asked again the next time the app opens.
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
