import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../backend/repositories.dart';
import '../backend/service_locator.dart';
import '../models/exhibit_teams.dart';
import '../models/models.dart';
import '../models/people.dart';
import '../widgets/discipline_effects.dart';
import '../widgets/discipline_vibe.dart';
import '../widgets/exhibit_overlap.dart';
import '../widgets/eighth_grade_badge.dart';
import '../widgets/expert_card.dart';
import '../widgets/expert_linkedin.dart';
import '../widgets/manager_replace_dialogs.dart';
import '../widgets/report_content_sheet.dart';
import '../widgets/session_metrics_view.dart';
import '../widgets/summit_home_link.dart';
import 'session_editor_screen.dart';
import 'session_registration_screen.dart';
import 'session_roster_screen.dart';
import 'session_volunteers_screen.dart';

/// Opens [session]'s page in its discipline's world, growing out of [from]
/// (the tapped widget) like the discipline portal. From the discipline page
/// it grows over the same background, so the list seems to swap for the
/// session; from anywhere else it's a full screen in that world.
void openSession(BuildContext context, Session session, {BuildContext? from}) {
  final vibe = _vibeFor(session);
  final size = MediaQuery.sizeOf(context);
  var origin = Offset(size.width / 2, size.height / 2);
  final box = from?.findRenderObject();
  if (box is RenderBox && box.hasSize) {
    origin = box.localToGlobal(box.size.center(Offset.zero));
  }
  Navigator.of(context).push(
    DisciplinePortalRoute<void>(
      origin: origin,
      color: vibe.background,
      builder: (_) => SessionDetailScreen(session: session),
    ),
  );
}

DisciplineVibe _vibeFor(Session s) =>
    DisciplineVibe.forKey(s.disciplineId, name: s.disciplineName);

/// The session page — a vibrant, tabbed view of a single session, drawn in
/// its discipline's world (colors, animated motif and flowing border).
///
/// A horizontal (scrollable) tab bar surfaces tabs based on the viewer's
/// permission:
///   * **Session** (everyone) — the rich "marketing page": hero photo, gallery,
///     description, editor-authored content blocks, and the add/remove-to-my-day
///     action.
///   * **Participants** (admins + volunteers assigned to the session) — roster +
///     attendance.
///   * **Volunteers** (admins, the session's organizers, and its editors) — who's
///     organizing the session, with their numbers; admins also assign/unassign.
///   * **Metrics** (same people as Participants) — the schools and grades of
///     the people registered.
/// Anyone who can edit the session's discipline also gets an Edit action that
/// opens the editor for the main page.
class SessionDetailScreen extends StatefulWidget {
  const SessionDetailScreen({super.key, required this.session});
  final Session session;

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen> {
  // Bumped after returning from the editor to force the About tab to reload its
  // photos (they live in Storage, separate from the catalog row).
  int _refreshToken = 0;

  /// How far a swipe from the left edge has travelled.
  double _swipe = 0;

  Future<void> _openEditor(Session current) async {
    final discipline = appState.disciplines.firstWhere(
      (d) => d.id == current.disciplineId,
      orElse: () => Discipline(
        id: current.disciplineId,
        name: current.disciplineName,
        tagline: '',
        icon: Icons.category,
        sessions: const [],
      ),
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SessionEditorScreen(discipline: discipline, session: current),
      ),
    );
    if (mounted) setState(() => _refreshToken++);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        // Show the latest version from the live catalog so seats/enrolled and
        // page edits stay accurate; fall back to the one we were handed.
        final current = appState.allSessions.firstWhere(
          (s) => s.id == widget.session.id,
          orElse: () => widget.session,
        );

        final canEdit = appState.canManageDiscipline(current.disciplineId);
        // Admins and volunteers who manage this session take attendance; the
        // session's editors also see the people tabs (read-only) so they can
        // follow who's working on which project.
        final canMarkAttendance =
            appState.isAdmin || appState.isManaging(current.id);
        final canSeeRoster = canMarkAttendance || canEdit;
        // Organizers and editors see their co-workers; only admins assign.
        final canSeeVolunteers = canSeeRoster;

        // Build the tab set in a fixed order, tracking labels for the TabBar.
        final tabs = <Tab>[const Tab(text: 'Track')];
        final views = <Widget>[
          _SessionAboutTab(
            key: ValueKey('about-${current.id}-$_refreshToken'),
            session: current,
            canEdit: canEdit,
            onEdit: () => _openEditor(current),
          ),
        ];
        if (canSeeRoster) {
          tabs.add(const Tab(text: 'Participants'));
          views.add(
            SessionRosterView(
              session: current,
              types: const {
                ParticipationType.participant,
                ParticipationType.spectator,
              },
              canMarkAttendance: canMarkAttendance,
              emptyMessage:
                  'No participants have registered for this track '
                  'yet.',
            ),
          );
          tabs.add(const Tab(text: 'Experts'));
          views.add(
            SessionRosterView(
              session: current,
              types: const {ParticipationType.expert},
              canMarkAttendance: canMarkAttendance,
              emptyMessage: 'No experts have registered for this track yet.',
            ),
          );
        }
        if (canSeeVolunteers) {
          tabs.add(const Tab(text: 'Volunteers'));
          views.add(
            SessionVolunteersView(
              session: current,
              canAssign: appState.isAdmin,
            ),
          );
        }
        if (canSeeRoster) {
          tabs.add(const Tab(text: 'Metrics'));
          views.add(SessionMetricsView(session: current));
        }

        final actions = <Widget>[
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit track page',
              onPressed: () => _openEditor(current),
            ),
        ];

