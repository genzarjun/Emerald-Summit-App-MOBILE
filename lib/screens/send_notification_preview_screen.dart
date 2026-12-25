import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/broadcast.dart';
import '../widgets/broadcast_previews.dart';
import '../widgets/type_to_confirm_dialog.dart';

/// The last stop before a notification goes to everyone: what it looks like,
/// a test copy to yourself, and Send. Pops with the [BroadcastRecord] once
/// it's sent.
class SendNotificationPreviewScreen extends StatefulWidget {
  const SendNotificationPreviewScreen({
    super.key,
    required this.id,
    required this.draft,
    required this.status,
  });

  final String id;
  final BroadcastDraft draft;
  final BroadcastStatus status;

  @override
  State<SendNotificationPreviewScreen> createState() =>
      _SendNotificationPreviewScreenState();
}

class _SendNotificationPreviewScreenState
    extends State<SendNotificationPreviewScreen> {
  bool _sending = false;
  bool _testing = false;

  BroadcastDraft get _draft => widget.draft;
  bool get _busy => _sending || _testing;
  bool get _pushBlocked => _draft.channel.hasPush && !widget.status.pushEnabled;

  static String _count(int n) => '$n ${n == 1 ? 'person' : 'people'}';
  String get _people => _count(widget.status.emailCount);
  String get _phones => _count(widget.status.pushCount);

  void _say(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _sendTest() async {
    setState(() => _testing = true);
    String message;
    try {
      message = 'Test sent to ${await broadcastsRepository.sendTest(_draft)}';
    } on BroadcastException catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    setState(() => _testing = false);
    _say(message);
  }

  Future<void> _send() async {
    final confirmed = await confirmByTypingName(
      context,
      title: 'Send to everyone?',
      message: switch (_draft.channel) {
        BroadcastChannel.email =>
          "This emails $_people now. It can't be taken back.",
        BroadcastChannel.push =>
          "This sends a push to $_phones now. It can't be taken back.",
        BroadcastChannel.both =>
          'This emails $_people and sends a push to $_phones now. '
              "It can't be taken back.",
      },
      name: _draft.confirmText,
      matches: typedOut,
      allowPaste: false,
      confirmLabel: 'Send',
    );
    if (!confirmed || !mounted) return;
    setState(() => _sending = true);
    try {
      final record = await broadcastsRepository.send(widget.id, _draft);
      if (mounted) Navigator.of(context).pop(record);
    } on BroadcastException catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      _say(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final name = appState.userName;
    final push = PushPreview(
      title: fillBroadcastName(_draft.pushTitle, name),
      body: fillBroadcastName(_draft.pushBody, name),
    );
    return PopScope(
      canPop: !_sending,
      child: Scaffold(
        appBar: AppBar(title: const Text('Preview')),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_draft.channel.hasPush)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    push,
                    const SizedBox(height: 12),
                    Text(
                      '$_phones will get this on their phone. '
                      '${_count(widget.status.bellCount)} will see it in '
                      "the app's notifications.",
                      style: muted,
                    ),
                  ],
                ),
              ),
            if (_draft.channel.hasEmail) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fillBroadcastName(_draft.subject, name),
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text("Emerald Summit '27 App to $_people", style: muted),
                  ],
                ),
              ),
              Expanded(
                child: EmailHtmlPreview(
                  html: renderBroadcastEmail(_draft.html, name),
                ),
              ),
            ] else
              const Spacer(),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_pushBlocked)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _draft.channel == BroadcastChannel.both
                          ? 'Push notifications are off for now. To send the '
                                'email by itself, go back and choose Email.'
                          : 'Push notifications are off for now.',
                      style: muted,
                    ),
                  ),
                if (_draft.channel.hasEmail) ...[
                  OutlinedButton(
                    onPressed: _busy ? null : _sendTest,
                    child: Text(
                      _testing ? 'Sending a test…' : 'Email me a test',
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: _busy || _pushBlocked ? null : _send,
                  child: Text(_sending ? 'Sending…' : 'Send to everyone'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
