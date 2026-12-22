import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_state.dart';
import '../../models/expert_discipline_match.dart';
import '../../models/models.dart';
import '../../widgets/discipline_effects.dart';
import '../../widgets/discipline_vibe.dart';
import '../../widgets/expert_linkedin.dart';
import '../../widgets/expert_track_picker.dart';
import '../../widgets/how_the_summit_works.dart';
import '../discipline_screen.dart' show DisciplineBadge;

/// The expert's last sign-up step, after BeAMentor: pick the tracks to serve
/// in, all at once. Each pick goes through register_for_session like a track
/// page, so the same rules apply (full tracks, time conflicts). The LinkedIn
/// question a track page asks is asked once here. It can be skipped; tracks
/// can be changed later on each track page, and an organizer can change them
/// in Expert verification. Website: `src/pages/ExpertTracksPage.tsx`.
///
/// It opens in the expert's discipline, drawn in that discipline's colors
/// and world: the one their tracks are in, or else the one their area of
/// expertise, job title or bio points to (see [matchExpertDiscipline]). When
/// the answers point to no single discipline, it asks which fits them first.
/// Tracks in other disciplines stay one tap away. [HowTheSummitWorks] sits on
/// top, for experts new to the Summit.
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

  /// Set once the catalog is in: where to open, and why.
  bool _started = false;
  Discipline? _discipline;
  String? _why;
  ExpertDisciplineMatch _match = const ExpertDisciplineMatch();

  /// Showing the discipline list instead of the tracks.
  bool _choosing = false;
  bool? _showOthers;

  void _finish() => appState.finishExpertTrackPick();

  static String _keyOf(Discipline d) => d.id.toLowerCase();

  /// Finds the catalog discipline for a matcher id (by id, then by name).
  static Discipline? _find(List<Discipline> all, String id) {
    for (final d in all) {
      if (_keyOf(d) == id || d.name.toLowerCase().replaceAll(' ', '') == id) {
        return d;
      }
    }
    return null;
  }

  void _start(List<Discipline> all) {
    if (_started || all.isEmpty) return;
    _started = true;
    final mine = appState.myExpertSessions;
    if (mine.isNotEmpty) {
      final d = _find(all, mine.first.disciplineId.toLowerCase());
      if (d != null) {
        _discipline = d;
        _why = 'Where your tracks are';
        return;
      }
    }
    final details = appState.profile?.details ?? const {};
    String text(String key) => '${details[key] ?? ''}'.trim();
    final ids = [
      for (final d in all) ...[
        _keyOf(d),
        d.name.toLowerCase().replaceAll(' ', ''),
      ],
    ];
    _match = matchExpertDiscipline(
      expertise: text('expertise'),
      title: text('title'),
      bio: text('bio'),
    ).within(ids);
    final found = _match.disciplineId;
    if (found == null) return;
    _discipline = _find(all, found);
    _why = switch (_match.fields) {
      ['expertise'] => 'Based on your area of expertise: ${text('expertise')}',
      ['title'] => 'Based on your job title: ${text('title')}',
      ['bio'] => 'Based on your bio',
      final used =>
        'Based on your ${[for (final f in used) switch (f) {
            'expertise' => 'area of expertise',
            'title' => 'job title',
            _ => 'bio',
          }].join(' and ')}',
    };
  }

  void _choose(Discipline d) {
    final vibe = DisciplineVibe.of(d);
    vibe.playEntrance();
    setState(() {
      _discipline = d;
      _why = null;
      _choosing = false;
    });
  }

  void _toggle(Session s) {
    HapticFeedback.selectionClick();
    setState(() {
      _picked = {..._picked};
      if (!_picked.remove(s.id)) _picked.add(s.id);
      _problems = const [];
    });
  }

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
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final all = appState.disciplines;
        _start(all);
        final d = _discipline;
        final choosing = _choosing || d == null;
        final vibe = choosing ? DisciplineVibe.emerald : DisciplineVibe.of(d);
        final loading = appState.catalogLoading && all.isEmpty;
        return AnimatedTheme(
          data: vibe.theme,
          duration: const Duration(milliseconds: 380),
          child: Builder(
            builder: (context) => Scaffold(
              backgroundColor: vibe.background,
              appBar: AppBar(
                title: const Text('Expert'),
                automaticallyImplyLeading: false,
                leading: _choosing && d != null
                    ? IconButton(
                        tooltip: 'Back to ${d.name}',
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => setState(() => _choosing = false),
                      )
                    : null,
              ),
              body: SafeArea(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 280),
                        child: choosing
                            ? _chooser(context, all, d)
                            : _tracks(context, all, d, vibe),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _frame(Key key, List<Widget> children) => Center(
    key: key,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: children,
      ),
    ),
  );

  Widget _chooser(
    BuildContext context,
    List<Discipline> all,
    Discipline? current,
  ) {
    final theme = Theme.of(context);
    final fits = current == null ? _match.candidates : const <String>[];
    final ordered = [
      for (final d in all)
        if (fits.contains(_keyOf(d))) d,
      for (final d in all)
        if (!fits.contains(_keyOf(d))) d,
    ];
    final note = current != null
        ? 'Pick the one closest to your work.'
        : fits.isNotEmpty
        ? 'Your profile fits more than one, so pick the closest.'
        : "We couldn't tell from your profile, so pick the one closest to "
              'your work.';
    return _frame(const ValueKey('choose'), [
      HowTheSummitWorks(disciplines: all, chosen: current, current: 1),
      const SizedBox(height: 32),
      Text(
        'Which discipline fits you best?',
        style: theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        '$note You can still serve in tracks from any discipline.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.45,
        ),
      ),
      const SizedBox(height: 18),
      for (final d in ordered)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _DisciplineChoice(
            discipline: d,
            fits: fits.contains(_keyOf(d)),
            current: current?.id == d.id,
            picked: d.sessions.where((s) => _picked.contains(s.id)).length,
            onTap: () => _choose(d),
          ),
        ),
    ]);
  }

  Widget _tracks(
    BuildContext context,
    List<Discipline> all,
    Discipline d,
    DisciplineVibe vibe,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final closed = appState.summitStatus.registrationOpen == false;
    final busy = [
      for (final e in appState.scheduleEntries)
        if (e.managing || e.participationType != ParticipationType.expert)
          e.session,
    ];
    final held = {
      for (final s in appState.myExpertSessions) s.id,
      for (final e in appState.scheduleEntries)
        if (e.participationType == ParticipationType.spectator) e.session.id,
    };
    final every = [for (final x in all) ...x.sessions];
    String? blocked(Session s) => expertTrackBlockedReason(
      s,
      picked: _picked,
      all: every,
      conflictsOn: appState.scheduleConflictsOn,
      busy: busy,
      held: held,
    );
    List<Session> byTime(Discipline x) =>
        [...x.sessions]
          ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final others = [
      for (final x in all)
        if (x.id != d.id && x.sessions.isNotEmpty) x,
    ];
    final pickedHere = d.sessions.where((s) => _picked.contains(s.id)).length;
    final pickedElsewhere = _picked.length - pickedHere;
    final showOthers = _showOthers ?? pickedElsewhere > 0;

    return _frame(ValueKey('tracks-${d.id}'), [
      if (!closed) ...[
        HowTheSummitWorks(disciplines: all, chosen: d, current: 2),
        const SizedBox(height: 28),
      ],
      _DisciplineHero(discipline: d, vibe: vibe, why: _why),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => _choosing = true),
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: const Text('Not your discipline? Choose another'),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        "Pick the tracks you'd like to serve in as an expert. You can "
        'always change this later.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.45,
        ),
      ),
      const SizedBox(height: 20),
      if (closed)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: vibe.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: vibe.accent.withValues(alpha: .25)),
          ),
          child: const Text(
            'Track sign-up is not open yet. Come back once it opens, or a '
            'Summit organizer can add your tracks for you.',
          ),
        )
      else ...[
        Row(
          children: [
            Expanded(
              child: Text(
                'Tracks in ${d.name}',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              _picked.isEmpty ? 'None picked yet' : '${_picked.length} picked',
              style: theme.textTheme.labelLarge?.copyWith(
                color: _picked.isEmpty ? scheme.onSurfaceVariant : vibe.accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (d.sessions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No tracks in ${d.name} yet.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final s in byTime(d))
          _TrackTile(
            key: ValueKey('track-${s.id}'),
            session: s,
            vibe: vibe,
            picked: _picked.contains(s.id),
            blocked: blocked(s),
            onTap: () => _toggle(s),
          ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _showOthers = !showOthers),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tracks in other disciplines',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (pickedElsewhere > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        '$pickedElsewhere picked',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: vibe.accent,
                        ),
                      ),
                    ),
                  AnimatedRotation(
                    turns: showOthers ? .5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !showOthers
                ? const SizedBox(width: double.infinity)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final x in others) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 10),
                          child: Row(
                            children: [
                              DisciplineBadge(
                                vibe: DisciplineVibe.of(x),
                                discipline: x,
                                size: 30,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                x.name,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: DisciplineVibe.of(x).accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final s in byTime(x))
                          _TrackTile(
                            key: ValueKey('track-${s.id}'),
                            session: s,
                            vibe: DisciplineVibe.of(x),
                            picked: _picked.contains(s.id),
                            blocked: blocked(s),
                            onTap: () => _toggle(s),
                          ),
                      ],
                    ],
                  ),
          ),
        ],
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
                'Some tracks could not be saved. The rest are on your day.',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              for (final p in _problems)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('• $p', style: theme.textTheme.bodySmall),
                ),
            ],
          ),
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(
          _error!,
          style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
        ),
      ],
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _saving ? null : (closed ? _finish : _save),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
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
    ]);
  }
}