        final vibe = _vibeFor(current);
        // A single-tab (plain participant) view needs no tab bar.
        final single = tabs.length == 1;
        final page = Scaffold(
          backgroundColor: vibe.background,
          appBar: AppBar(
            backgroundColor: vibe.background.withValues(alpha: .9),
            foregroundColor: vibe.text,
            systemOverlayStyle: SystemUiOverlayStyle.light,
            title: Text(current.disciplineName),
            actions: [
              ...actions,
              SummitHomeLink(
                vibe: vibe,
                named: MediaQuery.sizeOf(context).width >= 600,
              ),
            ],
            bottom: single
                ? null
                : TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    labelColor: vibe.text,
                    unselectedLabelColor: vibe.textDim,
                    indicatorColor: vibe.accent,
                    dividerColor: Colors.transparent,
                    tabs: tabs,
                  ),
          ),
          body: Stack(
            children: [
              Positioned.fill(
                child: single ? views.first : TabBarView(children: views),
              ),
              // Swipe back from the left edge (the portal route has no
              // built-in back gesture).
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 24,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (_) => _swipe = 0,
                  onHorizontalDragUpdate: (e) => _swipe += e.delta.dx,
                  onHorizontalDragEnd: (e) {
                    if (_swipe > 70 || (e.primaryVelocity ?? 0) > 500) {
                      Navigator.of(context).maybePop();
                    }
                  },
                ),
              ),
            ],
          ),
        );
        return Theme(
          data: vibe.theme,
          child: single
              ? page
              : DefaultTabController(length: tabs.length, child: page),
        );
      },
    );
  }
}

/// The main "Session" tab — the rich page. Loads the session's gallery photos
/// (Storage) once, and renders the hero, info, description, content blocks,
/// gallery and the day-plan action.
class _SessionAboutTab extends StatefulWidget {
  const _SessionAboutTab({
    super.key,
    required this.session,
    required this.canEdit,
    required this.onEdit,
  });

  final Session session;
  final bool canEdit;
  final VoidCallback onEdit;

  @override
  State<_SessionAboutTab> createState() => _SessionAboutTabState();
}

class _SessionAboutTabState extends State<_SessionAboutTab> {
  /// True while a registration call is running, so a second tap can't toggle
  /// the session straight back off.
  bool _busy = false;

