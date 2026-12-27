import 'package:flutter/material.dart';

import '../backend/repositories.dart';
import '../backend/service_locator.dart';
import '../models/models.dart';

/// Report on an expert's card, a Summit Team card and a team project. Google
/// Play asks for it on anything other people wrote. Opens a sheet asking why;
/// the report goes to the Summit team as a ticket (content_reports_setup.sql).
class ReportButton extends StatelessWidget {
  const ReportButton({
    super.key,
    required this.title,
    required this.target,
    this.label = 'Report',
    this.name,
    this.projectName,
    this.people = const [],
  });

  /// The sheet's heading.
  final String title;
  final ReportTarget target;
  final String label;

  /// Whose card this is, for screen readers: "Report Jane Doe".
  final String? name;

  /// A team project: its name and the other people on it, to pick from.
  final String? projectName;
  final List<TeamMember> people;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: color,
          visualDensity: VisualDensity.compact,
        ),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => _ReportSheet(
            title: title,
            target: target,
            projectName: projectName,
            people: people,
          ),
        ),
        icon: const Icon(Icons.flag_outlined, size: 18),
        label: Text(
          label,
          semanticsLabel: name == null ? null : '$label $name',
        ),
      ),
    );
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({
    required this.title,
    required this.target,
    required this.projectName,
    required this.people,
  });

  final String title;
  final ReportTarget target;
  final String? projectName;
  final List<TeamMember> people;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _details = TextEditingController();

  /// The teammate picked; empty for the project itself.
  String _person = '';
  ContentReportReason? _reason;
  bool _sending = false;
  String? _problem;
  int? _ticketNo;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) {
      setState(() => _problem = 'Please pick a reason.');
      return;
    }
    if (reason == ContentReportReason.other && _details.text.trim().isEmpty) {
      setState(() => _problem = 'Please tell us what is wrong.');
      return;
    }
    setState(() {
      _problem = null;
      _sending = true;
    });
    try {
      final ticket = await bugReportsRepository.reportContent(
        target: widget.target,
        reason: reason,
        details: _details.text,
        personId: _person.isEmpty ? null : _person,
      );
      if (mounted) setState(() => _ticketNo = ticket);
    } catch (e) {
      if (mounted) setState(() => _problem = reportErrorMessage(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: _ticketNo == null ? _form(context) : _sent(context),
      ),
    );
  }

  List<Widget> _sent(BuildContext context) {
    final theme = Theme.of(context);
    return [
      Text('Report sent', style: theme.textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(
        'Thank you. Summit organizers will look at it. Your ticket is '
        'Report #$_ticketNo.',
        style: theme.textTheme.bodyMedium,
      ),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Done'),
      ),
    ];
  }

  List<Widget> _form(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const flat = EdgeInsets.zero;
    return [
      Text(widget.title, style: theme.textTheme.titleLarge),
      const SizedBox(height: 6),
      Text(
        "Your report goes to the Summit organizers with your name. The person "
        "you report isn't told.",
        style: muted,
      ),
      if (widget.projectName != null) ...[
        const SizedBox(height: 16),
        Text('What are you reporting?', style: theme.textTheme.titleSmall),
        RadioGroup<String>(
          groupValue: _person,
          onChanged: (v) {
            if (!_sending) setState(() => _person = v ?? '');
          },
          child: Column(
            children: [
              RadioListTile<String>(
                contentPadding: flat,
                dense: true,
                value: '',
                title: Text(
                  widget.projectName!.trim().isEmpty
                      ? 'The project'
                      : 'The project, "${widget.projectName}"',
                ),
              ),
              for (final m in widget.people)
                RadioListTile<String>(
                  contentPadding: flat,
                  dense: true,
                  value: m.id,
                  title: Text(m.name),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 16),
      Text('What is wrong?', style: theme.textTheme.titleSmall),
      RadioGroup<ContentReportReason>(
        groupValue: _reason,
        onChanged: (v) {
          if (_sending) return;
          setState(() {
            _reason = v;
            _problem = null;
          });
        },
        child: Column(
          children: [
            for (final r in ContentReportReason.values)
              RadioListTile<ContentReportReason>(
                contentPadding: flat,
                dense: true,
                value: r,
                title: Text(r.label),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _details,
        enabled: !_sending,
        minLines: 2,
        maxLines: 5,
        maxLength: maxContentReportDetails,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: _reason == ContentReportReason.other
              ? 'Tell us more'
              : 'Tell us more (optional)',
          alignLabelWithHint: true,
          counterText: '',
          border: const OutlineInputBorder(),
        ),
      ),
      if (_problem != null) ...[
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
            _problem!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _sending ? null : _send,
        child: Text(_sending ? 'Sending…' : 'Send report'),
      ),
      const SizedBox(height: 4),
      Text(
        'If someone is in danger, call 911 first.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }
}
