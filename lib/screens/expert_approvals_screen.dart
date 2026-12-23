import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../backend/repositories.dart' show ExpertRequest;
import '../backend/service_locator.dart';
import '../models/people.dart';
import '../models/user_profile.dart';
import '../widgets/expert_linkedin.dart';
import '../widgets/expert_track_picker.dart';

/// Organizers' Expert verification (website `ExpertApprovalsPage.tsx`): every
/// expert who ticked BeAMentor, in Not verified and Verified tabs, with their
/// photo, title, company, LinkedIn and tracks. Two separate checks (Dec 20,
/// 2026): **Verify** confirms their profile and details look legit (which puts
/// them on the public pages and sends "Your expert profile is verified", a
/// notice that says it is not their BeAMentor clearance), and **BeAMentor
/// cleared** is a tick only for the organizers' tracking, with no notice
/// (`set_beamentor_cleared`, hidden until expert_beamentor_cleared.sql runs).
/// **Edit profile** changes any field and **Edit tracks** sets the tracks
/// they serve in. Under Not verified, **No BeAMentor yet** lists the experts
/// who finished their profile and stopped at that step
/// (`fetch_expert_requests`), so an organizer can follow up. The RPCs are
/// admin-only.
class ExpertApprovalsScreen extends StatefulWidget {
  const ExpertApprovalsScreen({super.key});

  @override
  State<ExpertApprovalsScreen> createState() => _ExpertApprovalsScreenState();
}

class _ExpertApprovalsScreenState extends State<ExpertApprovalsScreen> {
  bool _loading = true;
  String? _error;
  List<ExpertDashboardRow> _rows = const [];
  List<ExpertRequest> _noBeamentor = const [];
  Map<String, List<ExpertTrack>> _tracks = const {};
  final Set<String> _busy = {};
  bool _verifiedTab = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _rows.isEmpty;
      _error = null;
    });
    try {
      final rows = await peopleRepository.expertDashboard();
      Map<String, List<ExpertTrack>> tracks;
      try {
        tracks = await peopleRepository.adminExpertTracks();
      } catch (_) {
        tracks = const {};
      }
      List<ExpertRequest> pending;
      try {
        pending = await expertsRepository.fetchRequests();
      } catch (_) {
        pending = const [];
      }
      if (!mounted) return;
      final carded = {for (final r in rows) r.userId};
      setState(() {
        _rows = rows;
        _noBeamentor = [
          for (final p in pending)
            if (!carded.contains(p.userId)) p,
        ];
        _tracks = tracks;
        _loading = false;
      });
      appState.loadExpertRequests();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error =
            "Couldn't load the experts. Check your connection and try "
            'again.';
        _loading = false;
      });
    }
  }

  String _nameOf(ExpertDashboardRow r) =>
      r.fullName.isEmpty ? r.email : r.fullName;

  Future<void> _verify(ExpertDashboardRow r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Verify ${_nameOf(r)}?'),
        content: const Text(
          'Verify when their profile and details look legit. It puts their '
          'profile on the track, discipline and Experts pages, and they get '
          'a notification that their profile is verified. It tells them this '
          'is not their BeAMentor clearance: tick BeAMentor cleared for that.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Verify'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.add(r.userId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      final done = await peopleRepository.verifyExpert(r.userId);
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            done
                ? '${_nameOf(r)} is verified.'
                : 'Someone else already verified ${_nameOf(r)}.',
          ),
        ),
      );
      await _load();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't verify. Check your connection and try "
            'again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(r.userId));
    }
  }

  Future<void> _setCleared(ExpertDashboardRow r, bool cleared) async {
    setState(() => _busy.add(r.userId));
    final messenger = ScaffoldMessenger.of(context);
    try {
      final done = await peopleRepository.setBeamentorCleared(
        r.userId,
        cleared,
      );
      HapticFeedback.selectionClick();
      if (!done) {
        messenger.showSnackBar(
          SnackBar(content: Text('${_nameOf(r)} is no longer an expert.')),
        );
      }
      await _load();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't save that. Check your connection and try again.",
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(r.userId));
    }
  }

  Future<void> _editProfile(ExpertDashboardRow r) async {
    final saved = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => _AdminEditExpert(row: r)));
    if (saved == true) _load();
  }

  Future<void> _editTracks(ExpertDashboardRow r) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _AdminEditTracks(
          row: r,
          current: [for (final t in _tracks[r.userId] ?? const []) t.id],
        ),
      ),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final r in _rows)
        if (r.verified == _verifiedTab) r,
    ];
    final notVerified = _rows.where((r) => !r.verified).length;
    final verified = _rows.length - notVerified;
    return Scaffold(
      appBar: AppBar(title: const Text('Expert verification')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text('Not verified ($notVerified)'),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('Verified ($verified)'),
                      ),
                    ],
                    selected: {_verifiedTab},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _verifiedTab = v.first);
                    },
                  ),
                  const SizedBox(height: 16),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        _verifiedTab
                            ? 'No verified experts yet.'
                            : 'Every expert who submitted BeAMentor is '
                                  'verified.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final r in shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _ExpertRowCard(
                        row: r,
                        tracks: _tracks[r.userId] ?? const [],
                        busy: _busy.contains(r.userId),
                        onVerify: () => _verify(r),
                        onCleared: (v) => _setCleared(r, v),
                        onEdit: () => _editProfile(r),
                        onTracks: () => _editTracks(r),
                      ),
                    ),
                  if (!_verifiedTab && _noBeamentor.isNotEmpty)
                    _NoBeamentorYet(experts: _noBeamentor),
                ],
              ),
            ),
    );
  }
}