/// The discipline the screen is open in: its world moving behind its name,
/// tagline and why it was picked.
class _DisciplineHero extends StatelessWidget {
  const _DisciplineHero({
    required this.discipline,
    required this.vibe,
    required this.why,
  });

  final Discipline discipline;
  final DisciplineVibe vibe;
  final String? why;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 216,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: vibe.accent.withValues(alpha: .3)),
        boxShadow: [
          BoxShadow(
            color: vibe.accent.withValues(alpha: .12),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: vibe.background)),
          Positioned.fill(child: AmbientMotif(vibe: vibe, compact: true)),
          Positioned.fill(
            child: ExcludeSemantics(
              child: DisciplineWorld(
                vibe: vibe,
                focus: const Alignment(.62, -.1),
              ),
            ),
          ),
          // Keep the text side calm so it always reads.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    vibe.background.withValues(alpha: .94),
                    vibe.background.withValues(alpha: .55),
                    vibe.background.withValues(alpha: 0),
                  ],
                  stops: const [0, .55, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: vibe.accent.withValues(alpha: .16),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: vibe.accent.withValues(alpha: .4),
                    ),
                  ),
                  child: Text(
                    'Your discipline',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: vibe.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  discipline.name,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: vibe.text,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.5,
                  ),
                ),
                if (discipline.tagline.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  SizedBox(
                    width: 250,
                    child: Text(
                      discipline.tagline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: vibe.textDim,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
                if (why != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: vibe.accent2,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          why!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: vibe.accent2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One discipline in the "which fits you" list, in its own colors and world.
class _DisciplineChoice extends StatelessWidget {
  const _DisciplineChoice({
    required this.discipline,
    required this.fits,
    required this.current,
    required this.picked,
    required this.onTap,
  });

  final Discipline discipline;
  final bool fits;
  final bool current;
  final int picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vibe = DisciplineVibe.of(discipline);
    final tags = [
      if (fits) 'Fits your profile',
      if (current) 'Current',
      if (picked > 0) '$picked picked',
    ];
    return Semantics(
      button: true,
      label: discipline.name,
      child: Material(
        color: vibe.background,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 96),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: vibe.accent.withValues(
                  alpha: fits || current ? .7 : .25,
                ),
                width: fits || current ? 1.5 : 1,
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: DisciplineWorld(
                      vibe: vibe,
                      compact: true,
                      focus: const Alignment(.85, 0),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          vibe.background.withValues(alpha: .95),
                          vibe.background.withValues(alpha: .7),
                          vibe.background.withValues(alpha: .2),
                        ],
                        stops: const [0, .6, 1],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                  child: Row(
                    children: [
                      DisciplineBadge(
                        vibe: vibe,
                        discipline: discipline,
                        size: 44,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              discipline.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: vibe.text,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (discipline.tagline.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                discipline.tagline,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: vibe.textDim,
                                  height: 1.3,
                                ),
                              ),
                            ],
                            if (tags.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final t in tags)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: vibe.accent.withValues(
                                          alpha: .18,
                                        ),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        t,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: vibe.accent,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A track to tick, in its discipline's colors: start time on the left, the
/// title and end time or the reason it can't be picked, and a check.
class _TrackTile extends StatelessWidget {
  const _TrackTile({
    super.key,
    required this.session,
    required this.vibe,
    required this.picked,
    required this.blocked,
    required this.onTap,
  });

  final Session session;
  final DisciplineVibe vibe;
  final bool picked;
  final String? blocked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final times = session.timeLabel.split(' – ');
    final start = times.first.split(' ');
    final end = times.length > 1 ? times.last : '';
    final minutes = session.endMinutes - session.startMinutes;
    final off = blocked != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        checked: picked,
        enabled: !off,
        button: true,
        excludeSemantics: true,
        label:
            '${session.title}, ${session.timeLabel}${off ? '. $blocked' : ''}',
        onTap: off ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: picked
                ? Color.lerp(vibe.surface, vibe.accent, .16)
                : vibe.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: picked
                  ? vibe.accent
                  : vibe.accent.withValues(alpha: off ? .1 : .22),
              width: picked ? 1.5 : 1,
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: off ? null : onTap,
              child: Opacity(
                opacity: off ? .5 : 1,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 54,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              start.first,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: picked ? vibe.accent : vibe.text,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (start.length > 1)
                              Text(
                                start.last,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: vibe.textDim,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 38,
                        margin: const EdgeInsets.only(right: 12),
                        color: vibe.accent.withValues(alpha: .25),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              session.title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: vibe.text,
                                fontWeight: FontWeight.w700,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              blocked ?? 'Until $end · $minutes min',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: vibe.textDim,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutBack,
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: picked ? vibe.accent : Colors.transparent,
                          border: Border.all(
                            color: picked
                                ? vibe.accent
                                : vibe.accent.withValues(alpha: .5),
                            width: 1.5,
                          ),
                        ),
                        child: picked
                            ? Icon(
                                Icons.check,
                                size: 16,
                                color: vibe.background,
                              )
                            : off
                            ? Icon(
                                Icons.lock_outline,
                                size: 14,
                                color: vibe.textDim,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
