import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models/people.dart';

/// The LinkedIn question for an expert's profile (the website's
/// `ExpertLinkedInChoice`): attach it or leave it off, and the profile link
/// when attached. [visible] is 'yes', 'no' or null (not answered).
class LinkedInChoiceField extends StatelessWidget {
  const LinkedInChoiceField({
    super.key,
    required this.visible,
    required this.onVisible,
    required this.url,
    this.text = LinkedInChoiceText.expert,
    this.error,
  });

  final String? visible;
  final ValueChanged<String> onVisible;
  final TextEditingController url;
  final LinkedInChoiceText text;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text.prompt, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text(text.places, style: muted),
        RadioGroup<String>(
          groupValue: visible,
          onChanged: (v) {
            if (v != null) onVisible(v);
          },
          child: Column(
            children: [
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: 'yes',
                title: Text(text.yes),
              ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: 'no',
                title: Text(text.no),
              ),
            ],
          ),
        ),
        if (visible == 'yes')
          TextField(
            controller: url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: text.urlLabel,
              hintText: text.urlHint,
              border: const OutlineInputBorder(),
            ),
          ),
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(error!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.error)),
        ],
      ],
    );
  }
}

/// What's wrong with a LinkedIn answer, or null when it's fine.
String? linkedInProblem(String? visible, String url,
    {required bool mustChoose,
    LinkedInChoiceText text = LinkedInChoiceText.expert}) {
  if (visible == null) return mustChoose ? text.chooseError : null;
  if (visible == 'yes' && normalizeLinkedInUrl(url) == null) {
    return text.urlError;
  }
  return null;
}

/// The two details keys to save, with the link written out in full.
Map<String, String> linkedInAnswers(String? visible, String url) => {
  linkedInVisibleKey: visible ?? '',
  linkedInUrlKey: normalizeLinkedInUrl(url) ?? url.trim(),
};

/// The "Serve as an expert" sheet shown before an expert signs up for one or
/// more tracks: where their profile will show, then the LinkedIn question,
/// or, once they attached it, a line saying it will show here too with
/// Change. Saves a changed answer to the profile. Returns true to go ahead,
/// false or null to add nothing.
Future<bool?> showServeAsExpertSheet(BuildContext context,
    {String? trackTitle}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _ServeAsExpertSheet(trackTitle: trackTitle),
  );
}

class _ServeAsExpertSheet extends StatefulWidget {
  const _ServeAsExpertSheet({this.trackTitle});

  /// Null when several tracks are picked at once (the sign-up step).
  final String? trackTitle;

  @override
  State<_ServeAsExpertSheet> createState() => _ServeAsExpertSheetState();
}

class _ServeAsExpertSheetState extends State<_ServeAsExpertSheet> {
  late final Map<String, dynamic> _details = appState.profile?.details ?? {};
  late String? _visible = switch (_details[linkedInVisibleKey]) {
    'yes' => 'yes',
    'no' => 'no',
    _ => null,
  };
  late final _url =
      TextEditingController(text: '${_details[linkedInUrlKey] ?? ''}');
  late bool _changing = attachedLinkedIn(_details) == null;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final problem = linkedInProblem(_visible, _url.text, mustChoose: true);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final answers = linkedInAnswers(_visible, _url.text);
    final changed = answers.entries
        .any((e) => '${_details[e.key] ?? ''}' != e.value);
    if (changed) {
      setState(() => _saving = true);
      try {
        await appState.updateProfileInfo(
          fullName: appState.profile!.fullName,
          details: {...appState.profile!.details, ...answers},
        );
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _saving = false;
          _error = "Couldn't save your LinkedIn choice. Try again.";
        });
        return;
      }
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final verified = appState.profile?.beamentorVerifiedAt != null ||
        !(appState.profile?.tracksBeamentor ?? false);
    final attached = attachedLinkedIn(_details);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Serve as an expert', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              widget.trackTitle == null
                  ? expertTracksNotice(verified: verified)
                  : expertTrackNotice(widget.trackTitle!, verified: verified),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (!_changing && attached != null) ...[
              Text(linkedInAlreadyHeading, style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(linkedInAlreadyBody, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 4),
              Text(LinkedInChoiceText.expert.places,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(attached,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _changing = true),
                    child: const Text('Change'),
                  ),
                ],
              ),
            ] else
              LinkedInChoiceField(
                visible: _visible,
                onVisible: (v) => setState(() {
                  _visible = v;
                  _error = null;
                }),
                url: _url,
                error: _error,
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _go,
              child: Text(widget.trackTitle == null
                  ? 'Continue'
                  : 'Serve in this track'),
            ),
            TextButton(
              onPressed:
                  _saving ? null : () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
