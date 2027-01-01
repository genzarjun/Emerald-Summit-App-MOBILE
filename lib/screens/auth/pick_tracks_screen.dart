import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_state.dart';
import '../../models/expert_discipline_match.dart';
import '../../models/models.dart';
import '../../models/track_joins.dart';
import '../../models/user_profile.dart';
import '../../widgets/discipline_effects.dart';
import '../../widgets/discipline_vibe.dart';
import '../../widgets/expert_linkedin.dart';
import '../../widgets/expert_track_picker.dart';
import '../../widgets/how_the_summit_works.dart';
import '../../widgets/sign_up_progress.dart';
import '../discipline_screen.dart' show DisciplineBadge;
import '../session_registration_screen.dart';

/// The last sign-up step: pick tracks, all at once. Each pick goes through
/// register_for_session like a track page, so the same rules apply (full
/// tracks, time conflicts). It can be skipped, and tracks can be changed
/// later on each track page.
///
/// Experts come here after BeAMentor and pick the tracks to serve in. The
/// LinkedIn question a track page asks is asked once here, and an organizer
/// can change their tracks in Expert verification. It opens in the expert's
/// discipline, drawn in that discipline's colors and world: the one their
/// tracks are in, or else the one their area of expertise, job title or bio
/// points to (see [matchExpertDiscipline]). When the answers point to no
/// single discipline, it asks which fits them first.
///
/// Everyone else comes here right after the sign-up questions (Dec 22, 2026)
/// and starts by choosing a discipline. Participants, volunteers and
/// organizers choose Participate or Spectate for each track they tick,
/// starting on Participate ([trackJoins]); Continue then asks each
/// participating track's own questions. Spectators spectate every track.
///
/// Tracks in other disciplines stay one tap away. [HowTheSummitWorks] sits on
/// top of the first view only, for people new to the Summit. Website:
/// `src/pages/ExpertTracksPage.tsx` and `src/pages/PickTracksPage.tsx`.
class PickTracksScreen extends StatefulWidget {
  const PickTracksScreen({super.key});

  @override
  State<PickTracksScreen> createState() => _PickTracksScreenState();
}

class _PickTracksScreenState extends State<PickTracksScreen> {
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

  /// Whether to show [HowTheSummitWorks]: only on the view the screen opens
  /// on (the choice, or the tracks when their discipline is known). Choosing
  /// or changing a discipline ends it, so nobody sees it twice.
  bool _showHow = true;

  /// The track whose description is open, one at a time.
  String? _detailsOf;

  /// What someone who isn't an expert switched a track to, and their answers
  /// to the questions of the tracks they participate in.
  final Map<String, ParticipationType> _choices = {};
  final Map<String, RegistrationFormResult> _forms = {};

  SummitRole? get _role => appState.profile?.role;
  bool get _expert => _role == SummitRole.expert;

  void _finish() => appState.finishTrackPick();

  /// How each picked track is joined, in the order they were picked.
  List<TrackJoin> get _joins {
    final byId = {for (final s in appState.allSessions) s.id: s};
    return trackJoins(
      [for (final id in _picked) ?byId[id]],
      role: _role,
      choices: _choices,
      grade: appState.profile?.details['grade']?.toString(),
      cap: appState.maxParticipating,
      participating: appState.participatingCount,
    );
  }

  bool _asks(TrackJoin j) =>
      j.type == ParticipationType.participant &&
      j.session.registrationAsksAnything;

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
    if (!_expert) return; // They choose a discipline first.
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
      _showHow = false;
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