/// Experts who stopped at the BeAMentor step: who they are and how to reach
/// them. There is nothing to verify yet, so no buttons.
class _NoBeamentorYet extends StatelessWidget {
  const _NoBeamentorYet({required this.experts});

  final List<ExpertRequest> experts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            'No BeAMentor yet (${experts.length})',
            style: theme.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'They finished their profile but have not ticked that they '
          'submitted BeAMentor. They cannot pick tracks until they do.',
          style: muted,
        ),
        const SizedBox(height: 12),
        for (final r in experts)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              title: Text(r.fullName.isEmpty ? r.email : r.fullName),
              subtitle: Text(
                [
                  r.email,
                  ?r.phone,
                  if (r.requestedAt != null)
                    'Signed up ${MaterialLocalizations.of(context).formatMediumDate(r.requestedAt!)}',
                ].join('\n'),
              ),
              trailing: IconButton(
                tooltip: 'Email ${r.fullName.isEmpty ? r.email : r.fullName}',
                icon: const Icon(Icons.mail_outline),
                onPressed: () =>
                    launchUrl(Uri(scheme: 'mailto', path: r.email)),
              ),
            ),
          ),
      ],
    );
  }
}

class _ExpertRowCard extends StatelessWidget {
  const _ExpertRowCard({
    required this.row,
    required this.tracks,
    required this.busy,
    required this.onVerify,
    required this.onCleared,
    required this.onEdit,
    required this.onTracks,
  });

