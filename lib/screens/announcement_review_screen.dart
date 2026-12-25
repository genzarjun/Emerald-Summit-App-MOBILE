import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../backend/service_locator.dart';
import '../models/broadcast.dart';
import '../models/models.dart';
import '../widgets/broadcast_previews.dart';
import '../widgets/type_to_confirm_dialog.dart';

/// The last stop before an announcement goes out: how many people get it by
/// email, as a push and in the app, how the push and the email look (with a
/// test email to yourself), and the post. A post to everyone also asks for its subject to be typed out. Pops
/// with true to post.
class AnnouncementReviewScreen extends StatefulWidget {
  const AnnouncementReviewScreen({
    super.key,
    required this.title,
    required this.body,
    required this.audience,
    required this.pinned,
    this.attachments = const [],
  });

  final String title;
  final String body;

  /// Null means everyone.
  final Discipline? audience;
  final bool pinned;
  final List<({String name, Uint8List bytes})> attachments;

  @override
  State<AnnouncementReviewScreen> createState() =>
      _AnnouncementReviewScreenState();
}

class _AnnouncementReviewScreenState extends State<AnnouncementReviewScreen> {
  AnnouncementReview? _review;
  bool _failed = false;
  bool _testing = false;

  List<String> get _fileNames => [for (final a in widget.attachments) a.name];

  bool get _everyone => widget.audience == null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final review = await announcementsRepository.review(
        title: widget.title,
        body: widget.body,
        disciplineId: widget.audience?.id,
        attachmentNames: _fileNames,
      );
      if (mounted) setState(() => _review = review);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _sendTest() async {
    setState(() => _testing = true);
    String message;
    try {
      final address = await announcementsRepository.emailTest(
        title: widget.title,
        body: widget.body,
        disciplineId: widget.audience?.id,
        attachmentNames: _fileNames,
      );
      message = 'Test sent to $address';
    } on BroadcastException catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    setState(() => _testing = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static String _count(int n) => '$n ${n == 1 ? 'person' : 'people'}';

  Future<void> _post(AnnouncementReview review) async {
    if (_everyone) {
      final confirmed = await confirmByTypingName(
        context,
        title: 'Post to everyone?',
        message:
            'This emails ${_count(review.emails)}, sends a phone notification '
            'to ${_count(review.phones)} and shows in the app for '
            '${_count(review.people)}.',
        name: widget.title,
        matches: typedOut,
        allowPaste: false,
        confirmLabel: 'Post',
      );
      if (!confirmed) return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final review = _review;
    return Scaffold(
      appBar: AppBar(title: const Text('Review announcement')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          _reachCard(theme),
          const SizedBox(height: 24),
          if (review != null && review.people > 0) ...[
            Text('The phone notification', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            PushPreview(title: review.pushTitle, body: review.pushBody),
            const SizedBox(height: 24),
            if (review.emails > 0) ...[
              _emailPreview(theme, review),
              const SizedBox(height: 24),
            ],
            Text('In the app', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
          ],
          Text(widget.title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            [
              appState.userName,
              'To ${widget.audience?.name ?? 'everyone'}',
              if (widget.pinned) 'Pinned to top',
            ].where((s) => s.isNotEmpty).join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.body,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
          ),
          for (final a in widget.attachments)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: contentTypeForFileName(a.name).startsWith('image/')
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(a.bytes, semanticLabel: a.name),
                    )
                  : Row(
                      children: [
                        const Icon(Icons.insert_drive_file_outlined),
                        const SizedBox(width: 12),
                        Expanded(child: Text(a.name)),
                      ],
                    ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Keep editing'),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: review == null || _testing
                    ? null
                    : () => _post(review),
                child: Text('Post to ${widget.audience?.name ?? 'everyone'}'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emailPreview(ThemeData theme, AnnouncementReview review) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('The email', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Subject: ${review.subject}\nEach person sees their own first name.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          height: MediaQuery.sizeOf(context).height * 0.45,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: EmailHtmlPreview(html: review.html, scrollsInPage: true),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _testing ? null : _sendTest,
          child: Text(_testing ? 'Sending a test…' : 'Email me a test'),
        ),
      ],
    );
  }

  Widget _reachCard(ThemeData theme) {
    final reach = _review;
    final colors = theme.colorScheme;
    final Widget child;
    if (_failed) {
      child = Row(
        children: [
          const Expanded(
            child: Text("Couldn't check how many people this goes to."),
          ),
          TextButton(onPressed: _load, child: const Text('Try again')),
        ],
      );
    } else if (reach == null) {
      child = const Text('Checking how many people this goes to…');
    } else {
      child = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            reach.emails == 0
                ? "This won't email anyone"
                : 'This will email ${_count(reach.emails)}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            reach.phones == 0
                ? "It won't send a phone notification to anyone, because nobody "
                      'it goes to has them set up yet.'
                : '${_count(reach.phones)} will get a phone notification right '
                      "away. That can't be taken back.",
          ),
          const SizedBox(height: 6),
          Text(
            '${_count(reach.people)} will see it in the app and on the website.',
          ),
          if (reach.emails > 0) ...[
            const SizedBox(height: 6),
            Text(
              'The email goes out about 2 minutes after you post. Until then '
              'you can still ${appState.isAdmin ? 'edit or delete' : 'edit'} '
              'the post.',
            ),
          ],
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }
}
