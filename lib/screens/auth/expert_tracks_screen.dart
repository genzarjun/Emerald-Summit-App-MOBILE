import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../models/models.dart';
import '../../widgets/expert_linkedin.dart';
import '../../widgets/expert_track_picker.dart';

/// The expert's last sign-up step, after BeAMentor: pick the tracks to serve
/// in, all at once. Each pick goes through register_for_session like a track
/// page, so the same rules apply (full tracks, time conflicts). The LinkedIn
/// question a track page asks is asked once here. It can be skipped; tracks
/// can be changed later on each track page, and an organizer can change them
/// in Expert verification. Website: `src/pages/ExpertTracksPage.tsx`.
class ExpertTracksScreen extends StatefulWidget {
  const ExpertTracksScreen({super.key});

  @override
  State<ExpertTracksScreen> createState() => _ExpertTracksScreenState();
}

class _ExpertTracksScreenState extends State<ExpertTracksScreen> {
  late Set<String> _picked = {for (final s in appState.myExpertSessions) s.id};
  bool _saving = false;
  String? _error;
  List<String> _problems = const [];

  void _finish() => appState.finishExpertTrackPick();

  Future<void> _save() async {
    final current = {for (final s in appState.myExpertSessions) s.id};
    final added = _picked.difference(current);
    final removed = current.difference(_picked);
    if (added.isEmpty && removed.isEmpty) return _finish();
    setState(() {
      _error = null;
      _problems = const [];
    });
    if (added.isNotEmpty) {
      final go = await showServeAsExpertSheet(context);
      if (go != true || !mounted) return;
    }
    setState(() => _saving = true);
    final byId = {for (final s in appState.allSessions) s.id: s};
    final failed = <String>[];
    try {
      for (final id in [...removed, ...added]) {
        final s = byId[id];
        if (s == null) continue;
        final adding = added.contains(id);
        var wasSpectating = false;
        // A track they spectate is already on their day; toggling it would
        // remove that seat. Swap it: leave as spectator, then join as expert.
        if (adding &&
            appState.participationOf(id) == ParticipationType.spectator) {
          final left = await appState.toggle(
            s,
            type: ParticipationType.spectator,
          );
          if (left.outcome != AddOutcome.removed) {
            failed.add(
              '${s.title}: ${left.message ?? 'This track could not be added.'}',
            );
            continue;
          }
          wasSpectating = true;
        }
        final res = await appState.toggle(s, type: ParticipationType.expert);
        final ok =
            res.outcome == (adding ? AddOutcome.added : AddOutcome.removed);
        if (!ok && wasSpectating) {
          // Put their spectator seat back so the track stays on their day.
          await appState.toggle(s, type: ParticipationType.spectator);
        }
        if (!ok) {
          failed.add(
            '${s.title}: ${switch (res.outcome) {
              AddOutcome.full => 'This track is full.',
              AddOutcome.conflict => res.conflictingTitle == null ? 'It is at the same time as another track on your day.' : 'It is at the same time as ${res.conflictingTitle}.',
              _ => res.message ?? 'This track could not be added.',
            }}',
          );
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error =
            "Couldn't save your tracks. Check your connection and try "
            'again.';
      });
      return;
    }
    if (!mounted) return;
    if (failed.isNotEmpty) {
      setState(() {
        _saving = false;
        _problems = failed;
        _picked = {for (final s in appState.myExpertSessions) s.id};
      });
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added.isNotEmpty
              ? 'Your tracks are on your day.'
              : 'Your tracks are saved.',
        ),
      ),
    );
    _finish();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final closed = appState.summitStatus.registrationOpen == false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expert'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: appState,
          builder: (context, _) {
            final busy = [
              for (final e in appState.scheduleEntries)
                if (e.managing ||
                    e.participationType != ParticipationType.expert)
                  e.session,
            ];
            final held = {
              for (final s in appState.myExpertSessions) s.id,
              for (final e in appState.scheduleEntries)
                if (e.participationType == ParticipationType.spectator)
                  e.session.id,
            };
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  children: [
                    Text(
                      'Pick your tracks',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "Choose the tracks you would like to serve in as an "
                      "expert. You can change them later on each track's "
                      'page, and a Summit organizer can adjust them for you.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (closed)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'Track sign-up is not open yet. Come back once it '
                          'opens, or a Summit organizer can add your tracks '
                          'for you.',
                        ),
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Tracks',
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                          Text(
                            _picked.isEmpty
                                ? 'None picked yet'
                                : '${_picked.length} picked',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (appState.catalogLoading &&
                          appState.disciplines.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else
                        ExpertTrackPicker(
                          disciplines: appState.disciplines,
                          picked: _picked,
                          conflictsOn: appState.scheduleConflictsOn,
                          busy: busy,
                          held: held,
                          onChanged: (next) => setState(() {
                            _picked = next;
                            _problems = const [];
                          }),
                        ),
                    ],
                    if (_problems.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Some tracks could not be saved. The rest are '
                              'on your day.',
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 6),
                            for (final p in _problems)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '• $p',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _saving ? null : (closed ? _finish : _save),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Continue to the app'),
                    ),
                    if (!closed)
                      TextButton(
                        onPressed: _saving ? null : _finish,
                        child: const Text('Skip for now'),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
