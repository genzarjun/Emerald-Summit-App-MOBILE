import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import 'app_navigation.dart';
import 'backend/backend.dart';
import 'backend/service_locator.dart';
import 'models/models.dart';
import 'models/code_of_conduct.dart';
import 'models/exhibit_teams.dart';
import 'models/metrics.dart';
import 'models/schools.dart';
import 'models/user_profile.dart';
import 'push_service.dart';
import 'widgets/in_app_banner.dart';

/// Result of trying to add a session to the day plan (app/UI-facing).
/// [invalidProject] means the project/team answer was rejected (e.g. the team
/// code stopped working) and nothing changed. [participationClosed] means the
/// session's participant deadline has passed (spectating may still work).
enum AddOutcome {
  added,
  removed,
  conflict,
  full,
  invalidProject,
  participationClosed,
}

/// A way a user can add a session to their day, offered in the "Add to my day"
/// chooser. Which of these appear depends on the user's role (see
/// [AppState.addModesForRole]). [participate], [spectate] and [expert] map to a
/// [ParticipationType] registration; [manage] is an admin self-assignment.
enum AddMode { participate, spectate, expert, manage }

extension AddModeX on AddMode {
  String get title => switch (this) {
    AddMode.participate => 'Participate',
    AddMode.spectate => 'Spectate',
    AddMode.expert => 'Serve as an expert',
    AddMode.manage => 'Manage this track',
  };

  String get blurb => switch (this) {
    AddMode.participate =>
      "Join in and take part. You'll tell us about your project first.",
    AddMode.spectate => 'Watch and follow along, without taking part.',
    AddMode.expert => 'Lead or advise as the track expert.',
    AddMode.manage => "Run this track. It's added to your schedule.",
  };

  IconData get icon => switch (this) {
    AddMode.participate => Icons.emoji_people,
    AddMode.spectate => Icons.visibility_outlined,
    AddMode.expert => Icons.workspace_premium_outlined,
    AddMode.manage => Icons.assignment_ind_outlined,
  };

  /// The participation type this mode registers as, or null for [manage] (which
  /// is a session_volunteers assignment, not a registration).
  ParticipationType? get participationType => switch (this) {
    AddMode.participate => ParticipationType.participant,
    AddMode.spectate => ParticipationType.spectator,
    AddMode.expert => ParticipationType.expert,
    AddMode.manage => null,
  };
}

class AddResult {
  const AddResult(
    this.outcome, [
    this.conflictingTitle,
    this.teamCode,
    this.message,
    this.conflictKind = ConflictKind.registered,
  ]);
  final AddOutcome outcome;
  final String? conflictingTitle;

  /// For a conflict: what the session clashes with.
  final ConflictKind conflictKind;

  /// Set when the add created a team: the code to share with teammates.
  final String? teamCode;

  /// Why an [AddOutcome.invalidProject] was rejected.
  final String? message;
}

/// App-wide state. Talks ONLY to the backend seam (`backend/`) — it has no
/// knowledge of which backend is active. Catalog, schedule, profile, and
/// announcements all flow through the repository interfaces; the sample backend
/// stands in when nothing is configured, so the UI skeleton still runs
/// standalone.
class AppState extends ChangeNotifier {
  AppState() {
    // Opening the News tab (by tap or via the in-app banner) marks the feed
    // read, Instagram-style, so the unread badge clears.
    rootTab.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (rootTab.value == kNewsTabIndex) markAnnouncementsSeen();
  }

  @override
  void dispose() {
    rootTab.removeListener(_onTabChanged);
    super.dispose();
  }

  // ---- Catalog -------------------------------------------------------------
  List<Discipline> _disciplines = const [];
  bool catalogLoading = false;
  Object? catalogError;

  List<Discipline> get disciplines => _disciplines;

  /// Flattened list of every session across all disciplines.
  List<Session> get allSessions => [
    for (final d in _disciplines) ...d.sessions,
  ];

  /// The parts of the Summit day everyone shares (check-in, the keynote, lunch,
  /// closing), from the backend. Empty until they load.
  List<DayBlock> dayBlocks = const [];

  /// The parts on everyone's day whatever their role (the keynote).
  List<DayBlock> get requiredBlocks => [
    for (final b in dayBlocks)
      if (b.required) b,
  ];

  /// Best-effort, apart from the catalog: a failure keeps the last known parts
  /// and never hides the tracks.
  Future<void> _loadDayBlocks() async {
    final epoch = _epoch;
    try {
      final blocks = await catalogRepository.fetchDayBlocks();
      if (epoch != _epoch) return;
      dayBlocks = blocks;
      notifyListeners();
    } catch (_) {}
  }

  /// Loads the catalog. Safe to call repeatedly; used on startup and by
  /// pull-to-refresh.
  Future<void> loadCatalog() async {
    final epoch = _epoch;
    catalogLoading = true;
    catalogError = null;
    notifyListeners();
    final day = _loadDayBlocks();
    try {
      final disciplines = await catalogRepository.fetchAll();
      if (epoch != _epoch) return;
      _disciplines = disciplines;
      _catalogLoadedAt = DateTime.now();
    } catch (e) {
      catalogError = e;
    } finally {
      catalogLoading = false;
      notifyListeners();
    }
    await day;
  }

  /// Re-fetches the catalog WITHOUT flipping the loading flag, so enrolled
  /// counts refresh after a registration change without flashing a spinner.
  Future<void> _refreshCatalogSilently() async {
    final epoch = _epoch;
    try {
      final disciplines = await catalogRepository.fetchAll();
      if (epoch != _epoch) return;
      _disciplines = disciplines;
      _catalogLoadedAt = DateTime.now();
    } catch (_) {
      // Keep the last-known catalog; the counts just stay briefly stale.
    }
  }

  DateTime? _catalogLoadedAt;

