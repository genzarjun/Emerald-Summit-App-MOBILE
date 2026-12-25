import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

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

/// Wraps the app for a signed-in person, who sees a short, friendly note once:
/// what the privacy policy is, and one button to agree to it and its emails.
/// It has no Sign out or X, on purpose, so nobody is scared off or skips it.
/// Saved on the account, like the website's `AgreementPopup`, so it is asked
/// once across both.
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
          title: const Text('Our Privacy Policy'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'It explains what information we collect and how we look '
                'after it. By continuing, you agree to our Privacy Policy '
                'and $agreementEmails.',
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
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Agree and continue'),
            ),
          ],
        ),
      ),
    );
    if (agreed != true) return;
    try {
      await peopleRepository.setAuthFlag(
        privacyAgreementKey,
        DateTime.now().toUtc().toIso8601String(),
      );
    } catch (_) {
      // Not saved: asked again the next time the app opens.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
