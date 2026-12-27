import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/auth_service.dart';
import '../backend/repositories.dart';
import '../backend/service_locator.dart';
import '../models/people.dart';

/// Delete account, in two steps like the website: what goes, then typing the
/// account's email to unlock the button. Calls `delete_my_account()`, signs
/// out and says "Your account was deleted."
///
/// With [askFuturePrograms], students and experts also choose whether EAF
/// keeps their contact details. Not ticked means EAF takes them off its list.
Future<void> confirmDeleteAccount(
  BuildContext context, {
  bool askFuturePrograms = kFutureProgramsChoice,
}) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final asks =
      askFuturePrograms && (appState.profile?.isStudentOrExpert ?? false);
  var futurePrograms = false;
  final first = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      Widget point(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('•  '),
            Expanded(child: Text(text)),
          ],
        ),
      );
      return AlertDialog(
        scrollable: true,
        title: const Text('Delete your account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This deletes your Summit account for good, on the '
              "website and the app. It can't be undone.",
            ),
            const SizedBox(height: 6),
            point('Your profile and QR pass are deleted.'),
            point(
              'You are taken off every track on your day and any team '
              'you are on.',
            ),
            point('To come back, you sign up again.'),
            if (asks) ...[
              const SizedBox(height: 12),
              StatefulBuilder(
                builder: (_, setState) => CheckboxListTile(
                  value: futurePrograms,
                  onChanged: (v) => setState(() => futurePrograms = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  horizontalTitleGap: 4,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    futureProgramsLabel,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, delete my account'),
          ),
        ],
      );
    },
  );
  if (first != true || !context.mounted) return;
  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ConfirmByEmail(futurePrograms: futurePrograms),
  );
  if (deleted != true) return;
  await appState.signOut();
  navigator.popUntil((route) => route.isFirst);
  messenger.showSnackBar(
    const SnackBar(content: Text('Your account was deleted.')),
  );
}

class _ConfirmByEmail extends StatefulWidget {
  const _ConfirmByEmail({required this.futurePrograms});

  final bool futurePrograms;

  @override
  State<_ConfirmByEmail> createState() => _ConfirmByEmailState();
}

class _ConfirmByEmailState extends State<_ConfirmByEmail> {
  final _typed = TextEditingController();
  bool _busy = false;
  String? _error;

  String get _email => (appState.profile?.email ?? '').trim();

  /// What unlocks the button: their email, or DELETE when Apple made up a
  /// long one to hide it.
  String get _toType => isAppleRelayEmail(_email) ? 'DELETE' : _email;

  bool get _matches =>
      _toType.isNotEmpty &&
      _typed.text.trim().toLowerCase() == _toType.toLowerCase();

  bool get _usesApple {
    final auth = authService;
    return auth is AppleSignIn &&
        auth.supportsAppleSignIn &&
        auth.hasAppleSignIn;
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uid = appState.profile?.id;
      final auth = authService;
      if (_usesApple && auth is AppleSignIn) await auth.disconnectApple();
      await peopleRepository.deleteMyAccount(
        futurePrograms: widget.futurePrograms,
      );
      // The headshot is public, so take it down too, but only once the
      // account is really gone. The session token still works for this
      // call. Team photos stay, since the Team page is the organizers'.
      if (uid != null && uid.isNotEmpty) {
        await peopleRepository.removeOtherPhotos('expert_photos', uid, null);
      }
      if (mounted) Navigator.pop(context, true);
    } on AccountDeleteException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't delete your account. Nothing was changed.";
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Delete account forever'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _toType == _email
                ? 'To confirm, type your email: $_email'
                : 'To confirm, type DELETE.',
          ),
          if (_usesApple) ...[
            const SizedBox(height: 8),
            Text(
              'Apple will ask you to sign in once more, to disconnect your '
              'Apple Account.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _typed,
            autofocus: true,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: _toType == _email ? 'Your email' : 'DELETE',
            ),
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
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: _matches && !_busy ? _delete : null,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Delete account forever'),
        ),
      ],
    );
  }
}