  /// Runs one registration [call] at a time. Returns null when a call is
  /// already running, or when it throws (offline, or the session was just
  /// deleted); the second case shows a snackbar.
  Future<AddResult?> _guarded(Future<AddResult> Function() call) async {
    if (_busy) return null;
    _busy = true;
    try {
      return await call();
    } catch (e) {
      if (kDebugMode) debugPrint('Registration failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                "Couldn't update your day. Check your connection and try again.",
              ),
            ),
          );
      }
      return null;
    } finally {
      _busy = false;
    }
  }

  List<GalleryPhoto> _photos = const [];

  /// The viewer's project for this session (solo, or their team + code), shown
  /// once they've registered as a participant. Null when not loaded/answered.
  MyProject? _project;
  bool _projectLoaded = false;

  /// The verified experts serving in this track, with their cards. The
  /// Experts section only shows once at least one has signed up.
  List<PublicExpert> _experts = const [];

  @override
  void initState() {
    super.initState();
    _loadPhotos();
    _loadProject();
    _loadExperts();
    // Teammates may have changed plans since the schedule loaded.
    if (appState.exhibitTeams.isNotEmpty || widget.session.teamExhibit) {
      appState.loadExhibitTeams();
    }
  }

  /// Best-effort: without it the page just leaves out the Experts section.
  /// No fallback to the names-only list, which doesn't check verification.
  Future<void> _loadExperts() async {
    try {
      final list = await peopleRepository.sessionExpertProfiles(
        widget.session.id,
      );
      if (mounted) setState(() => _experts = list);
    } catch (_) {}
  }

  /// The signed-in expert's own card on a track they serve in while they wait
  /// for verification (only they see it).
  PublicExpert? _ownPendingCard(Session s) {
    final p = appState.profile;
    if (p == null ||
        !p.awaitingBeamentorVerification ||
        appState.participationOf(s.id) != ParticipationType.expert ||
        _experts.any((e) => e.id == p.id)) {
      return null;
    }
    return PublicExpert.own(
      id: p.id,
      name: p.fullName,
      details: p.details,
      photoBase: peopleRepository.photoBase,
      tracks: [
        for (final t in appState.myExpertSessions)
          ExpertTrack(id: t.id, title: t.title, disciplineId: t.disciplineId),
      ],
    );
  }

  Future<void> _loadProject() async {
    if (appState.participationOf(widget.session.id) !=
        ParticipationType.participant) {
      if (mounted) setState(() => _project = null);
      return;
    }
    MyProject? project;
    try {
      project = await appState.myProject(widget.session);
    } catch (_) {
      project = null;
    }
    if (!mounted) return;
    setState(() {
      _project = project;
      _projectLoaded = true;
    });
  }

  Future<void> _loadPhotos() async {
    final photos = await sessionMediaRepository.fetchPhotos(widget.session.id);
    if (!mounted) return;
    setState(() => _photos = photos);
  }

  /// Entry point for the "Add to my day" button and the suggested-session Add.
  /// Routes by role: the Parent/Spectator role auto-spectates; everyone else
  /// picks a mode, and participating collects the session's questions first.
  ///
  /// Someone on a team at a TechVerse exhibit can add a track that overlaps
  /// it, after a warning (models/exhibit_teams.dart).
  Future<void> _addToDay(Session s) async {
    // An organizer can still manage a track; nobody can sign up.
    if (_signUpClosed) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text(registrationClosedMessage)),
        );
      return;
    }
    final overlap = appState.overlapFor(s);
    final (during, alongside) = switch (overlap) {
      ExhibitOverlap(:final during, :final alongside) => (during, alongside),
      _ => (const <({ExhibitTeam team, Session exhibit})>[], const <Session>[]),
    };
    var confirmed = false;
    if (during.isNotEmpty) {
      confirmed = await showAwayWarning(context, [
        for (final d in during) awayWarning(s, d.team, d.exhibit),
      ]);
      if (!confirmed || !mounted) return;
    }
    if (appState.autoSpectates) {
      await _register(
        s,
        ParticipationType.spectator,
        confirmOverlap: confirmed,
      );
      return;
    }
    final modes = appState.myAddModes;
    // A single non-manage option (shouldn't happen for these roles, but be safe)
    // still deserves the chooser so the user knows what they're agreeing to.
    final mode = await _pickAddMode(s, modes, teamOnly: alongside.isNotEmpty);
    if (mode == null || !mounted) return;

    if (mode == AddMode.manage) {
      await _setManage(s, true);
      return;
    }
    final type = mode.participationType!;
    if (type == ParticipationType.participant &&
        appState.participationLimitReached) {
      final cap = appState.maxParticipating;
      _showBlockedDialog(
        participationLimitTitle,
        'You can participate in up to $cap tracks for now. You can still '
        'spectate as many as you like.',
      );
      return;
    }
    if (type == ParticipationType.participant && !s.registrationAsksAnything) {
      // Workshops and the like ask nothing: register straight away.
      await _register(s, type, confirmOverlap: confirmed);
    } else if (type == ParticipationType.participant) {
      // Every participant answers the built-in solo/team question, plus any
      // questions the session's editors added.
      final form = await Navigator.of(context).push(
        MaterialPageRoute<RegistrationFormResult>(
          fullscreenDialog: true,
          builder: (_) => SessionRegistrationScreen(
            session: s,
            soloBlocked: _soloBlocked(s),
          ),
        ),
      );
      if (form == null || !mounted) return; // cancelled
      // Joining an exhibit with a team over a track already on their day.
      if (alongside.isNotEmpty && form.project.action != ProjectAction.solo) {
        confirmed = await showAwayWarning(context, [
          joinExhibitWarning(
            s,
            alongside,
            joining: form.project.action == ProjectAction.joinTeam,
          ),
        ]);
        if (!confirmed || !mounted) return;
      }
      await _register(
        s,
        type,
        answers: form.answers,
        project: form.project,
        confirmOverlap: confirmed,
      );
    } else if (type == ParticipationType.expert) {
      // Where their card will show, and the LinkedIn question, first.
      final go = await showServeAsExpertSheet(context, trackTitle: s.title);
      if (go != true || !mounted) return;
      await _register(s, type, confirmOverlap: confirmed);
    } else {
      await _register(s, type, confirmOverlap: confirmed);
    }
  }

  /// Sign-up is off for everyone (`website_registration_open`).
  bool get _signUpClosed => appState.summitStatus.registrationOpen == false;

  /// Reads the answers they gave on joining. Null, after saying so, when they
  /// didn't load: saving without them would erase them.
  Future<Map<String, String>?> _savedAnswers(Session s) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      return await appState.myAnswers(s);
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text("Couldn't load your answers. Try again."),
          ),
        );
      return null;
    }
  }

  /// Why the user can't be at exhibit [s] solo, or null.
  String? _soloBlocked(Session s) => soloBlockedReason([
    for (final t in appState.tracksDuringExhibit(s)) t.title,
  ]);

  /// Shows the role-appropriate mode chooser. Returns the chosen [AddMode], or
  /// null if dismissed. Past [s]'s participant deadline, Participate is shown
  /// but disabled, so people see why they can only spectate. [teamOnly] at an
  /// exhibit over a track they already have, where only a team works.
  Future<AddMode?> _pickAddMode(
    Session s,
    List<AddMode> modes, {
    bool teamOnly = false,
  }) {
    final theme = Theme.of(context);
    final isVolunteer = appState.isVolunteer;
    final deadline = s.participantDeadline;
    // Spectating is open to every grade.
    final gradeBlock = appState.gradeBlockFor(s);
    String blurb(AddMode m) => m == AddMode.participate && teamOnly
        ? 'You already have another track at this time, so you can only join '
              'this exhibit with a team.'
        : m.blurb;
    return showModalBottomSheet<AddMode>(
      context: context,
      showDragHandle: true,
      // As tall as it needs, and scrolls past that: with large text or on a
      // phone on its side the choices don't fit.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Add ${s.title} to my day',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (s.spectateOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    'This track only allows spectating since it is a fireside '
                    'chat.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              for (final m in modes)
                if (m == AddMode.participate &&
                    (s.spectateOnly || gradeBlock != null))
                  const SizedBox.shrink()
                else if (m == AddMode.participate && s.participationClosed)
                  ListTile(
                    enabled: false,
                    leading: Icon(m.icon),
                    title: Text(m.title),
                    subtitle: Text(
                      'Registration to participate closed on '
                      '${formatDeadline(deadline!)}.',
                    ),
                  )
                else if (teamOnly &&
                    (m == AddMode.spectate || m == AddMode.expert))
                  ListTile(
                    enabled: false,
                    leading: Icon(m.icon),
                    title: Text(m.title),
                    subtitle: const Text(
                      'You already have another track at this time.',
                    ),
                  )
                else
                  ListTile(
                    leading: Icon(m.icon, color: theme.colorScheme.primary),
                    title: Text(m.title),
                    subtitle: Text(
                      m == AddMode.participate && deadline != null
                          ? '${blurb(m)} Closes ${formatDeadline(deadline)}.'
                          : blurb(m),
                    ),
                    onTap: () => Navigator.of(ctx).pop(m),
                  ),
              if (isVolunteer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'To manage this track, an organizer has to assign you. '
                          "You'll be notified if they do.",
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  /// Lets a registered participant revise their project (solo ↔ team, a
  /// different team, a renamed project) and the answers they gave on joining.
  Future<void> _editRegistration(Session s) async {
    final messenger = ScaffoldMessenger.of(context);
    final answers = await _savedAnswers(s);
    if (answers == null || !mounted) return;
    final form = await Navigator.of(context).push(
      MaterialPageRoute<RegistrationFormResult>(
        fullscreenDialog: true,
        builder: (_) => SessionRegistrationScreen(
          session: s,
          editing: true,
          initialProject: _project,
          initialAnswers: answers,
          soloBlocked: _soloBlocked(s),
        ),
      ),
    );
    if (form == null || !mounted) return;
    // Leaving the current team (to go solo, start a new one, or join another)
    // means an owner with teammates hands the team over first.
    final current = _project;
    final leavingTeam =
        current != null &&
        current.isTeam &&
        switch (form.project.action) {
          ProjectAction.stayOnTeam => false,
          ProjectAction.joinTeam =>
            normalizeTeamCode(form.project.teamCode ?? '') != current.teamCode,
          _ => true,
        };
    String? newOwnerId;
    if (leavingTeam) {
      final handOff = await _handOffIfNeeded(s, action: 'leave');
      if (!handOff.proceed || !mounted) return;
      newOwnerId = handOff.newOwnerId;
    }
    messenger.hideCurrentSnackBar();
    try {
      final project = await appState.updateMyRegistration(
        s,
        answers: form.answers,
        project: form.project,
        newOwnerId: newOwnerId,
      );
      if (!mounted) return;
      setState(() => _project = project);
      if (form.project.action == ProjectAction.createTeam &&
          project.teamCode != null) {
        await _showTeamCode(project.teamCode!, project.projectName);
      } else {
        messenger.showSnackBar(
          const SnackBar(content: Text('Your registration was updated')),
        );
      }
    } on TeamCodeException catch (e) {
      _showBlockedDialog('Couldn\'t update your team', e.message);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't save your changes. Try again.")),
      );
    }
  }

  /// Re-reads the user's project (teammates may have joined since the page
  /// loaded) and, when they own a team that still has others on it, asks which
  /// teammate takes over. `proceed` is false if they back out.
  Future<({bool proceed, String? newOwnerId})> _handOffIfNeeded(
    Session s, {
    required String action,
  }) async {
    MyProject? fresh;
    try {
      fresh = await appState.myProject(s);
    } catch (_) {
      fresh = _project;
    }
    if (!mounted) return (proceed: false, newOwnerId: null);
    if (fresh == null || !fresh.mustHandOff) {
      return (proceed: true, newOwnerId: null);
    }
    final id = await _pickNewOwner(
      fresh,
      title: 'Choose a new owner',
      blurb:
          'You own "${fresh.projectName}". Pick the teammate who takes it '
          'over before you $action.',
    );
    return (proceed: id != null, newOwnerId: id);
  }

  /// A sheet listing [p]'s other members; returns the chosen member's id.
  Future<String?> _pickNewOwner(
    MyProject p, {
    required String title,
    required String blurb,
  }) {
    final theme = Theme.of(context);
    final candidates = [
      for (final m in p.members)
        if (!m.isOwner && m.id.isNotEmpty) m,
    ];
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: Text(title, style: theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  blurb,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final m in candidates)
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text(m.name),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(ctx).pop(m.id),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  /// Leaves the user's team and keeps them registered as a solo participant.
  Future<void> _leaveTeam(Session s) async {
    final messenger = ScaffoldMessenger.of(context);
    final blocked = _soloBlocked(s);
    if (blocked != null) {
      _showBlockedDialog("You can't go solo yet", blocked);
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _LeaveTeamDialog(
        initialProjectName: _project?.projectName ?? '',
        // Only asked where the track still asks for a project name.
        prompt: s.askParticipantQuestions && s.askProjectName
            ? s.projectPrompt
            : null,
      ),
    );
    if (name == null || !mounted) return;
    final handOff = await _handOffIfNeeded(s, action: 'leave');
    if (!handOff.proceed || !mounted) return;
    final answers = await _savedAnswers(s);
    if (answers == null || !mounted) return;
    try {
      final project = await appState.updateMyRegistration(
        s,
        answers: answers,
        project: ProjectChoice.solo(name),
        newOwnerId: handOff.newOwnerId,
      );
      if (!mounted) return;
      setState(() => _project = project);
      messenger.showSnackBar(
        const SnackBar(
          content: Text("You left the team. You're now registered solo."),
        ),
      );
    } on TeamCodeException catch (e) {
      _showBlockedDialog("Couldn't leave the team", e.message);
      _loadProject();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't leave the team. Try again.")),
      );
    }
  }

  /// Lets a team owner take [member] off the team (e.g. someone who got the
  /// code but isn't really a teammate). They stay registered for the session.
  Future<void> _removeMember(Session s, TeamMember member) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${member.name}?'),
        content: const Text(
          "They'll be taken off your team but stay registered for this "
          "track, and they'll be notified. They won't be able to rejoin "
          'your team with its code.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await appState.removeTeamMember(s, member.id);
      messenger.showSnackBar(
        SnackBar(content: Text('Removed ${member.name} from your team')),
      );
    } on TeamCodeException catch (e) {
      _showBlockedDialog("Couldn't remove them", e.message);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't remove them. Try again.")),
      );
    }
    _loadProject();
  }

  /// Lets a team owner hand the team to a teammate while staying on it.
  Future<void> _transferOwnership(Session s) async {
    final messenger = ScaffoldMessenger.of(context);
    MyProject? fresh;
    try {
      fresh = await appState.myProject(s);
    } catch (_) {
      fresh = _project;
    }
    if (fresh == null || !fresh.mustHandOff || !mounted) return;
    final id = await _pickNewOwner(
      fresh,
      title: 'Transfer ownership',
      blurb:
          "Pick the teammate who'll own \"${fresh.projectName}\". You'll "
          'stay on the team.',
    );
    if (id == null || !mounted) return;
    try {
      await appState.transferTeamOwnership(s, id);
      final name = fresh.members.firstWhere((m) => m.id == id).name;
      messenger.showSnackBar(
        SnackBar(content: Text('$name now owns the team')),
      );
    } on TeamCodeException catch (e) {
      _showBlockedDialog("Couldn't transfer ownership", e.message);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't transfer ownership. Try again."),
        ),
      );
    }
    _loadProject();
  }

  /// Shows a newly created team's code, ready to copy and share.
  Future<void> _showTeamCode(String code, String projectName) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.groups_outlined),
        title: const Text('Your team is ready'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (projectName.isNotEmpty) ...[
              Text(
                projectName,
                textAlign: TextAlign.center,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
            ],
            _TeamCodeChip(code: code),
            const SizedBox(height: 16),
            const Text(
              'Share this code with your teammates. They enter it when they '
              'register for this track to join your team. You can always '
              'find it again on this page.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  /// Registers [s] under [type], surfacing full/conflict blocks.
  /// [confirmOverlap] once they've agreed to be away from their exhibit.
  Future<void> _register(
    Session s,
    ParticipationType type, {
    Map<String, String> answers = const {},
    ProjectChoice? project,
    bool confirmOverlap = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await _guarded(
      () => appState.toggle(
        s,
        type: type,
        answers: answers,
        project: project,
        confirmOverlap: confirmOverlap,
      ),
    );
    if (result == null || !mounted) return;
    messenger.hideCurrentSnackBar();
    if (s.id == widget.session.id) {
      _loadProject();
      _loadExperts();
    }
    switch (result.outcome) {
      case AddOutcome.added:
        if (type == ParticipationType.expert) _loadExperts();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Added "${s.title}" (${type.chipLabel.toLowerCase()})',
            ),
          ),
        );
        if (result.teamCode != null) {
          // Named for them when the track doesn't ask for a project name.
          var name = project?.projectName ?? '';
          if (name.isEmpty) {
            try {
              name = (await appState.myProject(s))?.projectName ?? '';
            } catch (_) {
              // The code is what matters.
            }
            if (!mounted) return;
          }
          await _showTeamCode(result.teamCode!, name);
        }
      case AddOutcome.removed:
        messenger.showSnackBar(
          SnackBar(content: Text('Removed "${s.title}" from your day')),
        );
      case AddOutcome.invalidProject:
        final limit =
            result.message != null &&
            (result.message == participationLimitMessage ||
                result.message!.contains('participate in up to'));
        _showBlockedDialog(
          limit ? participationLimitTitle : "Couldn't register",
          result.message ?? 'Check your project details and try again.',
        );
      case AddOutcome.full:
        _showBlockedDialog(
          'Track full',
          'This track has reached its capacity of ${s.capacity}. '
              'You can still join the waitlist on the day.',
        );
      case AddOutcome.conflict:
        // Their day changed since this page loaded: warn now, as adding would
        // have.
        if (result.conflictKind == ConflictKind.exhibitTeam &&
            !confirmOverlap) {
          await appState.loadSchedule();
          if (!mounted) return;
          if (appState.overlapFor(s) case ExhibitOverlap(
            :final during,
            :final alongside,
          )) {
            final ok = await showAwayWarning(context, [
              for (final d in during) awayWarning(s, d.team, d.exhibit),
              if (alongside.isNotEmpty)
                joinExhibitWarning(
                  s,
                  alongside,
                  joining: project?.action == ProjectAction.joinTeam,
                ),
            ]);
            if (!ok || !mounted) return;
            return _register(
              s,
              type,
              answers: answers,
              project: project,
              confirmOverlap: true,
            );
          }
        }
        // Only admins can stop managing; volunteers are assigned by one.
        final unmanageHint = appState.isAdmin
            ? ' Stop managing that one first to add this.'
            : appState.isVolunteer
            ? ' Ask an organizer to take you off that one first.'
            : '';
        _showBlockedDialog('Time conflict', switch (result.conflictKind) {
          ConflictKind.managingThis =>
            "You're managing this track, so you can't also sign up "
                'for it.',
          ConflictKind.managing =>
            'This overlaps with "${result.conflictingTitle}", which '
                "you're managing.$unmanageHint",
          ConflictKind.exhibitingSolo =>
            'This overlaps with "${result.conflictingTitle}", where you\'re '
                'exhibiting solo, so you need to be there the whole time. '
                'Only people exhibiting with a team can add another track at '
                'the same time.',
          ConflictKind.exhibitNeedsTeam =>
            'This overlaps with "${result.conflictingTitle}", which is '
                'already on your schedule. You can keep both only if you '
                'exhibit with a team, so a teammate can be at your exhibit '
                "while you're away. To exhibit solo, remove "
                '"${result.conflictingTitle}" first.',
          _ =>
            'This overlaps with "${result.conflictingTitle}", which is '
                'already on your schedule. Remove that one first to add '
                'this.',
        });
      case AddOutcome.participationClosed:
        final deadline = s.participantDeadline;
        final when = deadline == null ? '' : ' on ${formatDeadline(deadline)}';
        _showBlockedDialog(
          'Participant registration closed',
          'Registration to participate closed$when. You can still add this '
              'track as a spectator while seats are left.',
        );
    }
  }

  /// Removes [s] from the day (toggles the registration off). A team owner
  /// with teammates picks a new owner first.
  Future<void> _removeFromDay(Session s) async {
    final messenger = ScaffoldMessenger.of(context);
    String? newOwnerId;
    if (appState.participationOf(s.id) == ParticipationType.participant) {
      final handOff = await _handOffIfNeeded(s, action: 'remove this track');
      if (!handOff.proceed || !mounted) return;
      newOwnerId = handOff.newOwnerId;
    }
    final result = await _guarded(
      () => appState.toggle(s, newOwnerId: newOwnerId),
    );
    if (result == null || !mounted) return;
    if (result.outcome == AddOutcome.invalidProject) {
      _showBlockedDialog(
        "Couldn't remove this track",
        result.message ?? 'Try again.',
      );
      _loadProject();
      return;
    }
    if (s.id == widget.session.id) setState(() => _project = null);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result.outcome == AddOutcome.removed
                ? 'Removed "${s.title}" from your day'
                : 'Updated your day',
          ),
        ),
      );
  }

  /// Admin self-manage toggle for [s].
  Future<void> _setManage(Session s, bool manage) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await _guarded(() => appState.setManage(s, manage));
    if (result == null || !mounted) return;
    messenger.hideCurrentSnackBar();
    switch (result.outcome) {
      case AddOutcome.added:
        messenger.showSnackBar(
          SnackBar(content: Text('You\'re now managing "${s.title}"')),
        );
      case AddOutcome.removed:
        messenger.showSnackBar(
          SnackBar(content: Text('Stopped managing "${s.title}"')),
        );
      case AddOutcome.conflict:
        // Managing wins: offer to take what clashes off the admin's day.
        final me = appState.profile?.id;
        final items = me == null
            ? null
            : await assignmentRepository.previewManagerAssignment(s.id, me);
        if (!mounted) return;
        if (items != null && items.isNotEmpty) {
          final ok = await showReplaceScheduleDialog(
            context,
            personName: null,
            sessionTitle: s.title,
            items: items,
          );
          if (!ok || !mounted) return;
          try {
            await appState.manageReplacingConflicts(s);
            messenger.showSnackBar(
              SnackBar(content: Text('You\'re now managing "${s.title}"')),
            );
          } catch (_) {
            messenger.showSnackBar(
              const SnackBar(
                content: Text("Couldn't update your day. Try again."),
              ),
            );
          }
          return;
        }
        _showBlockedDialog(
          'Time conflict',
          result.conflictKind == ConflictKind.registeredThis
              ? "You're signed up for this track. Remove it from your day "
                    'first to manage it.'
              : 'Managing this overlaps with "${result.conflictingTitle}", '
                    'which is already on your schedule.',
        );
      case AddOutcome.full:
      case AddOutcome.invalidProject:
      case AddOutcome.participationClosed:
        break; // not applicable to managing
    }
  }

  void _showBlockedDialog(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  /// The Expert / Experts section under About this track.
  List<Widget> _expertsSection(Session s, ThemeData theme) {
    final own = _ownPendingCard(s);
    final shown = [..._experts, ?own];
    if (shown.isEmpty) return const [];
    final accent = _vibeFor(s).accent;
    return [
      const SizedBox(height: 24),
      Text(
        shown.length == 1 ? 'Expert' : 'Experts',
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      for (final e in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ExpertCard(expert: e, accent: accent),
        ),
      if (own != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.amber.withValues(alpha: .12),
            border: Border.all(color: Colors.amber.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(ownExpertCardNote, style: theme.textTheme.bodySmall),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = widget.session;
    final registered = appState.isRegistered(current.id);
    // A volunteer assigned (by an admin) to manage this session can't add/remove
    // it themselves — it's already on their schedule.
    final managing = appState.isManaging(current.id);
    // The big top photo: the explicit hero, or the first gallery photo when no
    // hero was set, so a session with any photo always has a banner.
    final heroUrl =
        current.heroImageUrl ??
        (_photos.isNotEmpty ? _photos.first.imageUrl : null);
    // The hero is one of the folder's files; keep it out of the strip.
    final gallery = [
      for (final p in _photos)
        if (p.imageUrl != heroUrl) p,
    ];
    // More sessions in this discipline that fit an open slot on their schedule.
    final suggested = appState.suggestedSessions(current);

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (heroUrl != null) _HeroImage(url: heroUrl),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(current.title, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 16),
              _InfoRow(icon: Icons.schedule, text: current.timeLabel),
              if (kSessionRoomsEnabled)
                _InfoRow(icon: Icons.place, text: current.roomLabel),
              if (current.spectateOnly)
                const _InfoRow(
                  icon: Icons.visibility_outlined,
                  text: 'Spectate only',
                ),
              _InfoRow(icon: Icons.groups, text: current.seatsLabel),
              // An 8th-grade participant sees whether they can participate.
              if (appState.isEighthGradeParticipant && !current.spectateOnly)
                current.allowEighthGraders
                    ? const Padding(
                        padding: EdgeInsets.only(top: 4, bottom: 6),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: EighthGradeBadge(),
                        ),
                      )
                    : const _InfoRow(
                        icon: Icons.visibility_outlined,
                        text: 'You can spectate this track.',
                      ),
              for (final t in appState.exhibitsMissedFor(current))
                DuringYourExhibit(team: t),
              if (appState.exhibitTeamFor(current.id) case final team?)
                WhoIsAway(team: team),
              if (current.participantDeadline != null || widget.canEdit) ...[
                const SizedBox(height: 12),
                _ParticipantDeadlineCard(
                  session: current,
                  registered: registered || managing,
                  canEdit: widget.canEdit,
                ),
              ],
              const SizedBox(height: 20),
              Text('About this track', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(current.description, style: theme.textTheme.bodyLarge),
              ..._expertsSection(current, theme),
              // Editor-authored content sections.
              for (final block in current.pageBlocks)
                if (block.title.trim().isNotEmpty ||
                    block.body.trim().isNotEmpty) ...[
                  const SizedBox(height: 20),
                  if (block.title.trim().isNotEmpty)
                    Text(block.title, style: theme.textTheme.titleMedium),
                  if (block.title.trim().isNotEmpty) const SizedBox(height: 8),
                  if (block.body.trim().isNotEmpty)
                    Text(block.body, style: theme.textTheme.bodyLarge),
                ],
              if (gallery.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text('Gallery', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
        if (gallery.isNotEmpty) _Gallery(photos: gallery),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 28),
              if (managing)
                _ManagingCard(
                  // An admin who self-managed (or manages any session) can stop;
                  // a volunteer was assigned by an admin and cannot.
                  onStop: appState.isAdmin
                      ? () => _setManage(current, false)
                      : null,
                )
              else if (registered) ...[
                _RegisteredStatus(
                  type:
                      appState.participationOf(current.id) ??
                      ParticipationType.participant,
                ),
                if (appState.participationOf(current.id) ==
                    ParticipationType.participant) ...[
                  if (_projectLoaded &&
                      (current.registrationAsksAnything ||
                          _project != null)) ...[
                    const SizedBox(height: 12),
                    _ProjectCard(
                      sessionId: current.id,
                      project: _project,
                      onLeave: () => _leaveTeam(current),
                      onTransfer: () => _transferOwnership(current),
                      onRemoveMember: (m) => _removeMember(current, m),
                    ),
                  ],
                  // Someone still on a team from before can always go solo.
                  if (current.registrationAsksAnything ||
                      (_project?.isTeam ?? false)) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _editRegistration(current),
                      icon: const Icon(Icons.edit_note),
                      label: Text(
                        _projectLoaded && _project == null
                            ? 'Add my project details'
                            : 'Edit my registration',
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => _removeFromDay(current),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.errorContainer,
                    foregroundColor: theme.colorScheme.onErrorContainer,
                  ),
                  icon: const Icon(Icons.remove_circle),
                  label: const Text('Remove from my day'),
                ),
              ] else
                _AddToDayButton(
                  blocked: _signUpClosed
                      ? registrationClosedMessage
                      : appState.clashFor(current) != null
                      ? clashNote
                      : null,
                  clash: _signUpClosed ? null : appState.clashFor(current),
                  onAdd: () => _addToDay(current),
                ),
              if (widget.canEdit) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: widget.onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit track page'),
                ),
              ],
              if (suggested.isNotEmpty) ...[
                const SizedBox(height: 28),
                const Divider(),
                const SizedBox(height: 12),
                Text(
                  'Tracks similar to this',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'More in ${current.disciplineName} that fit an open slot on '
                  'your schedule.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  // The card's text grows with the phone's text size.
                  height: 120 + MediaQuery.textScalerOf(context).scale(152),
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.zero,
                    clipBehavior: Clip.none,
                    itemCount: suggested.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, i) {
                      final s = suggested[i];
                      return _SuggestedSessionCard(
                        // Keyed so a card never keeps another session's photo
                        // when the list shifts after an add.
                        key: ValueKey(s.id),
                        session: s,
                        onOpen: () => openSession(context, s),
                        onAdd: () => _addToDay(s),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The track page's "Add to my day" button. Greyed out with the website's note
/// while sign-up is closed, or when the track overlaps one already on the
/// person's day; tapping it shows the note too.
class _AddToDayButton extends StatelessWidget {
  const _AddToDayButton({
    required this.blocked,
    required this.clash,
    required this.onAdd,
  });

  /// Why it can't be added, or null when it can.
  final String? blocked;

  /// The track on their day it overlaps, when that is the reason.
  final Session? clash;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = blocked;
    if (note == null) {
      return FilledButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add),
        label: const Text('Add to my day'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(note))),
          child: const AbsorbPointer(
            child: FilledButton(
              onPressed: null,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add),
                  SizedBox(width: 8),
                  Text('Add to my day'),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          [
            note,
            if (clash case final c?) 'It overlaps "${c.title}".',
          ].join(' '),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// A fixed-width card for a suggested session in the horizontal rail: a hero
/// photo on top, then title, time/seats, and a one-tap Add. Shown only for
/// sessions that fit an open slot (see [AppState.suggestedSessions]).
class _SuggestedSessionCard extends StatefulWidget {
  const _SuggestedSessionCard({
    super.key,
    required this.session,
    required this.onOpen,
    required this.onAdd,
  });

  final Session session;
  final VoidCallback onOpen;
  final VoidCallback onAdd;

  @override
  State<_SuggestedSessionCard> createState() => _SuggestedSessionCardState();
}

class _SuggestedSessionCardState extends State<_SuggestedSessionCard> {
  // The card's banner: the session's explicit hero, or its first gallery photo.
  String? _imageUrl;

  @override
  void initState() {
    super.initState();
    _imageUrl = widget.session.heroImageUrl;
    if (_imageUrl == null) _resolveFromGallery();
  }

  Future<void> _resolveFromGallery() async {
    final photos = await sessionMediaRepository.fetchPhotos(widget.session.id);
    if (!mounted || photos.isEmpty) return;
    setState(() => _imageUrl = photos.first.imageUrl);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = widget.session;
    return SizedBox(
      width: 230,
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: widget.onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: _imageUrl == null
                    ? Container(
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.photo_outlined,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : CachedNetworkImage(
                        imageUrl: _imageUrl!,
                        fit: BoxFit.cover,
                        memCacheWidth: 1200,
                        errorWidget: (_, _, _) => Container(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.title,
                      style: theme.textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${s.timeLabel} · ${s.seatsLeft} '
                      'seat${s.seatsLeft == 1 ? '' : 's'} left',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: widget.onAdd,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width hero banner for the session page.
class _HeroImage extends StatelessWidget {
  const _HeroImage({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        memCacheWidth: 1200,
        errorWidget: (_, _, _) => Container(
          color: theme.colorScheme.surfaceContainerHighest,
          child: Icon(
            Icons.image_not_supported_outlined,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        placeholder: (_, _) => Container(
          color: theme.colorScheme.surfaceContainerHighest,
          child: const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }
}

/// A horizontal gallery strip of the session's photos.
class _Gallery extends StatelessWidget {
  const _Gallery({required this.photos});
  final List<GalleryPhoto> photos;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 160,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) => ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CachedNetworkImage(
            imageUrl: photos[i].imageUrl,
            width: 220,
            fit: BoxFit.cover,
            memCacheWidth: 660,
            errorWidget: (_, _, _) => Container(
              width: 220,
              color: theme.colorScheme.surfaceContainerHighest,
              child: Icon(
                Icons.broken_image_outlined,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// Spells out the session's participant deadline: when registering to
/// participate closes (or that it has), and that spectating stays open while
/// seats are left. Editors also see it when no deadline is set, with a pointer
/// to where they set one.
class _ParticipantDeadlineCard extends StatelessWidget {
  const _ParticipantDeadlineCard({
    required this.session,
    required this.registered,
    required this.canEdit,
  });

  final Session session;

  /// Whether the viewer already has this session on their day.
  final bool registered;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final deadline = session.participantDeadline;
    final editorNote = canEdit ? ' You can change this in the editor.' : '';
    final seats = session.seatsLeft;
    final afterClose = session.isFull
        ? 'The track is also full, so there are no spots left to spectate.'
        : registered && !canEdit
        ? 'People who registered before then keep their spot.'
        : 'You can still register to spectate. $seats '
              'spot${seats == 1 ? '' : 's'} left.';

    final (
      IconData icon,
      String title,
      String body,
      Color bg,
      Color fg,
    ) = switch (deadline) {
      null => (
        Icons.event_note_outlined,
        'No participant deadline',
        'People can register to participate any time while seats are left. '
            'Set a deadline in the editor to close participant registration '
            'at a specific date and time.',
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      final d when session.participationClosed => (
        Icons.event_busy,
        'Participant registration closed',
        'It closed on ${formatDeadline(d)}. $afterClose$editorNote',
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
      final d => (
        Icons.how_to_reg_outlined,
        'Register to participate by ${formatDeadline(d)}',
        'After that, nobody can register to participate, but people can '
            'still register to spectate while seats are left.$editorNote',
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(color: fg),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: theme.textTheme.bodySmall?.copyWith(color: fg),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The "you're managing this session" card. When [onStop] is set (an admin), it
/// offers a "Stop managing" action; a volunteer (null) sees the read-only note
/// that an admin put it on their schedule.
class _ManagingCard extends StatelessWidget {
  const _ManagingCard({this.onStop});
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.assignment_ind,
                size: 20,
                color: theme.colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  onStop != null
                      ? "You're managing this track."
                      : "You're managing this track. It was added to your "
                            'schedule by an organizer.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          if (onStop != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: onStop,
                icon: const Icon(Icons.close, size: 18),
                label: const Text('Stop managing'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A small status line shown when the user has this session on their day,
/// telling them how they joined (participating / spectating / expert).
class _RegisteredStatus extends StatelessWidget {
  const _RegisteredStatus({required this.type});
  final ParticipationType type;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.event_available,
            size: 20,
            color: theme.colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              type.statusLabel,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The participant's project on the session page: solo, or their team with
/// its shareable code and members. A null [project] means they registered
/// before the team question existed and haven't answered it yet.
class _ProjectCard extends StatelessWidget {
  const _ProjectCard({
    required this.sessionId,
    required this.project,
    required this.onLeave,
    required this.onTransfer,
    required this.onRemoveMember,
  });
  final String sessionId;
  final MyProject? project;
  final VoidCallback onLeave;
  final VoidCallback onTransfer;

  /// Owner only: take a teammate off the team.
  final ValueChanged<TeamMember> onRemoveMember;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = project;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                p == null
                    ? Icons.help_outline
                    : p.isTeam
                    ? Icons.groups_outlined
                    : Icons.person_outline,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Text(
                p == null
                    ? 'Your project'
                    : p.isTeam
                    ? 'Team project'
                    : 'Solo project',
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (p == null)
            Text(
              "Let the organizers know whether you're working solo or on a "
              'team, and what your project is.',
              style: theme.textTheme.bodyMedium,
            )
          else ...[
            Text(p.projectName, style: theme.textTheme.titleMedium),
            if (p.isTeam && p.teamCode != null) ...[
              const SizedBox(height: 12),
              _TeamCodeChip(code: p.teamCode!),
              const SizedBox(height: 8),
              Text(
                'Share this code with teammates so they can join when they '
                'register for this track.',
                style: muted,
              ),
            ],
            if (p.isTeam && p.members.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Team members', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final m in p.members)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(
                        m.isOwner ? Icons.star_rounded : Icons.person_outline,
                        size: 18,
                        color: m.isOwner
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          m.isOwner ? '${m.name} · Owner' : m.name,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      // The owner can take anyone else off the team.
                      if (p.isOwner && !m.isOwner && m.id.isNotEmpty)
                        IconButton(
                          tooltip: 'Remove ${m.name} from the team',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(
                            Icons.person_remove_outlined,
                            size: 20,
                          ),
                          color: theme.colorScheme.error,
                          onPressed: () => onRemoveMember(m),
                        ),
                    ],
                  ),
                ),
              if (p.teamsAllowed) ...[
                const SizedBox(height: 6),
                Text(
                  'Your team can have up to ${p.maxTeamSize} members.',
                  style: muted,
                ),
              ],
            ],
            if (p.isTeam) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: onLeave,
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Leave team and continue solo'),
                  ),
                  if (p.mustHandOff)
                    TextButton.icon(
                      onPressed: onTransfer,
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: const Text('Transfer ownership'),
                    ),
                ],
              ),
              // Alone on the team, there is nobody else's work to report.
              if (p.members.any((m) => m.id != appState.profile?.id))
                ReportButton(
                  label: 'Report project or teammate',
                  title: 'Report project or teammate',
                  target: ReportTarget.project(sessionId),
                  projectName: p.projectName,
                  people: [
                    for (final m in p.members)
                      if (m.id != appState.profile?.id && m.id.isNotEmpty) m,
                  ],
                ),
            ],
            if (!p.isTeam && p.teamsAllowed) ...[
              const SizedBox(height: 6),
              Text(
                'Teaming up later? Edit your registration to create or join '
                'a team.',
                style: muted,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// A team code in large type with a copy button.
class _TeamCodeChip extends StatelessWidget {
  const _TeamCodeChip({required this.code});
  final String code;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText(
            code,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: theme.colorScheme.secondary,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Copy code',
            icon: const Icon(Icons.copy, size: 20),
            color: theme.colorScheme.secondary,
            onPressed: () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              await Clipboard.setData(ClipboardData(text: code));
              messenger?.showSnackBar(
                SnackBar(content: Text('Copied team code $code')),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Confirms leaving a team and asks for the solo project name the user will be
/// registered under (prefilled with the team's project).
class _LeaveTeamDialog extends StatefulWidget {
  const _LeaveTeamDialog({
    required this.initialProjectName,
    required this.prompt,
  });
  final String initialProjectName;

  /// The session's wording of the built-in project question, or null where it
  /// isn't asked.
  final String? prompt;

  @override
  State<_LeaveTeamDialog> createState() => _LeaveTeamDialogState();
}

class _LeaveTeamDialogState extends State<_LeaveTeamDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialProjectName,
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.prompt == null) return Navigator.of(context).pop('');
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please answer this to go solo.');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Leave team?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            "You'll stay registered for this track as a solo participant. "
            'You can join or create a team again any time from Edit my '
            'registration.',
          ),
          if (widget.prompt case final prompt?) ...[
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                prompt,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: 'Your answer',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Leave team')),
      ],
    );
  }
}
