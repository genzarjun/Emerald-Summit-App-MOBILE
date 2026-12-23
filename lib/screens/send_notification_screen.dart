import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../backend/repositories.dart';
import '../backend/service_locator.dart';
import '../models/broadcast.dart';
import '../models/models.dart';
import '../widgets/broadcast_previews.dart';
import 'send_notification_preview_screen.dart';

/// Profile → Send a notification (admins): an email from pasted HTML, a push,
/// or both, to everyone in the app. Sending is on the next screen, under the
/// preview, so nothing goes out unseen. Pushes stay off until the server says
/// otherwise ([BroadcastStatus.pushEnabled]).
class SendNotificationScreen extends StatefulWidget {
  const SendNotificationScreen({super.key});

  @override
  State<SendNotificationScreen> createState() => _SendNotificationScreenState();
}

class _SendNotificationScreenState extends State<SendNotificationScreen> {
  final _subject = TextEditingController();
  final _html = TextEditingController();
  final _pushTitle = TextEditingController();
  final _pushBody = TextEditingController();

  var _channel = BroadcastChannel.email;
  BroadcastStatus? _status;
  String? _loadError;
  String? _error;
  String? _finishing;

  // The same content keeps its id, so sending again after a lost connection
  // can't email anyone twice.
  String _id = newUuid();
  String? _idContent;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _subject.dispose();
    _html.dispose();
    _pushTitle.dispose();
    _pushBody.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final status = await broadcastsRepository.fetchStatus();
      if (mounted) setState(() => _status = status);
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = "Couldn't load this page. Try again.");
      }
    }
  }

  String? _problem(BroadcastDraft d) {
    if (d.channel.hasEmail) {
      if (d.subject.isEmpty) return 'Add a subject.';
      if (d.html.isEmpty) return "Paste the email's HTML.";
      if (!RegExp(r'<[a-zA-Z!]').hasMatch(d.html)) {
        return "That isn't HTML. Paste the whole code, tags included.";
      }
    }
    if (d.channel.hasPush) {
      if (d.pushTitle.isEmpty) return 'Add a push title.';
      if (d.pushBody.isEmpty) return 'Add a push message.';
    }
    if (d.toMap().values.any(hasBrokenPlaceholder)) {
      return 'Check the curly brackets. They should read {first name}, {name} '
          'or {unsubscribe}.';
    }
    return null;
  }

  Future<void> _openPreview(BroadcastStatus status) async {
    final draft = BroadcastDraft(
      channel: _channel,
      subject: _subject.text.trim(),
      html: _html.text.trim(),
      pushTitle: _pushTitle.text.trim(),
      pushBody: _pushBody.text.trim(),
    );
    final problem = _problem(draft);
    setState(() => _error = problem);
    if (problem != null) return;

    final content = jsonEncode(draft.toMap());
    if (_idContent != null && _idContent != content) _id = newUuid();
    _idContent = content;

    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final sent = await Navigator.of(context).push<BroadcastRecord>(
      MaterialPageRoute(
        builder: (_) => SendNotificationPreviewScreen(
          id: _id,
          draft: draft,
          status: status,
        ),
      ),
    );
    if (!mounted) return;
    if (sent != null) {
      for (final c in [_subject, _html, _pushTitle, _pushBody]) {
        c.clear();
      }
      _id = newUuid();
      _idContent = null;
      messenger.showSnackBar(SnackBar(content: Text(sent.summary)));
    }
    await _load();
  }

  Future<void> _finish(BroadcastRecord record) async {
    setState(() => _finishing = record.id);
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      message = (await broadcastsRepository.finish(record.id)).summary;
    } on BroadcastException catch (e) {
      message = e.message;
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
    if (!mounted) return;
    setState(() => _finishing = null);
    await _load();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty && mounted) {
      setState(() => _html.text = text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      appBar: AppBar(title: const Text('Send a notification')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          const _Caution(),
          const SizedBox(height: 20),
          if (_loadError != null) ...[
            Text(_loadError!, textAlign: TextAlign.center),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ] else if (status == null)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            ..._form(context, status),
        ],
      ),
    );
  }

  List<Widget> _form(BuildContext context, BroadcastStatus status) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return [
      SegmentedButton<BroadcastChannel>(
        showSelectedIcon: false,
        segments: [
          for (final c in BroadcastChannel.values)
            ButtonSegment(value: c, label: Text(c.label)),
        ],
        selected: {_channel},
        onSelectionChanged: (s) => setState(() {
          _channel = s.first;
          _error = null;
        }),
      ),
      const SizedBox(height: 20),
      if (_channel.hasEmail) ...[
        TextField(
          controller: _subject,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Email subject',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _html,
          minLines: 6,
          maxLines: 10,
          autocorrect: false,
          enableSuggestions: false,
          smartQuotesType: SmartQuotesType.disabled,
          smartDashesType: SmartDashesType.disabled,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Email HTML',
            hintText: 'Paste the HTML here',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _paste,
            icon: const Icon(Icons.content_paste, size: 18),
            label: const Text('Paste HTML'),
          ),
        ),
        Text(
          '{first name} becomes each person\'s first name. The Summit email '
          'design and an Unsubscribe link are added, unless you paste a whole '
          'page that has its own.',
          style: muted,
        ),
        const SizedBox(height: 20),
      ],
      if (_channel.hasPush) ...[
        if (!status.pushEnabled) ...[
          Row(
            children: [
              Icon(
                Icons.notifications_off_outlined,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  "Push notifications are off for now. You can write one and "
                  "see it, but you can't send it.",
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          controller: _pushTitle,
          maxLength: 100,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Push title',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _pushBody,
          minLines: 2,
          maxLines: 5,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Push message',
            helperText:
                'Plain text and emoji only. Keep it to a sentence or two.',
            helperMaxLines: 2,
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: Listenable.merge([_pushTitle, _pushBody]),
          builder: (context, _) => PushPreview(
            title: fillBroadcastName(_pushTitle.text, appState.userName),
            body: fillBroadcastName(_pushBody.text, appState.userName),
          ),
        ),
        const SizedBox(height: 20),
      ],
      if (_error != null) ...[
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        const SizedBox(height: 12),
      ],
      FilledButton(
        onPressed: () => _openPreview(status),
        child: const Text('Preview'),
      ),
      if (status.history.isNotEmpty) ...[
        const SizedBox(height: 32),
        Text('Sent', style: theme.textTheme.titleMedium),
        for (final r in status.history)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(r.title),
            subtitle: Text(
              [
                [formatDay(r.createdAt), ?r.senderName].join(', '),
                r.summary,
              ].join('\n'),
            ),
            trailing: r.waiting == 0
                ? null
                : TextButton(
                    onPressed: _finishing == null ? () => _finish(r) : null,
                    child: Text(
                      _finishing == r.id ? 'Sending…' : 'Finish sending',
                    ),
                  ),
          ),
      ],
    ];
  }
}

class _Caution extends StatelessWidget {
  const _Caution();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: colors.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'CAUTION: NOTIFICATIONS FROM THIS PAGE CAN BE SENT TO ANYONE IN '
              "THE APP. ONCE SENT, THEY CAN'T BE TAKEN BACK.",
              style: TextStyle(
                color: colors.onErrorContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