  /// Everyone but experts: asks each participating track's questions, then
  /// adds every pick. Tracks already on their day are left alone.
  Future<void> _join() async {
    if (_picked.isEmpty) return _finish();
    setState(() {
      _error = null;
      _problems = const [];
    });
    final asking = _joins.where(_asks).toList();
    for (final (i, j) in asking.indexed) {
      final s = j.session;
      if (_forms.containsKey(s.id)) continue;
      var spectate = false;
      final form = await Navigator.of(context).push(
        MaterialPageRoute<RegistrationFormResult>(
          fullscreenDialog: true,
          builder: (_) => SessionRegistrationScreen(
            session: s,
            progress: asking.length > 1 ? '${i + 1} of ${asking.length}' : null,
            onSpectate: () => spectate = true,
          ),
        ),
      );
      if (!mounted) return;
      if (spectate) {
        setState(() => _choices[s.id] = ParticipationType.spectator);
      } else if (form == null) {
        return; // Back to the picks; the answers so far are kept.
      } else {
        _forms[s.id] = form;
      }
    }
    final joins = _joins;
    // Spectating one can free a place under the cap for another, whose
    // questions have not been asked yet.
    if (joins.any((j) => _asks(j) && !_forms.containsKey(j.session.id))) {
      return _join();
    }
    setState(() => _saving = true);
    final failed = <String>[];
    final tried = <String>{};
    final codes = <(String, String)>[];
    var lost = false;
    try {
      for (final j in joins) {
        final s = j.session;
        // Toggling a track they already have would remove it.
        if (appState.isRegistered(s.id)) {
          tried.add(s.id);
          continue;
        }
        final form = _asks(j) ? _forms[s.id] : null;
        final res = await appState.toggle(
          s,
          type: j.type,
          answers: form?.answers ?? const {},
          project: form?.project,
        );
        tried.add(s.id);
        if (res.outcome == AddOutcome.added) {
          if (res.teamCode case final code?) codes.add((s.title, code));
          continue;
        }
        failed.add(
          '${s.title}: ${switch (res.outcome) {
            AddOutcome.full => 'This track is full.',
            AddOutcome.conflict => res.conflictingTitle == null ? 'It is at the same time as another track on your day.' : 'It is at the same time as ${res.conflictingTitle}.',
            AddOutcome.participationClosed => 'Sign-up to participate has closed. You can still spectate.',
            _ => res.message ?? 'This track could not be added.',
          }}',
        );
      }
    } catch (_) {
      lost = true;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _problems = failed;
      // What went through is on their day now; keep only what wasn't tried.
      _picked = {
        for (final id in _picked)
          if (!tried.contains(id)) id,
      };
      if (lost) {
        _error =
            "Couldn't save all of your tracks. Check your connection and "
            'try again.';
      }
    });
    if (codes.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (_) => _TeamCodesDialog(codes: codes),
      );
      if (!mounted) return;
    }
    if (lost || failed.isNotEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Your tracks are on your day.')),
    );
    _finish();
  }

  Future<void> _save() async {
    if (!_expert) return _join();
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
        // Light by day, dark by night, unlike the discipline pages.
        final vibe = (choosing ? DisciplineVibe.emerald : DisciplineVibe.of(d))
            .by(Theme.of(context).brightness);
        final loading = appState.catalogLoading && all.isEmpty;
        return AnimatedTheme(
          data: vibe.theme,
          duration: const Duration(milliseconds: 380),
          child: Builder(
            builder: (context) => Scaffold(
              backgroundColor: vibe.page,
              appBar: AppBar(
                title: Text(_role?.label ?? 'Pick your tracks'),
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
                    : all.isEmpty
                    ? _notLoaded()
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
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          SignUpProgressBar(
            role: _role ?? SummitRole.participant,
            stage: SignUpStage.tracks,
            grade: appState.profile?.details['grade']?.toString(),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  /// No disciplines to choose from: the tracks didn't load. They can go on and
  /// add tracks later, so nobody is stuck here.
  Widget _notLoaded() => _frame(const ValueKey('failed'), [
    const Text(
      "Couldn't load the tracks. Check your connection and try again.",
    ),
    const SizedBox(height: 20),
    FilledButton(
      onPressed: appState.loadCatalog,
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      child: const Text('Try again'),
    ),
    const SizedBox(height: 8),
    TextButton(onPressed: _finish, child: const Text('Skip for now')),
  ]);

  Widget _closedNote(DisciplineVibe vibe) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: vibe.card,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: vibe.accent.withValues(alpha: .25)),
    ),
    child: Text(
      _expert
          ? 'Track sign-up is closed right now. Come back once it opens, or a '
                'Summit organizer can add your tracks for you.'
          : 'Track sign-up is closed right now. You can add tracks from the '
                'Disciplines tab once it opens.',
    ),
  );

  Widget _chooser(
    BuildContext context,
    List<Discipline> all,
    Discipline? current,
  ) {
    final theme = Theme.of(context);
    // Nothing to choose yet, so don't ask.
    if (!_expert && appState.summitStatus.registrationOpen == false) {
      return _frame(const ValueKey('closed'), [
        _closedNote(DisciplineVibe.emerald.by(theme.brightness)),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _finish,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: const Text('Continue to the app'),
        ),
      ]);
    }
    final fits = current == null ? _match.candidates : const <String>[];
    final ordered = [
      for (final d in all)
        if (fits.contains(_keyOf(d))) d,
      for (final d in all)
        if (!fits.contains(_keyOf(d))) d,
    ];
    return _frame(const ValueKey('choose'), [
      if (_showHow) ...[
        HowTheSummitWorks(
          disciplines: all,
          chosen: current,
          current: 1,
          role: _role,
        ),
        const SizedBox(height: 32),
      ],
      Text(
        _expert
            ? 'Which discipline fits you best?'
            : 'Which discipline interests you most?',
        style: theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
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
      // Experts who fit no discipline choose one first; the rest can skip.
      if (!_expert && current == null)
        TextButton(onPressed: _finish, child: const Text('Skip for now')),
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
        if (!_expert ||
            e.managing ||
            e.participationType != ParticipationType.expert)
          e.session,
    ];
    final onDay = {
      if (!_expert)
        for (final s in busy) s.id,
    };
    final joins = {
      if (choosesHowToJoin(_role))
        for (final j in _joins) j.session.id: j,
    };
    final asked = joins.values.where(_asks).length;
    final held = {
      for (final s in appState.myExpertSessions) s.id,
      for (final e in appState.scheduleEntries)
        if (e.participationType == ParticipationType.spectator) e.session.id,
    };
    final every = [for (final x in all) ...x.sessions];
    String? blocked(Session s) => onDay.contains(s.id)
        ? 'Already on your day.'
        : expertTrackBlockedReason(
            s,
            picked: _picked,
            all: every,
            conflictsOn: appState.scheduleConflictsOn,
            busy: busy,
            held: held,
          );
    Widget tile(Session s, DisciplineVibe vibe) => _TrackTile(
      key: ValueKey('track-${s.id}'),
      session: s,
      vibe: vibe,
      picked: _picked.contains(s.id),
      blocked: blocked(s),
      onTap: () => _toggle(s),
      showDetails: _detailsOf == s.id,
      onDetails: () =>
          setState(() => _detailsOf = _detailsOf == s.id ? null : s.id),
      join: joins[s.id],
      onJoin: (type) {
        HapticFeedback.selectionClick();
        setState(() => _choices[s.id] = type);
      },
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
      if (!closed && _showHow) ...[
        HowTheSummitWorks(disciplines: all, chosen: d, current: 2, role: _role),
        const SizedBox(height: 28),
      ],
      _DisciplineHero(
        discipline: d,
        vibe: vibe,
        why: _why,
        eyebrow: _expert ? 'Your discipline' : 'You chose',
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() {
            _choosing = true;
            _showHow = false;
          }),
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: Text(
            _expert
                ? 'Not your discipline? Choose another'
                : 'Choose another discipline',
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        "Pick the tracks you'd like to ${_expert
            ? 'serve in as an expert'
            : choosesHowToJoin(_role)
            ? 'join'
            : 'watch'}. You can always change this later.",
        style: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
          height: 1.45,
        ),
      ),
      const SizedBox(height: 20),
      if (closed)
        _closedNote(vibe)
      else ...[
        // Wraps when large text leaves no room for both.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(
              'Tracks in ${d.name}',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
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
        for (final s in byTime(d)) tile(s, vibe),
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
                                vibe: DisciplineVibe.of(x).by(theme.brightness),
                                discipline: x,
                                size: 30,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                x.name,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: DisciplineVibe.of(x)
                                      .by(theme.brightness)
                                      .accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final s in byTime(x))
                          tile(s, DisciplineVibe.of(x).by(theme.brightness)),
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
      if (asked > 0) ...[
        Text(
          'Next, a few questions for ${asked == 1 ? 'the track' : 'the $asked tracks'} '
          "you're participating in.",
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
      ],
      FilledButton(
        onPressed: _saving ? null : (closed ? _finish : _save),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(asked > 0 ? 'Continue' : 'Continue to the app'),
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
    required this.eyebrow,
  });

  final Discipline discipline;
  final DisciplineVibe vibe;
  final String? why;
  final String eyebrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 216),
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
        alignment: Alignment.bottomLeft,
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
              mainAxisSize: MainAxisSize.min,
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
                    eyebrow,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: vibe.onTint,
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
                      maxLines: 3,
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
                            color: vibe.brightness == Brightness.light
                                ? vibe.textDim
                                : vibe.accent2,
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
    final vibe = DisciplineVibe.of(discipline).by(theme.brightness);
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
              alignment: Alignment.centerLeft,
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
                  // The right side is the artwork's: text wraps before it.
                  padding: const EdgeInsets.fromLTRB(14, 14, 78, 14),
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
                                maxLines: 4,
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
                                              color: vibe.onTint,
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
/// title and end time or the reason it can't be picked, and a check. Details
/// opens the track's description inside the card, for locked tracks too.
class _TrackTile extends StatelessWidget {
  const _TrackTile({
    super.key,
    required this.session,
    required this.vibe,
    required this.picked,
    required this.blocked,
    required this.onTap,
    required this.showDetails,
    required this.onDetails,
    this.join,
    this.onJoin,
  });

  final Session session;
  final DisciplineVibe vibe;
  final bool picked;
  final String? blocked;
  final VoidCallback onTap;
  final bool showDetails;
  final VoidCallback onDetails;

  /// How it is joined once picked, for roles that choose: shows the switch.
  final TrackJoin? join;
  final ValueChanged<ParticipationType>? onJoin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final times = session.timeLabel.split(' – ');
    final start = times.first.split(' ');
    final end = times.length > 1 ? times.last : '';
    final minutes = session.endMinutes - session.startMinutes;
    final off = blocked != null;
    final light = vibe.brightness == Brightness.light;
    final about = session.description.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: picked
              ? Color.lerp(vibe.card, vibe.accent, light ? .08 : .16)
              : vibe.card,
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Details is a button of its own inside the row, so the rest of
              // the row's text is left out one by one instead.
              Semantics(
                container: true,
                explicitChildNodes: true,
                checked: picked,
                enabled: !off,
                button: true,
                label:
                    '${session.title}, ${session.timeLabel}${off ? '. $blocked' : ''}',
                onTap: off ? null : onTap,
                child: InkWell(
                  excludeFromSemantics: true,
                  borderRadius: BorderRadius.circular(16),
                  onTap: off ? null : onTap,
                  child: Opacity(
                    opacity: off && !showDetails ? .5 : 1,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        14,
                        12,
                        12,
                        about.isEmpty ? 12 : 6,
                      ),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: SizedBox(
                              width: 54,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    start.first,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: picked
                                              ? vibe.accent
                                              : vibe.text,
                                          fontWeight: FontWeight.w800,
                                        ),
                                  ),
                                  if (start.length > 1)
                                    Text(
                                      start.last,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(color: vibe.textDim),
                                    ),
                                ],
                              ),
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
                                ExcludeSemantics(
                                  child: Text(
                                    session.title,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: vibe.text,
                                      fontWeight: FontWeight.w700,
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 10,
                                  children: [
                                    ExcludeSemantics(
                                      child: Text(
                                        blocked ?? 'Until $end · $minutes min',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: vibe.textDim,
                                              height: 1.3,
                                            ),
                                      ),
                                    ),
                                    if (about.isNotEmpty)
                                      _DetailsButton(
                                        title: session.title,
                                        vibe: vibe,
                                        open: showDetails,
                                        onTap: onDetails,
                                      ),
                                  ],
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
                                    color: vibe.onAccent,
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
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: showDetails && about.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        child: Text(
                          about,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: vibe.text,
                            height: 1.5,
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              if (join case final j?)
                _JoinSwitch(
                  title: session.title,
                  join: j,
                  vibe: vibe,
                  onJoin: onJoin,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens and closes a track's description. Its own button, so reading about a
/// track never picks it.
class _DetailsButton extends StatelessWidget {
  const _DetailsButton({
    required this.title,
    required this.vibe,
    required this.open,
    required this.onTap,
  });

  final String title;
  final DisciplineVibe vibe;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      expanded: open,
      label: 'Details for $title',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Details',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: vibe.accent,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(Icons.expand_more, size: 18, color: vibe.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Participate or Spectate, under a picked track. Where nobody can
/// participate, the reason. An 8th grader on a track they can only watch sees
/// no switch.
class _JoinSwitch extends StatelessWidget {
  const _JoinSwitch({
    required this.title,
    required this.join,
    required this.vibe,
    required this.onJoin,
  });

  final String title;
  final TrackJoin join;
  final DisciplineVibe vibe;
  final ValueChanged<ParticipationType>? onJoin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!join.choice) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Row(
          children: [
            Icon(Icons.visibility_outlined, size: 17, color: vibe.accent),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                "You'll spectate this track.",
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: vibe.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    Widget option(ParticipationType type, String label, IconData icon) {
      final on = join.type == type;
      final off = type == ParticipationType.participant && join.block != null;
      final color = on ? vibe.onAccent : vibe.text;
      return Expanded(
        child: Semantics(
          inMutuallyExclusiveGroup: true,
          checked: on,
          enabled: !off,
          button: true,
          label: '$label, $title',
          excludeSemantics: true,
          onTap: off ? null : () => onJoin?.call(type),
          child: Opacity(
            opacity: off ? .45 : 1,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: off ? null : () => onJoin?.call(type),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: on ? vibe.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 17, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: vibe.accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: [
                option(
                  ParticipationType.participant,
                  'Participate',
                  Icons.person_outline,
                ),
                option(
                  ParticipationType.spectator,
                  'Spectate',
                  Icons.visibility_outlined,
                ),
              ],
            ),
          ),
          if (join.block case final why?)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text(
                why,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: vibe.textDim,
                  height: 1.3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The codes of the teams they just created, to share before moving on.
class _TeamCodesDialog extends StatelessWidget {
  const _TeamCodesDialog({required this.codes});

  /// Track title and team code.
  final List<(String, String)> codes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final one = codes.length == 1;
    return AlertDialog(
      title: Text(one ? 'Your team code' : 'Your team codes'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Share ${one ? 'this code' : 'each code'} with your teammates. '
              'They enter it when they register for the track. You can always '
              "find it on the track's page.",
            ),
            for (final (title, code) in codes) ...[
              const SizedBox(height: 16),
              Text(title, style: theme.textTheme.titleSmall),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      code,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy code',
                    icon: const Icon(Icons.copy, size: 20),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: code)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