  /// When the app comes back to the front: re-reads the tracks and the day's
  /// shared parts, so a phone left open shows times an organizer has changed.
  /// Not within five minutes of the last read.
  Future<void> refreshCatalogIfStale() async {
    final at = _catalogLoadedAt;
    if (at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 5)) {
      return;
    }
    await Future.wait([_refreshCatalogSilently(), _loadDayBlocks()]);
    notifyListeners();
  }

  // ---- Gallery (dashboard slideshow) ---------------------------------------
  // Each photo set is a storage bucket; every image in it is shown. Other app
  // sections can read their own bucket the same way (add a field + loader here).
  static const String dashboardGalleryBucket = 'gallery_photos';

  List<GalleryPhoto> galleryPhotos = const [];

  /// Loads the dashboard slideshow photos from [dashboardGalleryBucket] and
  /// shuffles them, so the order is fresh on each load (startup + pull-to-
  /// refresh). Best-effort — the repository never throws, so a failure just
  /// leaves the slideshow hidden.
  Future<void> loadGallery() async {
    final epoch = _epoch;
    final photos = [
      ...await galleryRepository.fetchPhotos(dashboardGalleryBucket),
    ]..shuffle();
    if (epoch != _epoch) return;
    galleryPhotos = photos;
    notifyListeners();
  }

  // ---- Schedule ------------------------------------------------------------
  // Session id → how the user joined it (participant / spectator / expert).
  final Map<String, ParticipationType> _myRegistrations = {};

  List<Session> get mySessions {
    final list =
        allSessions.where((s) => _myRegistrations.containsKey(s.id)).toList()
          ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    return list;
  }

  bool isRegistered(String id) => _myRegistrations.containsKey(id);

  /// How the user joined [id], or null if they haven't registered for it.
  ParticipationType? participationOf(String id) => _myRegistrations[id];

  /// True if the signed-in volunteer is assigned to manage this session (an
  /// admin action — the user can't add/remove it themselves).
  bool isManaging(String id) => myAssignedSessionIds.contains(id);

  /// The user's full schedule: sessions they manage (assigned) AND sessions they
  /// attend (registered), each tagged with the role, sorted by start time.
  /// Managing wins if a session is both.
  List<ScheduleEntry> get scheduleEntries {
    final byId = <String, ScheduleEntry>{};
    for (final s in myAssignedSessions) {
      byId[s.id] = ScheduleEntry(session: s, managing: true);
    }
    for (final s in mySessions) {
      byId.putIfAbsent(
        s.id,
        () => ScheduleEntry(
          session: s,
          managing: false,
          participationType: _myRegistrations[s.id],
        ),
      );
    }
    final list = byId.values.toList()
      ..sort(
        (a, b) => a.session.startMinutes.compareTo(b.session.startMinutes),
      );
    return list;
  }

  /// The user's whole day in time order: their tracks and the required parts
  /// (the keynote). Counts and booked time use [scheduleEntries] instead,
  /// because the keynote is not a track.
  List<DayItem> get dayItems => [
    for (final b in requiredBlocks) DayItem.block(b),
    for (final e in scheduleEntries) DayItem.track(e),
  ]..sort((a, b) {
      final byStart = a.startMinutes.compareTo(b.startMinutes);
      if (byStart != 0) return byStart;
      // A required part first, then as they were.
      return (a.block == null ? 1 : 0) - (b.block == null ? 1 : 0);
    });

  /// What Home's "Up next" shows: the first thing on the user's day, managed
  /// tracks and the keynote included. On summit day it skips what has started,
  /// like the website; once the summit is over there is none. [now] is the
  /// clock in California ([pacificNow]).
  DayItem? upNext(DateTime now) {
    final date = summitStatus.date;
    if (date != null &&
        !now.isBefore(DateTime(date.year, date.month, date.day + 1))) {
      return null;
    }
    final today =
        date != null &&
        !now.isBefore(DateTime(date.year, date.month, date.day));
    for (final item in dayItems) {
      if (today && item.startMinutes < now.hour * 60 + now.minute) continue;
      return item;
    }
    return null;
  }

  /// The participate cap (null = none) and the time-conflict switch, from
  /// `summit_settings`.
  int? get maxParticipating => summitStatus.maxParticipating;
  bool get scheduleConflictsOn => summitStatus.scheduleConflictsOn;

  /// Tracks the user participates in (not spectating, expert or managing).
  int get participatingCount => _myRegistrations.values
      .where((t) => t == ParticipationType.participant)
      .length;

  /// True when the participate cap is set and already reached.
  bool get participationLimitReached {
    final cap = maxParticipating;
    return cap != null && participatingCount >= cap;
  }

  /// The user's teams at TechVerse's exhibits, with who is away when.
  List<ExhibitTeam> exhibitTeams = const [];

  /// The user's team at exhibit [sessionId], or null.
  ExhibitTeam? exhibitTeamFor(String sessionId) =>
      exhibitTeams.where((t) => t.sessionId == sessionId).firstOrNull;

  /// How [session]'s time fits the user's day: free, a time conflict, or
  /// something they can add after a warning because of a team exhibit. Always
  /// free while time conflicts are off.
  DayOverlap overlapFor(Session session) {
    if (!scheduleConflictsOn) return const NoOverlap();
    if (isRegistered(session.id) || isManaging(session.id)) {
      return const NoOverlap();
    }
    return dayOverlap(
      session,
      scheduleEntries,
      exhibitTeams,
      canTeamUp:
          myAddModes.contains(AddMode.participate) &&
          !session.spectateOnly &&
          session.askParticipantQuestions &&
          session.teamsAllowed &&
          !session.participationClosed &&
          gradeBlockFor(session) == null,
    );
  }

  /// The track on the user's day (registered or managing) that stops them
  /// adding [session], or null. Always null while time conflicts are off.
  Session? clashFor(Session session) => switch (overlapFor(session)) {
    BlockedOverlap(:final by) => by,
    _ => null,
  };

  /// Why a participant's grade keeps them from participating in [session], or
  /// null. 8th graders can where the track allows it, high schoolers anywhere.
  GradeBlock? gradeBlockFor(Session session) =>
      profile?.role == SummitRole.participant
      ? participationGradeBlock(
          profile?.details['grade']?.toString(),
          session.allowEighthGraders,
        )
      : null;

  /// Tracks the user is signed up for at the same time as exhibit [session]:
  /// they can only have both with a team there. Empty for any other track.
  List<Session> tracksDuringExhibit(Session session) => [
    if (session.teamExhibit && scheduleConflictsOn)
      for (final s in mySessions)
        if (s.id != session.id && !isManaging(s.id) && s.overlaps(session)) s,
  ];

  /// The user's team exhibits that [session], a track on their day, takes
  /// them away from.
  List<ExhibitTeam> exhibitsMissedFor(Session session) => [
    if (isRegistered(session.id))
      for (final s in mySessions)
        if (s.id != session.id && s.overlaps(session)) ?exhibitTeamFor(s.id),
  ];

  /// Sessions "similar to" [session] to suggest on its page: others in the SAME
  /// discipline that the user could still add — not [session] itself, not already
  /// on their schedule (registered or managing), still has seats, and **fits an
  /// open slot** (doesn't time-overlap anything already on their schedule).
  /// Sorted by start time. Empty when nothing fits.
  List<Session> suggestedSessions(Session session) {
    final busy = [for (final e in scheduleEntries) e.session];
    final result = <Session>[
      for (final s in allSessions)
        if (s.id != session.id &&
            s.disciplineId == session.disciplineId &&
            !isRegistered(s.id) &&
            !isManaging(s.id) &&
            !s.isFull &&
            (!scheduleConflictsOn || !busy.any((b) => b.overlaps(s))))
          s,
    ]..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    return result;
  }

  /// Loads the user's registrations into the local cache the UI reads.
  /// False until the saved schedule has loaded once, so banners that depend
  /// on it (no track yet) never flash for someone who has tracks.
  bool scheduleLoaded = false;
  bool _scheduleLoading = false;
  bool _scheduleFailed = false;
  bool _assignmentsFailed = false;

  /// Nothing is on the day, but only because it is still loading.
  bool get dayLoading =>
      scheduleEntries.isEmpty &&
      ((_scheduleLoading && !scheduleLoaded) ||
          (catalogLoading && _disciplines.isEmpty));

  /// Nothing is on the day, and something it needs didn't load, so "no tracks
  /// yet" might not be true. [reloadDay] tries again.
  bool get dayFailed =>
      !dayLoading &&
      scheduleEntries.isEmpty &&
      (_scheduleFailed ||
          _assignmentsFailed ||
          (catalogError != null && _disciplines.isEmpty));

  Future<void> reloadDay() => Future.wait([
    loadSchedule(),
    loadMyAssignments(),
    if (_disciplines.isEmpty) loadCatalog(),
  ]);

  Future<void> loadSchedule() async {
    final epoch = _epoch;
    _scheduleLoading = true;
    if (!scheduleLoaded) notifyListeners();
    try {
      final regs = await scheduleRepository.fetchMyRegistrations();
      // The teams come with the list, so an exhibit never looks solo for a
      // moment.
      final teams = regs.containsValue(ParticipationType.participant)
          ? await scheduleRepository.fetchMyExhibitTeams()
          : const <ExhibitTeam>[];
      if (epoch != _epoch) return;
      _myRegistrations
        ..clear()
        ..addAll(regs);
      exhibitTeams = teams;
      scheduleLoaded = true;
      _scheduleFailed = false;
    } catch (_) {
      // Keep what was there; with nothing there, the day says it didn't load.
      if (epoch == _epoch) _scheduleFailed = true;
    } finally {
      if (epoch == _epoch) {
        _scheduleLoading = false;
        notifyListeners();
      }
    }
  }

  /// Reloads who is away from the user's exhibits, after something that can
  /// change it. Nothing to do for someone who isn't participating anywhere.
  Future<void> loadExhibitTeams() async {
    if (participatingCount == 0 && exhibitTeams.isEmpty) return;
    final epoch = _epoch;
    final teams = await scheduleRepository.fetchMyExhibitTeams();
    if (epoch != _epoch) return;
    exhibitTeams = teams;
    notifyListeners();
  }

  /// Toggles a session in the plan. On the ADD branch [type] records how the
  /// user is joining, [answers] carries participant question answers, and
  /// [project] is a participant's solo/team answer. When a team owner with
  /// teammates removes the session, [newOwnerId] is who takes the team. The
  /// repository is the trusted enforcer of capacity + no-overlap (server-side for
  /// a live backend, in-memory for the sample one); this just mirrors the outcome
  /// into the UI cache. [confirmOverlap] once they've agreed to be away from
  /// their team's exhibit.
  Future<AddResult> toggle(
    Session session, {
    ParticipationType type = ParticipationType.participant,
    Map<String, String> answers = const {},
    ProjectChoice? project,
    String? newOwnerId,
    bool confirmOverlap = false,
  }) async {
    final res = await scheduleRepository.toggle(
      session.id,
      type: type,
      answers: answers,
      project: project,
      newOwnerId: newOwnerId,
      // Send what the screen showed (Add or Remove), so a cache that's out of
      // date can't flip the registration the other way on the server.
      add: !_myRegistrations.containsKey(session.id),
      confirmOverlap: confirmOverlap,
    );
    switch (res.outcome) {
      case RegistrationOutcome.added:
        _myRegistrations[session.id] = type;
        // Before the refresh below, so a second tap can't undo the first.
        notifyListeners();
        await Future.wait([_refreshCatalogSilently(), loadExhibitTeams()]);
        notifyListeners();
      case RegistrationOutcome.removed:
        _myRegistrations.remove(session.id);
        notifyListeners();
        await Future.wait([_refreshCatalogSilently(), loadExhibitTeams()]);
        notifyListeners();
      case RegistrationOutcome.full:
      case RegistrationOutcome.conflict:
      case RegistrationOutcome.invalidProject:
      case RegistrationOutcome.participationClosed:
        break; // nothing changed
    }
    return AddResult(
      _toAddOutcome(res.outcome),
      res.conflictingTitle,
      res.teamCode,
      res.message,
      res.conflictKind,
    );
  }

  /// The user's saved answers to [session]'s participant questions.
  Future<Map<String, String>> myAnswers(Session session) =>
      scheduleRepository.fetchMyAnswers(session.id);

  /// The user's project (solo, or their team + its code) for [session].
  Future<MyProject?> myProject(Session session) =>
      scheduleRepository.fetchMyProject(session.id);

  /// Looks up a teammate's code for [session] before joining.
  Future<TeamLookup> findTeam(Session session, String code) =>
      scheduleRepository.findTeam(session.id, code);

  /// Replaces the user's answers and project for a session they've already
  /// joined as a participant. [newOwnerId] hands their team over when they own
  /// it and are leaving it.
  Future<MyProject> updateMyRegistration(
    Session session, {
    required Map<String, String> answers,
    required ProjectChoice project,
    String? newOwnerId,
  }) async {
    final updated = await scheduleRepository.updateMyRegistration(
      session.id,
      answers: answers,
      project: project,
      newOwnerId: newOwnerId,
    );
    if (session.teamExhibit) await loadExhibitTeams();
    return updated;
  }

  /// Makes teammate [newOwnerId] the owner of the user's team in [session].
  Future<void> transferTeamOwnership(Session session, String newOwnerId) =>
      scheduleRepository.transferTeamOwnership(session.id, newOwnerId);

  /// Takes teammate [userId] off the user's team in [session] (owner only).
  Future<void> removeTeamMember(Session session, String userId) async {
    await scheduleRepository.removeTeamMember(session.id, userId);
    if (session.teamExhibit) await loadExhibitTeams();
  }

  /// Admin self-manage: adds or removes the current admin as a manager of
  /// [session]. Mirrors the server outcome into the local assignments cache.
  /// Returns [AddResult] so callers can surface a time-conflict the same way as
  /// [toggle] (conflict → nothing changed).
  Future<AddResult> setManage(Session session, bool manage) async {
    final res = await assignmentRepository.setManage(session.id, manage);
    if (res.outcome == AssignmentOutcome.conflict) {
      return AddResult(
        AddOutcome.conflict,
        res.conflictingTitle,
        null,
        null,
        res.conflictKind,
      );
    }
    final next = {...myAssignedSessionIds};
    if (manage) {
      next.add(session.id);
    } else {
      next.remove(session.id);
    }
    myAssignedSessionIds = next;
    notifyListeners();
    return AddResult(manage ? AddOutcome.added : AddOutcome.removed);
  }

  /// Admin: manages [session] and drops whatever on their own day clashes
  /// with it (volunteer_conflict_override.sql), then reloads their day.
  Future<void> manageReplacingConflicts(Session session) async {
    final me = profile?.id;
    if (me == null) return;
    await assignmentRepository.assignManagerReplacingConflicts(session.id, me);
    await Future.wait([loadSchedule(), loadMyAssignments()]);
  }

  static AddOutcome _toAddOutcome(RegistrationOutcome o) => switch (o) {
    RegistrationOutcome.added => AddOutcome.added,
    RegistrationOutcome.removed => AddOutcome.removed,
    RegistrationOutcome.full => AddOutcome.full,
    RegistrationOutcome.conflict => AddOutcome.conflict,
    RegistrationOutcome.invalidProject => AddOutcome.invalidProject,
    RegistrationOutcome.participationClosed => AddOutcome.participationClosed,
  };

  // ---- Content management (mentors/admins) ---------------------------------
  /// Creates or updates a session, then refreshes the catalog. The backend
  /// enforces that the caller may manage [data]'s discipline.
  Future<void> saveSession({
    String? id,
    required Map<String, dynamic> data,
  }) async {
    if (id == null) {
      await contentRepository.createSession(data);
    } else {
      await contentRepository.updateSession(id, data);
    }
    await loadCatalog();
  }

  Future<void> deleteSession(String id) async {
    await contentRepository.deleteSession(id);
    await loadCatalog();
  }

  /// How many registrants of [sessionId] would clash if it ran at [start]–[end].
  Future<int> previewSessionTimeConflicts(
    String sessionId,
    String start,
    String end,
  ) => contentRepository.previewTimeConflicts(sessionId, start, end);

  /// Notifies everyone a just-saved time change now clashes for. Best-effort.
  Future<void> notifySessionTimeConflicts(String sessionId) =>
      contentRepository.notifyTimeConflicts(sessionId);

  /// Creates a discipline (admin only), then refreshes the catalog.
  Future<void> createDiscipline(Map<String, dynamic> data) async {
    await catalogRepository.createDiscipline(data);
    await loadCatalog();
  }

  // ---- Rooms (admin-managed catalog) ---------------------------------------
  List<Room> rooms = const [];

  Future<void> loadRooms() async {
    rooms = await roomsRepository.fetchAll();
    notifyListeners();
  }

  Future<void> createRoom(Map<String, dynamic> data) async {
    await roomsRepository.create(data);
    await loadRooms();
  }

  Future<void> updateRoom(String id, Map<String, dynamic> data) async {
    await roomsRepository.update(id, data);
    await loadRooms();
  }

  Future<void> deleteRoom(String id) async {
    await roomsRepository.delete(id);
    await loadRooms();
  }

  // ---- Session assignments (volunteer roster/attendance access) ------------
  Set<String> myAssignedSessionIds = const {};

  /// The sessions the signed-in volunteer is assigned to (roster + attendance).
  List<Session> get myAssignedSessions => [
    for (final s in allSessions)
      if (myAssignedSessionIds.contains(s.id)) s,
  ];

  /// Loads the signed-in user's session assignments (volunteer assignments, or
  /// an admin's own self-managed sessions). No-op for other roles.
  Future<void> loadMyAssignments() async {
    if (!isVolunteer && !isAdmin) {
      myAssignedSessionIds = const {};
      _assignmentsFailed = false;
      return;
    }
    final epoch = _epoch;
    try {
      final ids = await assignmentRepository.fetchMyAssignedSessionIds();
      if (epoch != _epoch) return;
      myAssignedSessionIds = ids;
      _assignmentsFailed = false;
    } catch (_) {
      // Offline: their tracks stay on the day.
      if (epoch != _epoch) return;
      _assignmentsFailed = true;
    }
    notifyListeners();
  }

  // ---- Summit date + post-summit follow-ups --------------------------------
  /// The summit date and whether feedback is open, from `summit_settings`.
  SummitStatus summitStatus = SummitStatus.unknown;

  /// The expert's saved feedback, and the volunteer's / admin's "volunteer for
  /// EAF again?" answer (null until answered). Loaded once feedback opens.
  List<ExpertFeedback> myFeedback = const [];
  bool? myEafInterest;

  /// Whether the user holds any expert seat. Reads registrations only, so it
  /// is right before the catalog finishes loading.
  bool get hasExpertRegistration =>
      _myRegistrations.values.contains(ParticipationType.expert);

  /// Sessions the signed-in user registered for as an expert.
  List<Session> get myExpertSessions => [
    for (final s in allSessions)
      if (_myRegistrations[s.id] == ParticipationType.expert) s,
  ]..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

  bool get isExpert => profile?.role == SummitRole.expert;

  /// True when this user has a post-summit question waiting: an expert who
  /// hasn't given feedback, or a volunteer/admin who hasn't said whether
  /// they'd volunteer again.
  bool get followUpPending {
    if (!summitStatus.feedbackOpen) return false;
    if (isExpert) return myFeedback.isEmpty;
    if (isVolunteer || isAdmin) return myEafInterest == null;
    return false;
  }

  /// Loads the summit status, and the user's own follow-up answers once
  /// feedback is open. Failures keep the last known values.
  Future<void> loadSummitStatus() async {
    final epoch = _epoch;
    try {
      final status = await summitRepository.fetchStatus();
      if (epoch != _epoch) return;
      summitStatus = status;
      if (summitStatus.feedbackOpen) {
        if (isExpert) {
          final feedback = await summitRepository.fetchMyFeedback();
          if (epoch != _epoch) return;
          myFeedback = feedback;
        }
        if (isVolunteer || isAdmin) {
          final interest = await summitRepository.fetchMyEafInterest();
          if (epoch != _epoch) return;
          myEafInterest = interest;
        }
      }
    } catch (_) {
      // Offline: keep what we had.
    }
    notifyListeners();
  }

  Future<void> submitFeedback(List<ExpertFeedback> items) async {
    await summitRepository.submitFeedback(items);
    myFeedback = await summitRepository.fetchMyFeedback();
    notifyListeners();
  }

  Future<void> setEafInterest(bool yes) async {
    await summitRepository.setEafInterest(yes);
    myEafInterest = yes;
    notifyListeners();
  }

  // ---- Announcements (News feed + live events) -----------------------------
  List<Announcement> announcements = const [];
  bool announcementsLoading = false;
  Object? announcementsError;
  StreamSubscription<AnnouncementEvent>? _annSub;

  /// Discipline ids the user has an activity in (any registered session's
  /// discipline). Drives which discipline-targeted announcements reach them.
  Set<String> get myDisciplineIds => {
    for (final d in _disciplines)
      if (d.sessions.any((s) => _myRegistrations.containsKey(s.id))) d.id,
  };

  /// Whether an announcement targeting [disciplineId] reaches this user:
  /// everyone (null target), admins (all), a volunteer who manages it, or anyone
  /// with an activity in that discipline.
  bool announcementReaches(String? disciplineId) {
    if (disciplineId == null) return true;
    if (isAdmin) return true;
    if (canManageDiscipline(disciplineId)) return true;
    return myDisciplineIds.contains(disciplineId);
  }

  String? get _myUserId => profile?.id ?? authService.currentUser?.id;

  /// Whether an announcement reaches this user, accounting for PERSONAL
  /// targeting: a targeted announcement reaches only its recipient; otherwise
  /// the discipline-audience rules apply.
  bool reachesMe({String? disciplineId, String? targetUserId}) {
    if (targetUserId != null) return targetUserId == _myUserId;
    return announcementReaches(disciplineId);
  }

  /// For admins, the oversight line on a discipline announcement — e.g.
  /// "Priya Shah sent an announcement to the TechVerse discipline" — so every
  /// scoped post a discipline lead sends is visible and attributed in the
  /// admin feed. Null for everyone else, and for Everyone/personal items.
  String? adminOversightLabel(Announcement a) {
    if (!isAdmin || a.disciplineId == null || a.targetUserId != null) {
      return null;
    }
    return _sentToLabel(
      createdBy: a.createdBy,
      author: a.author,
      disciplineId: a.disciplineId!,
      audience: a.audience,
    );
  }

  String _sentToLabel({
    required String? createdBy,
    required String author,
    required String disciplineId,
    required String audience,
  }) {
    final mine = createdBy != null && createdBy == _myUserId;
    final who = mine ? 'You' : (author.isEmpty ? 'Someone' : author);
    final discipline =
        _disciplines
            .where((d) => d.id == disciplineId)
            .map((d) => d.name)
            .firstOrNull ??
        (audience.isEmpty ? disciplineId : audience);
    return '$who sent an announcement to the $discipline discipline';
  }

  /// The posts this user should see in News: audience-filtered, without
  /// personal notices (those go to the bell's Notifications list, see
  /// notifications_setup.sql), and without anything they've hidden from their
  /// own feed ("delete from my view"). Until the bell's list has loaded once
  /// ([notificationsAvailable]), News still shows the recipient their own
  /// notices, so they're never out of sight.
  List<Announcement> get visibleAnnouncements => announcements
      .where(
        (a) =>
            (a.targetUserId == null
                ? announcementReaches(a.disciplineId)
                : !notificationsAvailable && a.targetUserId == _myUserId) &&
            !_dismissedAnnouncementIds.contains(a.id),
      )
      .toList();

  // ---- Read state (per-user, two-tier) -------------------------------------
  // [_seen] clears the red unread count (set when the News feed is viewed);
  // [_opened] clears a card's unread dot (set when the user taps that card).
  // Both are loaded from the backend on sign-in and are private per user.
  final Set<String> _seenAnnouncementIds = {};
  final Set<String> _openedAnnouncementIds = {};

  // Announcement ids the user has removed from their own feed (the post's ⋯
  // menu). Private per user; loaded alongside read-state.
  final Set<String> _dismissedAnnouncementIds = {};

  /// False until read-state has been fetched at least once. The announcements
  /// list loads a beat before read-state, so without this gate the badge would
  /// briefly flash "everything unseen" (e.g. 6) before correcting to the real
  /// count. Suppressing the badge/dots until read-state is in avoids that flash.
  bool _readStateLoaded = false;

  /// How many of the announcements this user can see are still unseen. Drives
  /// the News-tab badge and the dashboard "What's new" tile. Reports 0 until
  /// read-state has loaded, so a stale count never flashes on launch.
  int get unreadAnnouncementCount => !_readStateLoaded
      ? 0
      : visibleAnnouncements
            .where((a) => !_seenAnnouncementIds.contains(a.id))
            .length;

  /// Whether [id] still deserves an unread dot — i.e. the user hasn't opened
  /// that specific announcement yet. Persists after the red badge clears. Shows
  /// no dot until read-state has loaded (same anti-flash reasoning as above).
  bool isAnnouncementUnopened(String id) =>
      _readStateLoaded && !_openedAnnouncementIds.contains(id);

  /// Loads the signed-in user's per-announcement read state (seen + opened).
  Future<void> loadReadAnnouncements() async {
    final epoch = _epoch;
    try {
      final state = await announcementsRepository.fetchReadState();
      final dismissed = await announcementsRepository.fetchDismissed();
      if (epoch != _epoch) return;
      _seenAnnouncementIds
        ..clear()
        ..addAll(state.seen);
      _openedAnnouncementIds
        ..clear()
        ..addAll(state.opened);
      _dismissedAnnouncementIds
        ..clear()
        ..addAll(dismissed);
    } catch (_) {
      // Leave read-state empty on failure; nothing is worse than a stale badge.
    } finally {
      // Mark loaded either way so the badge can reflect the real count (or a
      // genuine "all unseen" when read-state truly is empty) without flashing.
      _readStateLoaded = true;
      notifyListeners();
    }
  }

  /// Marks every currently-visible unseen announcement as seen (locally +
  /// backend), clearing the red count. No-op — and importantly no notify — when
  /// nothing is unseen, so the rootTab listener can call it without a rebuild
  /// loop. Does NOT touch "opened", so per-card dots remain.
  Future<void> markAnnouncementsSeen() async {
    final unseen = [
      for (final a in visibleAnnouncements)
        if (!_seenAnnouncementIds.contains(a.id)) a.id,
    ];
    if (unseen.isEmpty) return;
    _seenAnnouncementIds.addAll(unseen);
    notifyListeners();
    try {
      await announcementsRepository.markSeen(unseen);
    } catch (_) {
      // Local state already reflects "seen"; a failed persist just means the
      // badge may reappear on next launch until it succeeds.
    }
  }

  /// Marks one announcement opened (locally + backend), clearing its dot. Seeing
  /// implies opening covers the count too. No-op/no-notify if already opened.
  Future<void> markAnnouncementOpened(String id) async {
    if (_openedAnnouncementIds.contains(id)) return;
    _openedAnnouncementIds.add(id);
    _seenAnnouncementIds.add(id);
    notifyListeners();
    try {
      await announcementsRepository.markOpened(id);
    } catch (_) {
      // Local state already reflects "opened"; a failed persist just means the
      // dot may reappear on next launch until it succeeds.
    }
  }

  /// Hides an announcement from just this user's feed ("delete from my view").
  /// Optimistic: removes it locally and rebuilds, then persists. Available to
  /// every user. Safe to call for an already-hidden id.
  Future<void> hideAnnouncement(String id) async {
    if (!_dismissedAnnouncementIds.add(id)) return;
    notifyListeners();
    try {
      await announcementsRepository.hideForMe(id);
    } catch (_) {
      // Local state already reflects "hidden"; a failed persist just means it
      // may reappear on next launch until it succeeds.
    }
  }

  /// Undo of [hideAnnouncement]. Nothing in the app offers this any more
  /// (removing a post from your feed is final, and the app says so); kept for
  /// tests and support fixes. No-op if it wasn't hidden.
  Future<void> unhideAnnouncement(String id) async {
    if (!_dismissedAnnouncementIds.remove(id)) return;
    notifyListeners();
    try {
      await announcementsRepository.unhideForMe(id);
    } catch (_) {
      // Local state already reflects "visible"; a failed persist just means it
      // may vanish again on next launch until it succeeds.
    }
  }

  /// Permanently deletes an announcement for EVERYONE (admin-only; the backend
  /// rejects a non-admin call). Optimistic: drops it locally, then deletes on
  /// the backend. Realtime propagates the removal to other open apps. Rethrows
  /// on failure after restoring the local copy so the UI can report it.
  Future<void> deleteAnnouncementForEveryone(String id) async {
    final index = announcements.indexWhere((a) => a.id == id);
    if (index < 0) return;
    final removed = announcements[index];
    announcements = List.of(announcements)..removeAt(index);
    notifyListeners();
    try {
      await announcementsRepository.deleteForEveryone(id);
    } catch (e) {
      // Restore on failure (e.g. a rejected delete) so the feed stays truthful.
      // The feed may have reloaded meanwhile: don't duplicate it, and keep the
      // index in range.
      if (!announcements.any((a) => a.id == id)) {
        announcements = List.of(announcements)
          ..insert(index.clamp(0, announcements.length), removed);
      }
      notifyListeners();
      rethrow;
    }
  }

  Future<void> loadAnnouncements() async {
    // A burst of realtime inserts starts several loads; only the newest one's
    // result is kept, so an older, slower response can't overwrite it.
    final request = ++_announcementsRequest;
    final epoch = _epoch;
    bool current() => request == _announcementsRequest && epoch == _epoch;
    announcementsLoading = true;
    announcementsError = null;
    notifyListeners();
    try {
      final items = await announcementsRepository.fetch();
      if (current()) announcements = items;
    } catch (e) {
      if (current()) announcementsError = e;
    } finally {
      if (current()) {
        announcementsLoading = false;
        notifyListeners();
      }
    }
  }

  int _announcementsRequest = 0;

  /// Puts [item] in the feed (replacing any copy with the same id) in the
  /// order the database returns: pinned first, then newest first.
  void _addAnnouncement(Announcement item) {
    final next =
        [
          item,
          for (final a in announcements)
            if (a.id != item.id) a,
        ]..sort((a, b) {
          if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
          final at = a.createdAt, bt = b.createdAt;
          if (at == null || bt == null) return 0;
          return bt.compareTo(at);
        });
    announcements = next;
    notifyListeners();
  }

  /// Subscribes to the live announcements feed so every open app updates and
  /// shows an in-app banner. Idempotent. A backend without realtime yields a
  /// stream that never emits, so this is a harmless no-op there.
  void subscribeAnnouncements() {
    if (_annSub != null) return;
    _annSub = announcementsRepository.events.listen(handleAnnouncementEvent);
  }

  /// Applies one live announcement event. Public only so tests can feed it
  /// events without Realtime.
  @visibleForTesting
  void handleAnnouncementEvent(AnnouncementEvent event) {
    // A delete-for-everyone: drop it from the local feed immediately, no banner.
    if (event.deleted) {
      // The admins' "experts waiting" notice is removed when the queue empties.
      if (isAdmin) loadExpertRequests();
      final next = announcements.where((a) => a.id != event.id).toList();
      if (next.length != announcements.length) {
        announcements = next;
        notifyListeners();
      }
      return;
    }
    // Add the post straight from the live message. Reloading the whole feed on
    // every post would make every open app hit the database at once. While a
    // load is running, reload instead: the newest load wins and has the post.
    final added = event.announcement;
    if (added != null && !announcementsLoading) {
      _addAnnouncement(added);
    } else {
      loadAnnouncements();
    }
    // A personal notice aimed at me is usually an assign/unassign change — pull
    // my assignments so the Schedule + "managing" list update live too.
    if (event.targetUserId != null && event.targetUserId == _myUserId) {
      loadMyAssignments();
      // Or a teammate at an exhibit who will be away.
      if (exhibitTeams.isNotEmpty) loadExhibitTeams();
      if (event.title == expertQueueNoticeTitle) loadExpertRequests();
    }
    // Don't banner the poster. There's no setting to mute the banner: it
    // always shows, in the app and on the website. Push is muted in the
    // phone's own Settings.
    if (event.createdBy != null &&
        event.createdBy == authService.currentUser?.id) {
      return;
    }
    // Only banner if it actually reaches this user (audience or personal target).
    if (!reachesMe(
      disciplineId: event.disciplineId,
      targetUserId: event.targetUserId,
    )) {
      return;
    }
    // Admins see who sent a discipline announcement where.
    final oversight =
        isAdmin && event.disciplineId != null && event.targetUserId == null
        ? _sentToLabel(
            createdBy: event.createdBy,
            author: event.author,
            disciplineId: event.disciplineId!,
            audience: event.audience,
          )
        : null;
    final personal = event.targetUserId != null;
    inAppBanner.show(
      BannerMessage(
        title: oversight ?? event.title,
        body: oversight == null ? event.body : event.title,
        // A personal notice lives in the bell's list; a post in News.
        onTap: personal
            ? () => openNotifications?.call()
            : () => openNews?.call(),
      ),
    );
  }

  Future<void> _unsubscribeAnnouncements() async {
    await _annSub?.cancel();
    _annSub = null;
    await announcementsRepository.stopEvents();
  }

  // ---- Notifications (the bell) --------------------------------------------
  // Short notes about this person, separate from News: new posts that reach
  // them, personal notices, and "starts within the hour" reminders. Written by
  // the backend (notifications_setup.sql); the app reads and marks them read.
  List<AppNotification> notifications = const [];
  bool notificationsLoading = false;
  Object? notificationsError;

  /// True once the list has loaded from the backend (the table exists and the
  /// read worked). Until then personal notices stay in News.
  bool notificationsAvailable = false;
  StreamSubscription<void>? _notificationsSub;
  Timer? _reminderTimer;
  int _notificationsRequest = 0;

  /// Unread notes: the count on the bell.
  int get unreadNotificationCount =>
      notifications.where((n) => !n.isRead).length;

  Future<void> loadNotifications() async {
    final request = ++_notificationsRequest;
    final epoch = _epoch;
    bool current() => request == _notificationsRequest && epoch == _epoch;
    notificationsLoading = true;
    notificationsError = null;
    notifyListeners();
    try {
      final items = await notificationsRepository.fetch();
      if (current()) {
        notifications = items;
        notificationsAvailable = true;
      }
    } catch (e) {
      if (current()) notificationsError = e;
    } finally {
      if (current()) {
        notificationsLoading = false;
        notifyListeners();
      }
    }
  }

  /// "Mark all as read". Optimistic; the backend call never throws.
  Future<void> markAllNotificationsRead() async {
    if (unreadNotificationCount == 0) return;
    final now = DateTime.now();
    notifications = [for (final n in notifications) n.markedRead(now)];
    notifyListeners();
    await notificationsRepository.markRead();
  }

  /// Marks one note read, e.g. when it's tapped. No-op if it already is.
  Future<void> markNotificationRead(String id) async {
    final i = notifications.indexWhere((n) => n.id == id);
    if (i < 0 || notifications[i].isRead) return;
    notifications = List.of(notifications)
      ..[i] = notifications[i].markedRead(DateTime.now());
    notifyListeners();
    await notificationsRepository.markRead([id]);
  }

  /// Keeps the list live while signed in: reloads on every change to this
  /// person's notes, and every 5 minutes asks for any due session reminders.
  /// Idempotent.
  void subscribeNotifications() {
    if (_notificationsSub != null) return;
    _notificationsSub = notificationsRepository.changes.listen(
      (_) => loadNotifications(),
    );
    // Reminders come from the live backend only.
    if (!backendInfo.isLive) return;
    Future<void> remind() async {
      await notificationsRepository.queueMyReminders();
      await loadNotifications();
    }

    remind();
    _reminderTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => remind(),
    );
  }

  Future<void> _unsubscribeNotifications() async {
    _reminderTimer?.cancel();
    _reminderTimer = null;
    await _notificationsSub?.cancel();
    _notificationsSub = null;
    await notificationsRepository.stopChanges();
  }

  // ---- Signed-in user ------------------------------------------------------
  // With a live backend, [profile] is loaded after sign-in. In sample mode it
  // stays null and the demo values below show.
  UserProfile? profile;
  bool profileLoading = false;

  /// Bumped by [signOut]. A load that started before it drops its result, so
  /// nothing from the old account lands after sign-out.
  int _epoch = 0;

  /// The last [loadProfile] couldn't read the profile (offline, server error).
  /// The gate offers a retry instead of onboarding, which would overwrite it.
  bool profileLoadFailed = false;

  static const String _demoName = 'Alex Rivera';
  static const String _demoRole = 'Participant';

  String get userName =>
      (profile?.fullName.isNotEmpty ?? false) ? profile!.fullName : _demoName;

  String get userRole => profile != null ? profile!.role.label : _demoRole;

  bool get isOnboarded => profile?.onboarded ?? false;

  /// True when the signed-in account's role needs a mobile number on file
  /// (volunteers, admins) but none is saved — e.g. an admin who onboarded
  /// before it was required. The auth gate asks for one before the app.
  bool get needsPhoneNumber {
    final p = profile;
    if (p == null || !p.onboarded || !p.role.requiresPhone) return false;
    return '${p.details['phone'] ?? ''}'.trim().isEmpty;
  }

  /// True when a student volunteer or EAF ambassador has no grade on file.
  /// Their subtype comes from the allowlist after sign-up, so the auth gate
  /// asks for it then (parent volunteers are never asked; admins may add one
  /// at sign-up, optional).
  bool get needsGrade {
    final p = profile;
    if (p == null || !p.onboarded || !p.needsGrade) return false;
    return '${p.details['grade'] ?? ''}'.trim().isEmpty;
  }

  /// True when a participant or spectator has no real school on file (an
  /// account from before school was required, or "." typed in Other). The
  /// auth gate asks for it, like the website's Add your school step.
  bool get needsSchool {
    final p = profile;
    if (p == null || !p.onboarded) return false;
    if (p.role != SummitRole.participant &&
        p.role != SummitRole.parentSpectator) {
      return false;
    }
    return !isRealSchoolName(p.details['school']);
  }

  Future<void> saveSchool(String school) =>
      saveAnswers({'school': school.trim()});

  /// True for a participant whose grade is 8: they can participate only in
  /// sessions that allow 8th graders, which the session lists mark for them.
  bool get isEighthGradeParticipant {
    final p = profile;
    return p != null &&
        p.role == SummitRole.participant &&
        gradeLabel(p.details['grade']?.toString()) == '8';
  }

  /// True when this account hasn't agreed to its role's current agreement:
  /// the Speaker Policy for experts, the Code of Conduct for everyone else
  /// ([agreementFor]). Every role agrees once; the auth gate asks right after sign-up, or on
  /// the next launch for an account that signed up before it existed.
  bool get needsCodeOfConduct {
    final p = profile;
    return p != null &&
        p.onboarded &&
        p.tracksCodeOfConduct &&
        p.codeOfConductVersion != agreementFor(p.role).version;
  }

  /// Records the agreement, and the Code of Conduct's photo permission
  /// answer ([photoConsent]; null for the Guest Expert Policy, which has no
  /// such question).
  Future<void> agreeToCodeOfConduct({bool? photoConsent}) async {
    final p = profile;
    if (p == null) return;
    final version = agreementFor(p.role).version;
    await profileRepository.agreeToCodeOfConduct(
      version,
      photoConsent: photoConsent,
    );
    p.codeOfConductVersion = version;
    if (photoConsent != null) p.photoConsent = photoConsent;
    notifyListeners();
  }

  /// True when the account picked Expert and no admin has approved it yet.
  /// The auth gate shows only the waiting screen until then.
  bool get needsExpertApproval {
    final p = profile;
    return p != null &&
        p.onboarded &&
        p.role == SummitRole.expert &&
        p.expertStatus != ExpertStatus.approved;
  }

  /// An expert who still has to tick the BeAMentor box (expert_beamentor.sql).
  /// The auth gate shows the BeAMentor step right after the policy.
  bool get needsBeamentor => profile?.needsBeamentor ?? false;

  /// True from the end of the sign-up questions (for an expert, from ticking
  /// BeAMentor) until they leave Pick your tracks, so that step shows once,
  /// like the website's sign-up.
  bool trackPickPending = false;

  /// Records the BeAMentor tick (which also approves the expert), reloads
  /// the profile, and moves on to Pick your tracks.
  Future<void> markBeamentorSubmitted() async {
    await peopleRepository.markBeamentorSubmitted();
    trackPickPending = true;
    await loadProfile();
  }

  void finishTrackPick() {
    trackPickPending = false;
    notifyListeners();
  }

  /// Banners closed on this account (auth user metadata, shared with the
  /// website). The local set hides one at once, before the save lands.
  final Set<String> _dismissedBanners = {};

  bool bannerDismissed(String key) =>
      _dismissedBanners.contains(key) ||
      peopleRepository.authMetadata[key] == true;

  Future<void> dismissBanner(String key) async {
    _dismissedBanners.add(key);
    notifyListeners();
    try {
      await peopleRepository.setAuthFlag(key);
    } catch (_) {
      // Hidden for this launch; it comes back next time if the save failed.
    }
  }

  /// True after an admin declined this account's expert request, until the
  /// person has seen the note ([acknowledgeExpertDecline]).
  bool get expertRequestDeclined =>
      profile?.expertStatus == ExpertStatus.declined;

  // ---- Expert approvals (admins) --------------------------------------------
  /// Experts waiting for an admin's approval. Empty for non-admins.
  List<ExpertRequest> expertRequests = const [];

  /// The title of the rolling admin notice (`refresh_expert_queue_notice`,
  /// renamed by expert_beamentor.sql).
  static const expertQueueNoticeTitle = 'Experts waiting for verification';

  int get pendingExpertCount => expertRequests.length;

  /// True while an expert has been waiting since the admin last opened
  /// Profile: drives the red count on the Home avatar.
  bool get hasUnseenExpertRequests {
    if (!isAdmin || expertRequests.isEmpty) return false;
    final seen = profile?.expertQueueSeenAt;
    if (seen == null) return true;
    return expertRequests.any(
      (r) => r.requestedAt == null || r.requestedAt!.isAfter(seen),
    );
  }

  Future<void> loadExpertRequests() async {
    if (!isAdmin) {
      if (expertRequests.isNotEmpty) {
        expertRequests = const [];
        notifyListeners();
      }
      return;
    }
    final epoch = _epoch;
    try {
      // Experts who ticked BeAMentor and wait for an organizer to verify it
      // (fetch_expert_dashboard). The old fetch_expert_requests misses them,
      // since ticking already approves the account.
      final rows = await peopleRepository.expertDashboard();
      if (epoch != _epoch) return;
      expertRequests = [
        for (final r in rows)
          if (!r.verified)
            ExpertRequest(
              userId: r.userId,
              fullName: r.fullName,
              email: r.email,
              expertise: r.expertise,
              bio: r.bio,
              phone: r.phone,
              requestedAt: r.beamentorSubmittedAt ?? r.requestedAt,
            ),
      ];
      notifyListeners();
    } catch (_) {
      // Keep what we had; it refreshes on the next resume or notice.
    }
  }

  /// Clears the Home badge: the admin has opened Profile.
  Future<void> markExpertQueueSeen() async {
    final p = profile;
    if (p == null || !isAdmin || !hasUnseenExpertRequests) return;
    final now = DateTime.now().toUtc();
    p.expertQueueSeenAt = now;
    notifyListeners();
    try {
      await profileRepository.patch({
        'expert_queue_seen_at': now.toIso8601String(),
      });
    } catch (_) {}
  }

  /// The Push notifications switch in Profile. Off stops pushes to every
  /// phone on this account (the backend skips them); the bell and the in-app
  /// banner stay as they are. Optimistic; rethrows so Profile can say it
  /// didn't save, after putting the switch back.
  bool get pushEnabled => profile?.pushEnabled ?? true;

  Future<void> setPushEnabled(bool on) async {
    final p = profile;
    if (p == null || p.pushEnabled == on) return;
    p.pushEnabled = on;
    notifyListeners();
    try {
      await profileRepository.patch({'notifications_enabled': on});
    } catch (_) {
      p.pushEnabled = !on;
      notifyListeners();
      rethrow;
    }
  }

  /// The Email updates switch in Profile. Same rules as [setPushEnabled].
  bool get emailUpdates => profile?.emailUpdates ?? true;

  Future<void> setEmailUpdates(bool on) async {
    final p = profile;
    if (p == null || p.emailUpdates == on) return;
    p.emailUpdates = on;
    notifyListeners();
    try {
      await profileRepository.patch({'email_updates': on});
    } catch (_) {
      p.emailUpdates = !on;
      notifyListeners();
      rethrow;
    }
  }

  /// What switching to [role] would do to the user's sessions.
  Future<List<RoleChangeItem>> previewRoleChange(SummitRole role) =>
      profileRepository.previewRoleChange(role);

  /// Clears the declined note on the server and locally.
  Future<void> acknowledgeExpertDecline() async {
    await expertsRepository.acknowledgeDecline();
    await refreshProfile();
  }

  int _profileSaves = 0;
  DateTime? _resumedAt;

  /// When the app comes back to the front. The live feeds can drop while it is
  /// away, and the day or the profile may have changed on the website, so all
  /// of it is read again. The slower-moving part at most every 30 seconds:
  /// closing the photo picker or a share sheet counts as coming back too.
  Future<void> refreshOnResume() async {
    final now = DateTime.now();
    final last = _resumedAt;
    final recent =
        last != null && now.difference(last) < const Duration(seconds: 30);
    if (!recent) _resumedAt = now;
    await Future.wait([
      loadAnnouncements(),
      loadNotifications(),
      loadSummitStatus(),
      refreshCatalogIfStale(),
      loadExpertRequests(),
      if (!recent) ...[
        loadSchedule(),
        loadMyAssignments(),
        refreshProfile().catchError((Object _) {}),
      ],
    ]);
  }

  /// Re-reads the signed-in profile, e.g. to see whether an admin has
  /// approved a waiting expert account.
  Future<void> refreshProfile() async {
    final epoch = _epoch;
    final saves = _profileSaves;
    final p = await profileRepository.fetchMine();
    // Signed out, or a save came after this read: what it saved is newer.
    if (p == null || epoch != _epoch || saves != _profileSaves) return;
    profile = p;
    notifyListeners();
  }

  /// Saves [grade] into the signed-in profile's details (the prompt shown
  /// when [needsGrade]). Keeps every other answer as is.
  Future<void> saveGrade(String grade) => saveAnswers({'grade': grade});

  // ---- Role helpers --------------------------------------------------------
  bool get isAdmin => profile?.role == SummitRole.admin;
  bool get isVolunteer => profile?.role == SummitRole.volunteer;

  /// Whether the current role auto-spectates on "Add to my day" — i.e. adds
  /// straight as a spectator with no chooser (the Parent / Spectator role).
  bool get autoSpectates => profile?.role == SummitRole.parentSpectator;

  /// The ordered "Add to my day" options for [role]:
  ///   * participant / volunteer → participate, spectate
  ///   * expert                  → serve as expert, spectate
  ///   * admin                   → participate, spectate, manage
  ///   * parent/spectator        → spectate only (auto-added; no chooser shown)
  /// Defaults to participate + spectate for an unknown/absent role.
  List<AddMode> addModesForRole(SummitRole? role) => switch (role) {
    SummitRole.expert => const [AddMode.expert, AddMode.spectate],
    SummitRole.admin => const [
      AddMode.participate,
      AddMode.spectate,
      AddMode.manage,
    ],
    SummitRole.parentSpectator => const [AddMode.spectate],
    _ => const [AddMode.participate, AddMode.spectate],
  };

  /// The "Add to my day" options for the signed-in user.
  List<AddMode> get myAddModes => addModesForRole(profile?.role);

  /// Capability flags (server-owned; admins implicitly have them all).
  bool get canEditSessions => isAdmin || (profile?.canEditSessions ?? false);
  bool get canPostAnnouncements =>
      isAdmin || (profile?.canPostAnnouncements ?? false);
  bool get canCheckInFrontDesk =>
      isAdmin || (profile?.canCheckInFrontDesk ?? false);

  /// Whether to surface the "New announcement" composer. Admins always; a
  /// volunteer only when they can post AND actually have a discipline to target
  /// (posting requires a scope, so `can_post_announcements` with no discipline
  /// is inert — don't show a composer that leads nowhere).
  bool get canComposeAnnouncement {
    if (isAdmin) return true;
    final p = profile;
    if (p == null || !p.canPostAnnouncements) return false;
    return p.managedDisciplines.isNotEmpty;
  }

  /// The volunteer's subtype label (e.g. "EAF Ambassador"), or null.
  String? get volunteerSubtypeLabel => profile?.volunteerSubtype?.label;

  /// Whether the signed-in user may manage content in [disciplineId] (admins:
  /// always; volunteers: only when they can edit sessions and are scoped to it
  /// or hold the `*` wildcard).
  bool canManageDiscipline(String disciplineId) =>
      profile?.canManageDiscipline(disciplineId) ?? false;

  /// Whether the signed-in user may post an announcement to [disciplineId].
  bool canPostToDiscipline(String disciplineId) =>
      profile?.canPostToDiscipline(disciplineId) ?? false;

  /// For a volunteer, the human-readable disciplines they manage (names, or
  /// "All disciplines" for the `*` wildcard). Null for non-volunteers / no
  /// scope yet.
  String? get volunteerScopeLabel {
    final p = profile;
    if (p == null || p.role != SummitRole.volunteer) return null;
    final ids = p.managedDisciplines;
    if (ids.isEmpty) return null;
    if (ids.contains('*')) return 'All disciplines';
    return ids
        .map((id) {
          final match = _disciplines.where((d) => d.id == id);
          return match.isNotEmpty ? match.first.name : id;
        })
        .join(' · ');
  }

  // ---- Test/dev-login accounts ---------------------------------------------
  // Set when the current session was established via the dev-login bypass, so
  // the gate can auto-assign the role (from the allowlist) instead of showing
  // the manual role picker — a real user still onboards normally.
  bool _isTestAccountSession = false;

  /// A one-time notice to show after a test account is auto-onboarded, e.g.
  /// "…automatically assigned the Participant role…". Read once via
  /// [consumeTestAccountNotice].
  String? _testAccountNotice;

  /// Marks that the just-created session came from the dev-login bypass.
  void markTestAccountSignIn() => _isTestAccountSession = true;

  /// Undoes [markTestAccountSignIn] when the test sign-in fails.
  void clearTestAccountSignIn() => _isTestAccountSession = false;

  /// Returns the pending test-account notice and clears it (shown once).
  String? consumeTestAccountNotice() {
    final n = _testAccountNotice;
    _testAccountNotice = null;
    return n;
  }

  /// Loads the signed-in user's profile, then their catalog + schedule + feed.
  /// Called by the auth gate once a session exists.
  Future<void> loadProfile() async {
    final epoch = _epoch;
    profileLoading = true;
    profileLoadFailed = false;
    notifyListeners();
    try {
      final mine = await profileRepository.fetchMine();
      if (epoch != _epoch) return;
      profile = mine;
      // Test accounts skip the manual role picker: assign the role straight from
      // the allowlist (participant if unlisted) so the tester lands in the app
      // already "being" that persona.
      if (_isTestAccountSession && profile != null && !profile!.onboarded) {
        await _autoOnboardTestAccount();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Profile load failed: $e');
      profileLoadFailed = true;
    } finally {
      profileLoading = false;
      notifyListeners();
    }
    if (profileLoadFailed || epoch != _epoch) return;
    // Independent reads, so they run at once instead of one after another.
    // None of them throws.
    await Future.wait([
      loadCatalog(),
      loadSchedule(),
      loadAnnouncements(),
      loadReadAnnouncements(),
      loadNotifications(),
      loadMyAssignments(),
      loadSummitStatus(),
      loadGallery(),
      loadExpertRequests(),
    ]);
    // Signed out while those ran: don't reopen the realtime feed.
    if (epoch != _epoch) return;
    subscribeAnnouncements();
    subscribeNotifications();
  }

  /// Auto-onboards a dev-login test account: picks the role from the allowlist
  /// (admin > volunteer > participant), saves the profile onboarded, and lets
  /// the server trigger apply the subtype/capabilities. Sets [_testAccountNotice].
  Future<void> _autoOnboardTestAccount() async {
    final p = profile;
    if (p == null) return;
    SummitRole role;
    try {
      // Gated roles come from the allowlist (the trigger re-verifies on save).
      if (await allowlistRepository.isEligible(SummitRole.admin)) {
        role = SummitRole.admin;
      } else if (await allowlistRepository.isEligible(SummitRole.volunteer)) {
        role = SummitRole.volunteer;
      } else {
        // Open roles (participant/expert/parent-spectator) aren't in any sheet,
        // so infer from the code email's local part — test accounts are named by
        // role (expert@…, spectator@…, participant@…).
        role = _inferOpenTestRole(p.email);
      }
    } catch (_) {
      role = _inferOpenTestRole(p.email);
    }
    // A friendly default name from the email's local part (e.g. "student-plain").
    final localPart = p.email.split('@').first;
    p.fullName = p.fullName.isNotEmpty ? p.fullName : localPart;
    p.role = role;
    p.onboarded = true;
    await profileRepository.save(p);
    // Re-read so the trigger's enforced role + subtype/capabilities land locally.
    profile = await profileRepository.fetchMine() ?? p;
    final subtype = profile!.volunteerSubtype?.label;
    final roleText = subtype == null
        ? profile!.role.label
        : '${profile!.role.label} · $subtype';
    _testAccountNotice =
        'Testing account: you were given the $roleText role '
        'automatically, so there is no role picker.';
  }

  /// Infers an OPEN role for a test account from its code-email local part.
  /// Only used for dev-login accounts not covered by the allowlist.
  static SummitRole _inferOpenTestRole(String email) {
    final local = email.split('@').first.toLowerCase();
    if (local.contains('expert')) return SummitRole.expert;
    if (local.contains('spectator') || local.contains('parent')) {
      return SummitRole.parentSpectator;
    }
    return SummitRole.participant;
  }

  /// Saves the finished onboarding profile and marks the user onboarded, so
  /// the auth gate moves them into the app.
  Future<void> completeOnboarding(UserProfile updated) async {
    final previousRole = profile?.onboarded == true ? profile?.role : null;
    updated.onboarded = true;
    _profileSaves++;
    await profileRepository.save(updated);
    _profileSaves++;
    // A new account picks its tracks next; an expert does after BeAMentor.
    if (previousRole == null) {
      trackPickPending = updated.role != SummitRole.expert;
    }
    // Re-read so the server's enforced role + volunteer scope/capabilities (set
    // by the role_allowlist trigger) are reflected locally, not just what we sent.
    profile = await profileRepository.fetchMine() ?? updated;
    notifyListeners();
    // A role change can move sessions down to spectating (or drop managed
    // ones) on the server; pull the schedule so it shows right away.
    if (previousRole != null && previousRole != profile!.role) {
      await loadCatalog();
      await loadSchedule();
      await loadMyAssignments();
      await loadExpertRequests();
    }
  }

  /// Saves [phone] into the signed-in profile's details (the prompt shown
  /// when [needsPhoneNumber]). Keeps every other answer as is.
  Future<void> savePhoneNumber(String phone) => saveAnswers({'phone': phone});

  /// Why this account can't take [role], or null when it can. Volunteers and
  /// organizers have to be on the Summit team's list. The server checks it
  /// again; asking first is what lets a screen say why.
  Future<String?> roleProblem(SummitRole role) async {
    if (!role.isGated) return null;
    try {
      if (await allowlistRepository.isEligible(role)) return null;
    } catch (_) {
      // The list couldn't be read, which is not a no.
      return SummitRoleX.allowlistCheckFailedMessage;
    }
    final email = authService.currentUser?.email ?? profile?.email ?? '';
    return isAppleRelayEmail(email)
        ? SummitRoleX.hiddenEmailMessage
        : role.notAllowedMessage;
  }

  /// Changes the sign-up answers in [changes] (null removes one), and the name
  /// and role when given. Every other answer stays as the backend has it now:
  /// the website and other phones change them too, so a save never builds on
  /// what this phone read when it opened.
  Future<void> saveAnswers(
    Map<String, String?> changes, {
    String? fullName,
    SummitRole? role,
  }) async {
    final now = await profileRepository.fetchMine() ?? profile;
    final user = authService.currentUser;
    final details = {...?now?.details};
    changes.forEach((key, value) {
      if (value == null) {
        details.remove(key);
      } else {
        details[key] = value;
      }
    });
    await completeOnboarding(
      UserProfile(
        id: now?.id ?? user?.id ?? '',
        email: now?.email ?? user?.email ?? '',
        fullName: fullName ?? now?.fullName ?? '',
        role: role ?? now?.role ?? SummitRole.participant,
        details: details,
      ),
    );
  }

  /// Signs the user out and clears their in-memory state.
  Future<void> signOut() async {
    _epoch++;
    try {
      await _unsubscribeAnnouncements();
      await _unsubscribeNotifications();
    } catch (_) {
      // Offline: the channels close with the connection.
    }
    // While still signed in, so the token can be removed from this account.
    await pushService.stop();
    try {
      await authService.signOut();
    } catch (_) {
      // Offline, the phone is signed out and only the server wasn't told.
      // Nothing of theirs stays on screen either way.
      if (authService.isSignedIn) rethrow;
    }
    _clearAccount();
    notifyListeners();
  }

  /// Another account signed in without [signOut] in between (a session that
  /// ran out): drops what the last one left behind. The auth gate calls it
  /// before its first build, so it doesn't notify.
  void forgetOtherAccount(String? userId) {
    final p = profile;
    if (p == null || p.id.isEmpty || p.id == userId) return;
    _epoch++;
    unawaited(_unsubscribeAnnouncements().catchError((Object _) {}));
    unawaited(_unsubscribeNotifications().catchError((Object _) {}));
    _clearAccount();
  }

  void _clearAccount() {
    profile = null;
    profileLoadFailed = false;
    summitStatus = SummitStatus.unknown;
    myFeedback = const [];
    myEafInterest = null;
    _myRegistrations.clear();
    exhibitTeams = const [];
    _disciplines = const [];
    dayBlocks = const [];
    _catalogLoadedAt = null;
    announcements = const [];
    notifications = const [];
    notificationsError = null;
    notificationsAvailable = false;
    galleryPhotos = const [];
    _seenAnnouncementIds.clear();
    _openedAnnouncementIds.clear();
    _dismissedAnnouncementIds.clear();
    _readStateLoaded = false;
    myAssignedSessionIds = const {};
    expertRequests = const [];
    rooms = const [];
    _isTestAccountSession = false;
    _testAccountNotice = null;
    trackPickPending = false;
    scheduleLoaded = false;
    _scheduleLoading = false;
    _scheduleFailed = false;
    _assignmentsFailed = false;
    _resumedAt = null;
    _dismissedBanners.clear();
  }
}

/// Global instance used throughout the skeleton.
final appState = AppState();