  final ExpertDashboardRow row;
  final List<ExpertTrack> tracks;
  final bool busy;
  final VoidCallback onVerify;
  final ValueChanged<bool> onCleared;
  final VoidCallback onEdit;
  final VoidCallback onTracks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = row;
    final line = [r.title, r.company].whereType<String>().join(' at ');
    final photo = expertPhotoUrl(r.photoUrl, peopleRepository.photoBase);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(
                    dimension: 56,
                    child: photo == null
                        ? ColoredBox(
                            color: scheme.primary.withValues(alpha: .12),
                            child: Icon(
                              Icons.person_outline,
                              color: scheme.primary,
                            ),
                          )
                        : CachedNetworkImage(
                            imageUrl: photo,
                            fit: BoxFit.cover,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.fullName.isEmpty ? r.email : r.fullName,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (line.isNotEmpty)
                        Text(line, style: theme.textTheme.bodySmall),
                      Text(
                        r.email,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (r.linkedInUrl != null)
                        Text(
                          r.linkedInUrl!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(r.verified ? 'Verified' : 'Not verified'),
                  backgroundColor: r.verified
                      ? scheme.primary.withValues(alpha: .14)
                      : const Color(0xFFD97706).withValues(alpha: .14),
                ),
              ],
            ),
            if (r.expertise != null) ...[
              const SizedBox(height: 8),
              Text(
                'Expertise: ${r.expertise}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            Text(
              tracks.isEmpty
                  ? 'Not in a track yet'
                  : 'Tracks: ${tracks.map((t) => t.title).join(', ')}',
              style: theme.textTheme.bodySmall,
            ),
            if (r.verified && r.verifiedByName != null)
              Text(
                'Profile verified by ${r.verifiedByName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            if (r.clearedKnown)
              CheckboxListTile(
                value: r.cleared,
                onChanged: busy ? null : (v) => onCleared(v == true),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('BeAMentor cleared'),
                subtitle: Text(
                  r.cleared
                      ? [
                          if (r.clearedByName != null)
                            'Ticked by ${r.clearedByName}.',
                          'Only organizers see this.',
                        ].join(' ')
                      : 'Tick once BeAMentor shows EHS in their My '
                            'Activities. Only organizers see this; they are '
                            'not told.',
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!r.verified)
                  FilledButton(
                    onPressed: busy ? null : onVerify,
                    child: const Text('Verify'),
                  ),
                OutlinedButton(
                  onPressed: busy ? null : onEdit,
                  child: const Text('Edit profile'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : onTracks,
                  child: const Text('Edit tracks'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// An organizer edits an expert's name and sign-up answers
/// (`admin_edit_expert`). The email stays read-only; the expert is not
/// notified.
class _AdminEditExpert extends StatefulWidget {
  const _AdminEditExpert({required this.row});
  final ExpertDashboardRow row;

  @override
  State<_AdminEditExpert> createState() => _AdminEditExpertState();
}

class _AdminEditExpertState extends State<_AdminEditExpert> {
  late final _name = TextEditingController(text: widget.row.fullName);
  late final Map<String, TextEditingController> _fields = {
    for (final f in SummitRole.expert.onboardingFields)
      f.key: TextEditingController(text: '${widget.row.details[f.key] ?? ''}'),
  };
  late String? _visible = switch ('${widget.row.details[linkedInVisibleKey]}') {
    'yes' => 'yes',
    'no' => 'no',
    _ => null,
  };
  late final _url = TextEditingController(
    text: '${widget.row.details[linkedInUrlKey] ?? ''}',
  );
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Please enter their name.');
      return;
    }
    final problem = linkedInProblem(
      _visible,
      _url.text,
      mustChoose: false,
      text: LinkedInChoiceText.admin,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final details = <String, String>{
      for (final e in _fields.entries) e.key: e.value.text.trim(),
      if (_visible != null) ...linkedInAnswers(_visible, _url.text),
    };
    final navigator = Navigator.of(context);
    try {
      final ok = await peopleRepository.adminEditExpert(
        widget.row.userId,
        _name.text.trim(),
        details,
      );
      if (!ok) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = 'This account is no longer an expert.';
        });
        return;
      }
      navigator.pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = "Couldn't save. Check your connection and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Edit expert profile')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
            controller: _name,
            enabled: !_busy,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Full name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          for (final f in SummitRole.expert.onboardingFields) ...[
            TextField(
              controller: _fields[f.key],
              enabled: !_busy,
              keyboardType: f.keyboard,
              minLines: f.lines,
              maxLines: f.key == 'bio' ? 6 : f.lines,
              decoration: InputDecoration(
                labelText: f.label,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
          ],
          LinkedInChoiceField(
            visible: _visible,
            onVisible: (v) => setState(() => _visible = v),
            url: _url,
            text: LinkedInChoiceText.admin,
          ),
          const SizedBox(height: 14),
          Text('Email: ${widget.row.email}', style: theme.textTheme.bodySmall),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

/// An organizer sets the tracks an expert serves in, all at once
/// (`admin_set_expert_tracks`); a move is one save.
class _AdminEditTracks extends StatefulWidget {
  const _AdminEditTracks({required this.row, required this.current});
  final ExpertDashboardRow row;
  final List<String> current;

  @override
  State<_AdminEditTracks> createState() => _AdminEditTracksState();
}

class _AdminEditTracksState extends State<_AdminEditTracks> {
  late Set<String> _picked = {...widget.current};
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await peopleRepository.adminSetExpertTracks(
        widget.row.userId,
        _picked.toList(),
      );
      if (res.outcome == ExpertTracksOutcome.saved) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Tracks saved. They get a notice.')),
        );
        navigator.pop(true);
        return;
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = res.outcome.message(res.trackTitle);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = ExpertTracksOutcome.error.message(null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = widget.row.fullName.isEmpty
        ? widget.row.email
        : widget.row.fullName;
    return Scaffold(
      appBar: AppBar(title: Text('Tracks for $name')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Tick the tracks they serve in. Saving replaces their whole list, '
            'and they get a "Your tracks changed" notice.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          ExpertTrackPicker(
            disciplines: appState.disciplines,
            picked: _picked,
            conflictsOn: appState.scheduleConflictsOn,
            held: {...widget.current},
            onChanged: (next) => setState(() => _picked = next),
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
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
