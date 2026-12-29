import 'dart:async';
import 'dart:typed_data';

import '../../models/broadcast.dart';
import '../../models/exhibit_teams.dart';
import '../../models/metrics.dart';
import '../../models/models.dart';
import '../../models/user_profile.dart';
import '../auth_service.dart';
import '../repositories.dart';
import 'sample_store.dart';

/// In-memory implementations of the repository interfaces, backed by a shared
/// [SampleStore]. Enforce the same capacity + no-overlap rules the live backend
/// does server-side, so demo mode behaves like the real thing.

class SampleCatalogRepository implements CatalogRepository {
  SampleCatalogRepository(this._store);

  final SampleStore _store;

  @override
  Future<List<Discipline>> fetchAll() async => _store.disciplines;

  @override
  Future<List<DayBlock>> fetchDayBlocks() async => _store.dayBlocks;

  @override
  Future<void> createDiscipline(Map<String, dynamic> data) async {
    _store.disciplines.add(Discipline.fromMap(data));
  }
}

class SampleContentRepository implements ContentRepository {
  // Session authoring is a no-op in demo mode; the catalog is read-only sample
  // content. Kept so admin/volunteer UIs don't crash when there's no backend.
  @override
  Future<void> createSession(Map<String, dynamic> data) async {}

  @override
  Future<void> updateSession(String id, Map<String, dynamic> data) async {}

  @override
  Future<void> deleteSession(String id) async {}

  // No live registrations to clash with in demo mode.
  @override
  Future<int> previewTimeConflicts(
    String sessionId,
    String start,
    String end,
  ) async => 0;

  @override
  Future<void> notifyTimeConflicts(String sessionId) async {}
}

class SampleScheduleRepository implements ScheduleRepository {
  SampleScheduleRepository(this._store);

  final SampleStore _store;

  @override
  Future<Map<String, ParticipationType>> fetchMyRegistrations() async => {
    ..._store.myRegistrations,
  };

  @override
  Future<RegistrationResult> toggle(
    String sessionId, {
    ParticipationType type = ParticipationType.participant,
    Map<String, String> answers = const {},
    ProjectChoice? project,
    String? newOwnerId,
    bool? add,
    bool confirmOverlap = false,
  }) async {
    if (_store.myRegistrations.containsKey(sessionId)) {
      if (add == true) return const RegistrationResult.added();
      try {
        _leaveTeam(_myEntry(sessionId)?.teamId, newOwnerId);
      } on TeamCodeException catch (e) {
        return RegistrationResult.invalidProject(e.message);
      }
      _store.myRegistrations.remove(sessionId);
      _store.rosters[sessionId]?.removeWhere((e) => e.userId == _demoUserId);
      return const RegistrationResult(RegistrationOutcome.removed);
    }
    if (add == false) {
      return const RegistrationResult(RegistrationOutcome.removed);
    }
    final session = _store.sessionById(sessionId);
    if (session == null) {
      // register_for_session raises 'Session not found' here.
      throw StateError('Track not found');
    }
    // Same rule as register_for_session: only an approved expert can serve
    // as one.
    if (type == ParticipationType.expert) {
      final p = _store.profile;
      if (p?.role != SummitRole.expert ||
          p?.expertStatus != ExpertStatus.approved) {
        return RegistrationResult.invalidProject(
          projectProblemMessage('expert_not_approved')!,
        );
      }
    }
    if (type == ParticipationType.participant && session.participationClosed) {
      return const RegistrationResult(RegistrationOutcome.participationClosed);
    }
    if (session.isFull) {
      return const RegistrationResult(RegistrationOutcome.full);
    }
    final clash = _clash(session, type, project);
    if (clash != null &&
        !(clash.conflictKind == ConflictKind.exhibitTeam && confirmOverlap)) {
      return clash;
    }
    final RosterEntry entry;
    try {
      entry = _entryFor(
        session,
        type: type,
        answers: answers,
        project: type == ParticipationType.participant ? project : null,
      );
    } on TeamCodeException catch (e) {
      return RegistrationResult.invalidProject(e.message);
    }
    _store.myRegistrations[sessionId] = type;
    // Reflect the join on the demo roster so the Participants tab shows it.
    (_store.rosters[sessionId] ??= []).add(entry);
    return RegistrationResult.added(
      teamCode: project?.action == ProjectAction.createTeam
          ? entry.teamCode
          : null,
    );
  }

  /// The overlap rule of register_for_session: two tracks at the same time are
  /// a conflict, unless one is an exhibit the user is at with a team
  /// ([ConflictKind.exhibitTeam], which they can confirm).
  RegistrationResult? _clash(
    Session session,
    ParticipationType type,
    ProjectChoice? project,
  ) {
    final exhibiting =
        session.teamExhibit && type == ParticipationType.participant;
    final withTeam =
        exhibiting &&
        (project?.action == ProjectAction.createTeam ||
            project?.action == ProjectAction.joinTeam);
    RegistrationResult? allowed;
    for (final MapEntry(key: id, value: how) in _store.myRegistrations.entries) {
      final other = _store.sessionById(id);
      if (other == null || !other.overlaps(session)) continue;
      final otherExhibit =
          other.teamExhibit && how == ParticipationType.participant;
      final otherTeam = otherExhibit && _myEntry(id)?.teamId != null;
      final kind = otherExhibit && !otherTeam
          ? ConflictKind.exhibitingSolo
          : exhibiting && !withTeam
          ? ConflictKind.exhibitNeedsTeam
          : withTeam || otherTeam
          ? ConflictKind.exhibitTeam
          : ConflictKind.registered;
      final result = RegistrationResult(
        RegistrationOutcome.conflict,
        other.title,
        kind,
      );
      if (kind != ConflictKind.exhibitTeam) return result;
      allowed ??= result;
    }
    return allowed;
  }

  @override
  Future<List<ExhibitTeam>> fetchMyExhibitTeams() async {
    final out = <ExhibitTeam>[];
    for (final MapEntry(key: id, value: how) in _store.myRegistrations.entries) {
      final exhibit = _store.sessionById(id);
      final team = _teamById(_myEntry(id)?.teamId);
      if (exhibit == null ||
          !exhibit.teamExhibit ||
          how != ParticipationType.participant ||
          team == null) {
        continue;
      }
      final members = [
        ExhibitMember(
          name: team.members[_demoUserId] ?? 'You',
          isMe: true,
          away: [
            for (final other in _store.mySessionIds.map(_store.sessionById))
              if (other != null && other.id != id && other.overlaps(exhibit))
                awaySpan(exhibit, other),
          ],
        ),
        for (final m in team.members.entries)
          if (m.key != _demoUserId)
            ExhibitMember(
              name: m.value,
              away: _store.awayByUser[m.key] ?? const [],
            ),
      ];
      out.add(
        ExhibitTeam(
          sessionId: id,
          title: exhibit.title,
          projectName: team.projectName,
          teamCode: team.code,
          members: members,
          gaps: gapsIn(
            (start: exhibit.startMinutes, end: exhibit.endMinutes),
            [for (final m in members) m.away],
          ),
        ),
      );
    }
    return out;
  }

  @override
  Future<Map<String, String>> fetchMyAnswers(String sessionId) async => {
    ...?_myEntry(sessionId)?.answers,
  };

  @override
  Future<MyProject?> fetchMyProject(String sessionId) async {
    final e = _myEntry(sessionId);
    if (e == null || e.isTeam == null) return null;
    final max =
        _store.sessionById(sessionId)?.maxTeamSize ?? kDefaultMaxTeamSize;
    final team = _teamById(e.teamId);
    if (team == null) {
      return MyProject(
        isTeam: false,
        projectName: e.projectName ?? '',
        maxTeamSize: max,
      );
    }
    return MyProject(
      isTeam: true,
      projectName: team.projectName,
      teamCode: team.code,
      isOwner: team.ownerId == _demoUserId,
      maxTeamSize: max,
      members: [
        for (final m in team.members.entries)
          TeamMember(id: m.key, name: m.value, isOwner: m.key == team.ownerId),
      ],
    );
  }

  @override
  Future<TeamLookup> findTeam(String sessionId, String code) async {
    final team = _store.teams[normalizeTeamCode(code)];
    if (team == null) return const TeamLookup(TeamLookupOutcome.notFound);
    if (team.sessionId != sessionId) {
      return TeamLookup(
        TeamLookupOutcome.wrongSession,
        sessionTitle: _store.sessionById(team.sessionId)?.title,
      );
    }
    final max =
        _store.sessionById(sessionId)?.maxTeamSize ?? kDefaultMaxTeamSize;
    if (team.removedIds.contains(_demoUserId)) {
      return TeamLookup(
        TeamLookupOutcome.removed,
        projectName: team.projectName,
      );
    }
    if (max < 2) return const TeamLookup(TeamLookupOutcome.teamsNotAllowed);
    return TeamLookup(
      team.members.length >= max
          ? TeamLookupOutcome.full
          : TeamLookupOutcome.found,
      projectName: team.projectName,
      memberCount: team.members.length,
      maxTeamSize: max,
    );
  }

  @override
  Future<MyProject> updateMyRegistration(
    String sessionId, {
    required Map<String, String> answers,
    required ProjectChoice project,
    String? newOwnerId,
  }) async {
    final roster = _store.rosters[sessionId];
    final i = roster?.indexWhere((e) => e.userId == _demoUserId) ?? -1;
    final session = _store.sessionById(sessionId);
    if (roster == null ||
        i < 0 ||
        session == null ||
        roster[i].participationType != ParticipationType.participant) {
      throw StateError("You're not registered as a participant here.");
    }
    final current = roster[i];
    if (project.action == ProjectAction.solo && session.teamExhibit) {
      final during = [
        for (final other in _store.mySessionIds.map(_store.sessionById))
          if (other != null &&
              other.id != sessionId &&
              other.overlaps(session))
            other.title,
      ];
      final reason = soloBlockedReason(during);
      if (reason != null) throw TeamCodeException(reason);
    }
    final rejoining =
        project.action == ProjectAction.joinTeam &&
        normalizeTeamCode(project.teamCode ?? '') == current.teamCode;
    if (project.action == ProjectAction.stayOnTeam || rejoining) {
      final team = _teamById(current.teamId);
      if (team == null) {
        throw const TeamCodeException("That team doesn't exist anymore.");
      }
      final name = rejoining ? '' : project.projectName?.trim() ?? '';
      if (name.isNotEmpty) team.projectName = name;
      roster[i] = _withTeam(current, team, answers);
    } else {
      // Validate the destination before leaving the old team so a bad code
      // (or a missing new owner) changes nothing.
      _entryFor(
        session,
        type: ParticipationType.participant,
        answers: answers,
        project: project,
        dryRun: true,
      );
      _leaveTeam(current.teamId, newOwnerId);
      roster[i] = _entryFor(
        session,
        type: ParticipationType.participant,
        answers: answers,
        project: project,
        attended: current.attended,
      );
    }
    return (await fetchMyProject(sessionId))!;
  }

  @override
  Future<void> transferTeamOwnership(
    String sessionId,
    String newOwnerId,
  ) async {
    final team = _teamById(_myEntry(sessionId)?.teamId);
    if (team == null || team.ownerId != _demoUserId) {
      throw const TeamCodeException("Only the team's owner can hand it over.");
    }
    if (newOwnerId == _demoUserId || !team.members.containsKey(newOwnerId)) {
      throw const TeamCodeException(
        "That person isn't on your team anymore. Pick someone else.",
      );
    }
    team.ownerId = newOwnerId;
  }

  @override
  Future<void> removeTeamMember(String sessionId, String userId) async {
    final team = _teamById(_myEntry(sessionId)?.teamId);
    if (team == null || team.ownerId != _demoUserId) {
      throw const TeamCodeException(
        "Only the team's owner can remove members.",
      );
    }
    if (userId == _demoUserId) {
      throw const TeamCodeException(
        'To leave your own team, use "Leave team and continue solo".',
      );
    }
    if (team.members.remove(userId) == null) {
      throw const TeamCodeException("That person isn't on your team anymore.");
    }
    team.removedIds.add(userId);
  }

  RosterEntry? _myEntry(String sessionId) {
    for (final e in _store.rosters[sessionId] ?? const <RosterEntry>[]) {
      if (e.userId == _demoUserId) return e;
    }
    return null;
  }

  SampleTeam? _teamById(String? id) {
    if (id == null) return null;
    for (final t in _store.teams.values) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Takes the demo user off [teamId]. Mirrors teams_ownership_setup.sql: an
  /// owner with teammates must name [newOwnerId]; an emptied team is deleted.
  void _leaveTeam(String? teamId, String? newOwnerId) {
    final team = _teamById(teamId);
    if (team == null) return;
    final others = team.members.keys.where((id) => id != _demoUserId);
    if (team.ownerId == _demoUserId && others.isNotEmpty) {
      if (newOwnerId == null) {
        throw const TeamCodeException(
          'You own this team. Choose a teammate to take over before you '
          'leave.',
        );
      }
      if (!others.contains(newOwnerId)) {
        throw const TeamCodeException(
          "That person isn't on your team anymore. Pick someone else.",
        );
      }
      team.ownerId = newOwnerId;
    }
    team.members.remove(_demoUserId);
    if (team.members.isEmpty) _store.teams.remove(team.code);
  }

  /// Builds the demo user's roster entry for [project], creating or joining a
  /// team as needed (unless [dryRun]). Throws [TeamCodeException] for an
  /// unusable project answer.
  RosterEntry _entryFor(
    Session session, {
    required ParticipationType type,
    required Map<String, String> answers,
    ProjectChoice? project,
    bool attended = false,
    bool dryRun = false,
  }) {
    final base = RosterEntry(
      userId: _demoUserId,
      name: _store.profile?.fullName.isNotEmpty == true
          ? _store.profile!.fullName
          : 'You',
      email: _store.profile?.email ?? '',
      attended: attended,
      participationType: type,
      answers: answers,
      role: _store.profile?.role.id,
      details: {
        for (final e in (_store.profile?.details ?? const {}).entries)
          e.key: '${e.value ?? ''}',
      },
    );
    if (project == null) return base;
    final name = project.projectName?.trim() ?? '';
    switch (project.action) {
      case ProjectAction.solo:
        if (name.isEmpty) {
          throw const TeamCodeException('Please enter your project name.');
        }
        return RosterEntry(
          userId: base.userId,
          name: base.name,
          email: base.email,
          attended: attended,
          participationType: type,
          answers: answers,
          isTeam: false,
          projectName: name,
          role: base.role,
          details: base.details,
        );
      case ProjectAction.createTeam:
        if (!session.teamsAllowed) throw _soloOnly;
        if (name.isEmpty) {
          throw const TeamCodeException('Please enter your project name.');
        }
        if (dryRun) return base;
        final prefix = teamCodePrefix(
          session.disciplineId,
          session.disciplineName,
        );
        var n = 1000 + _store.teams.length;
        while (_store.teams.containsKey('$prefix$n')) {
          n++;
        }
        final team = SampleTeam(
          id: 'team-$prefix$n',
          sessionId: session.id,
          code: '$prefix$n',
          projectName: name,
          ownerId: _demoUserId,
        );
        _store.teams[team.code] = team;
        return _withTeam(base, team, answers);
      case ProjectAction.joinTeam:
        final team = _store.teams[normalizeTeamCode(project.teamCode ?? '')];
        if (team == null) {
          throw const TeamCodeException(
            "We couldn't find a team with that code.",
          );
        }
        if (team.sessionId != session.id) {
          throw const TeamCodeException(
            'That team code is for a different track.',
          );
        }
        if (team.removedIds.contains(_demoUserId)) {
          throw const TeamCodeException(
            "That team's owner removed you from it, so you can't rejoin it.",
          );
        }
        if (!team.members.containsKey(_demoUserId) && !session.teamsAllowed) {
          throw _soloOnly;
        }
        if (!team.members.containsKey(_demoUserId) &&
            team.members.length >= session.maxTeamSize) {
          throw const TeamCodeException('That team is already full.');
        }
        if (dryRun) return base;
        return _withTeam(base, team, answers);
      case ProjectAction.stayOnTeam:
        throw const TeamCodeException("You're not on a team yet.");
    }
  }

  RosterEntry _withTeam(
    RosterEntry e,
    SampleTeam team,
    Map<String, String> answers,
  ) {
    team.members.putIfAbsent(e.userId, () => e.name);
    return RosterEntry(
      userId: e.userId,
      name: e.name,
      email: e.email,
      attended: e.attended,
      participationType: e.participationType,
      answers: answers,
      isTeam: true,
      projectName: team.projectName,
      teamId: team.id,
      teamCode: team.code,
      isTeamOwner: team.ownerId == e.userId,
      role: e.role,
      details: e.details,
    );
  }

  static const _soloOnly = TeamCodeException(
    "This track is solo only. Teams are not allowed.",
  );

  /// Stable id for the demo user's own roster entry in sample mode.
  static const String _demoUserId = 'demo-user';
}

class SampleProfileRepository implements ProfileRepository {
  SampleProfileRepository(this._store);

  final SampleStore _store;

  @override
  Future<UserProfile?> fetchMine() async => _store.profile;

  @override
  Future<void> save(UserProfile profile) async {
    // Like the live upsert of toMap(): only the columns the app writes change.
    // Server-owned fields and per-user state stay as stored.
    final old = _store.profile;
    _store.profile = old == null || old.id != profile.id
        ? profile
        : UserProfile(
            id: profile.id,
            email: profile.email,
            fullName: profile.fullName,
            role: profile.role,
            onboarded: profile.onboarded,
            details: profile.details,
            volunteerHours: old.volunteerHours,
            volunteerSubtype: old.volunteerSubtype,
            canEditSessions: old.canEditSessions,
            canPostAnnouncements: old.canPostAnnouncements,
            canCheckInFrontDesk: old.canCheckInFrontDesk,
            expertStatus: old.expertStatus,
            expertQueueSeenAt: old.expertQueueSeenAt,
            managedDisciplines: old.managedDisciplines,
            codeOfConductVersion: old.codeOfConductVersion,
            photoConsent: old.photoConsent,
            tracksCodeOfConduct: old.tracksCodeOfConduct,
            tracksBeamentor: old.tracksBeamentor,
            beamentorSubmittedAt: old.beamentorSubmittedAt,
            beamentorVerifiedAt: old.beamentorVerifiedAt,
          );
  }

  @override
  Future<void> agreeToCodeOfConduct(
    String version, {
    bool? photoConsent,
  }) async {
    final p = _store.profile;
    if (p == null) return;
    p.codeOfConductVersion = version;
    if (photoConsent != null) p.photoConsent = photoConsent;
  }

  @override
  Future<void> patch(Map<String, dynamic> fields) async {
    final p = _store.profile;
    if (p == null) return;
    if (fields.containsKey('volunteer_hours')) {
      p.volunteerHours = (fields['volunteer_hours'] as num).toDouble();
    }
    if (fields.containsKey('notifications_enabled')) {
      p.pushEnabled = fields['notifications_enabled'] as bool;
    }
    if (fields.containsKey('email_updates')) {
      p.emailUpdates = fields['email_updates'] as bool;
    }
    if (fields.containsKey('expert_queue_seen_at')) {
      p.expertQueueSeenAt = DateTime.parse(
        fields['expert_queue_seen_at'] as String,
      );
    }
  }

  /// Demo mode has no sessions the role change would move.
  @override
  Future<List<RoleChangeItem>> previewRoleChange(SummitRole role) async =>
      const [];
}

class SampleAnnouncementsRepository implements AnnouncementsRepository {
  SampleAnnouncementsRepository(this._store);

  final SampleStore _store;

  @override
  Future<List<Announcement>> fetch() async => _store.announcements;

  /// Demo posts stay on this device.
  @override
  Future<AnnouncementReview> review({
    required String title,
    required String body,
    String? disciplineId,
    List<String> attachmentNames = const [],
  }) async => const AnnouncementReview(people: 0, emails: 0);

  @override
  Future<String> emailTest({
    required String title,
    required String body,
    String? disciplineId,
    List<String> attachmentNames = const [],
  }) => throw BroadcastException.fromCode(null, test: true);

  @override
  Future<bool> update(
    String id, {
    required String title,
    required String body,
    required List<AnnouncementAttachment> attachments,
  }) async {
    final i = _store.announcements.indexWhere((a) => a.id == id);
    if (i < 0) return false;
    final old = _store.announcements[i];
    _store.announcements[i] = Announcement(
      id: old.id,
      title: title,
      body: body,
      author: old.author,
      audience: old.audience,
      timeAgo: old.timeAgo,
      pinned: old.pinned,
      disciplineId: old.disciplineId,
      targetUserId: old.targetUserId,
      createdBy: old.createdBy,
      createdAt: old.createdAt,
      editedAt: DateTime.now(),
      attachments: attachments,
    );
    return true;
  }

  @override
  Future<void> create({
    required String title,
    required String body,
    required String author,
    String audience = 'Everyone',
    bool pinned = false,
    String? disciplineId,
    List<AnnouncementAttachment> attachments = const [],
  }) async {
    _store.announcements.insert(
      0,
      Announcement(
        id: 'local-${DateTime.now().microsecondsSinceEpoch}',
        title: title,
        body: body,
        author: author,
        audience: audience,
        timeAgo: 'just now',
        pinned: pinned,
        disciplineId: disciplineId,
        createdAt: DateTime.now(),
        attachments: attachments,
      ),
    );
  }

  // Attachments need Storage, so demo mode doesn't offer them (the composer
  // hides the buttons when the backend isn't live).
  @override
  Future<AnnouncementAttachment> uploadAttachment(
    Uint8List bytes,
    String fileName,
  ) => throw UnsupportedError('Attachments need the live backend');

  @override
  Future<void> deleteAttachments(
    Iterable<AnnouncementAttachment> attachments,
  ) async {}

  @override
  Future<({Set<String> seen, Set<String> opened})> fetchReadState() async => (
    seen: {..._store.seenAnnouncementIds},
    opened: {..._store.openedAnnouncementIds},
  );

  @override
  Future<void> markSeen(Iterable<String> ids) async =>
      _store.seenAnnouncementIds.addAll(ids);

  @override
  Future<void> markOpened(String id) async {
    _store.seenAnnouncementIds.add(id);
    _store.openedAnnouncementIds.add(id);
  }

  @override
  Future<Set<String>> fetchDismissed() async => {
    ..._store.dismissedAnnouncementIds,
  };

  @override
  Future<void> hideForMe(String id) async =>
      _store.dismissedAnnouncementIds.add(id);

  @override
  Future<void> unhideForMe(String id) async =>
      _store.dismissedAnnouncementIds.remove(id);

  @override
  Future<void> deleteForEveryone(String id) async =>
      _store.announcements.removeWhere((a) => a.id == id);

  // No realtime in demo mode: a stream that never emits. The feed still works
  // via fetch() + pull-to-refresh.
  @override
  Stream<AnnouncementEvent> get events => const Stream.empty();

  @override
  Future<void> stopEvents() async {}
}

class SampleGalleryRepository implements GalleryRepository {
  SampleGalleryRepository(this._store);

  final SampleStore _store;

  // Demo mode ignores the bucket name and returns the seeded sample photos.
  @override
  Future<List<GalleryPhoto>> fetchPhotos(String bucket) async =>
      _store.galleryPhotos;
}

class SampleSessionMediaRepository implements SessionMediaRepository {
  // In-memory per-session photos, so the editor's add/remove works in demo mode
  // (bytes are discarded; a data-free placeholder URL stands in for the upload).
  final Map<String, List<GalleryPhoto>> _bySession = {};

  @override
  Future<List<GalleryPhoto>> fetchPhotos(String sessionId) async => [
    ...?_bySession[sessionId],
  ];

  @override
  Future<GalleryPhoto> uploadPhoto(
    String sessionId,
    Uint8List bytes,
    String fileName,
  ) async {
    final photo = GalleryPhoto(
      id: fileName,
      imageUrl: 'https://picsum.photos/seed/$sessionId-$fileName/1200/675',
    );
    (_bySession[sessionId] ??= []).add(photo);
    return photo;
  }

  @override
  Future<void> deletePhoto(String sessionId, String fileName) async {
    _bySession[sessionId]?.removeWhere((p) => p.id == fileName);
  }
}

/// Sample notes for the bell, so the list has something to show without a
/// backend. Read state lives in memory.
class SampleNotificationsRepository implements NotificationsRepository {
  SampleNotificationsRepository();

  final List<AppNotification> _items = [
    AppNotification(
      id: 'n1',
      kind: NotificationKind.reminder,
      title: 'Coming up at 10:30 AM: AI Playground',
      body: 'Your track starts within the hour.',
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
    ),
    AppNotification(
      id: 'n2',
      kind: NotificationKind.announcement,
      title: 'Summit Organizer posted to everyone',
      body: 'Parking and drop-off',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
  ];

  @override
  Future<List<AppNotification>> fetch({int limit = 100}) async =>
      _items.take(limit).toList();

  @override
  Future<void> markRead([Iterable<String>? ids]) async {
    final now = DateTime.now();
    final only = ids?.toSet();
    for (var i = 0; i < _items.length; i++) {
      if (only == null || only.contains(_items[i].id)) {
        _items[i] = _items[i].markedRead(now);
      }
    }
  }

  @override
  Future<void> queueMyReminders() async {}

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<void> stopChanges() async {}
}

class SampleAllowlistRepository implements AllowlistRepository {
  // Gated roles never appear in demo mode (no auth gate), so nobody is eligible.
  @override
  Future<bool> isEligible(SummitRole role) async => false;
}

/// In-memory rooms catalog (seeded from the sample sessions' rooms).
class SampleRoomsRepository implements RoomsRepository {
  SampleRoomsRepository(this._store);

  final SampleStore _store;

  @override
  Future<List<Room>> fetchAll() async {
    final list = [..._store.rooms]
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    return list;
  }

  @override
  Future<void> create(Map<String, dynamic> data) async {
    _store.rooms.add(
      Room(
        id: 'room-${DateTime.now().microsecondsSinceEpoch}',
        name: (data['name'] ?? '') as String,
        sortOrder: (data['sort_order'] as num?)?.toInt() ?? 0,
      ),
    );
  }

  @override
  Future<void> update(String id, Map<String, dynamic> data) async {
    final i = _store.rooms.indexWhere((r) => r.id == id);
    if (i < 0) return;
    final old = _store.rooms[i];
    _store.rooms[i] = Room(
      id: old.id,
      name: (data['name'] ?? old.name) as String,
      sortOrder: (data['sort_order'] as num?)?.toInt() ?? old.sortOrder,
    );
  }

  @override
  Future<void> delete(String id) async {
    _store.rooms.removeWhere((r) => r.id == id);
  }
}

/// In-memory manual hour logs for demo mode and tests.
class SampleVolunteerHoursRepository implements VolunteerHoursRepository {
  SampleVolunteerHoursRepository(this._store);

  final SampleStore _store;

  @override
  Future<List<VolunteerHourLog>> fetchMine() async =>
      [..._store.hourLogs]..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  @override
  Future<void> add(
    DateTime startedAt,
    DateTime endedAt,
    String description,
  ) async {
    _store.hourLogs.add(
      VolunteerHourLog(
        id: 'log-${DateTime.now().microsecondsSinceEpoch}',
        startedAt: startedAt,
        endedAt: endedAt,
        description: description,
      ),
    );
  }

  @override
  Future<void> update(
    String id,
    DateTime startedAt,
    DateTime endedAt,
    String description,
  ) async {
    final i = _store.hourLogs.indexWhere((l) => l.id == id);
    if (i < 0) return;
    _store.hourLogs[i] = VolunteerHourLog(
      id: id,
      startedAt: startedAt,
      endedAt: endedAt,
      description: description,
    );
  }

  @override
  Future<void> delete(String id) async {
    _store.hourLogs.removeWhere((l) => l.id == id);
  }
}

/// In-memory summit status and follow-ups for demo mode and tests.
class SampleSummitRepository implements SummitRepository {
  SampleSummitRepository(this._store);

  final SampleStore _store;

  @override
  Future<SummitStatus> fetchStatus() async => _store.summitStatus;

  @override
  Future<List<ExpertFeedback>> fetchMyFeedback() async => [
    ..._store.expertFeedback,
  ];

  @override
  Future<void> submitFeedback(List<ExpertFeedback> items) async {
    for (final item in items) {
      _store.expertFeedback.removeWhere(
        (f) => f.kind == item.kind && f.sessionId == item.sessionId,
      );
      _store.expertFeedback.add(item);
    }
  }

  @override
  Future<bool?> fetchMyEafInterest() async => _store.eafInterest;

  @override
  Future<void> setEafInterest(bool yes) async => _store.eafInterest = yes;

  @override
  Future<Map<String, String>> fetchArchieQuestions() async => const {};
}

/// In-memory volunteer↔session assignments, replicating the server overlap
/// guard: an assignment is refused if the target session's time overlaps any of
/// that volunteer's other assignments OR the demo user's personal registrations.
class SampleAssignmentRepository implements AssignmentRepository {
  SampleAssignmentRepository(this._store);

  final SampleStore _store;

  @override
  Future<Set<String>> fetchMyAssignedSessionIds() async => {
    ..._store.myAssignedSessionIds,
  };

  @override
  Future<List<VolunteerRef>> fetchSessionVolunteers(String sessionId) async => [
    ...?_store.sessionVolunteers[sessionId],
  ];

  @override
  Future<List<VolunteerRef>> fetchVolunteers() async => [..._store.volunteers];

  @override
  Future<List<VolunteerRef>> fetchVolunteerHub() async => const [
    VolunteerRef(
      id: 'demo-admin-1',
      name: 'Sam Okafor',
      email: '',
      role: 'admin',
      phone: '(925) 555-0100',
    ),
    VolunteerRef(
      id: 'demo-vol-1',
      name: 'Maya Chen',
      email: '',
      role: 'volunteer',
      subtype: 'student_volunteer',
      phone: '(925) 555-0142',
    ),
    VolunteerRef(
      id: 'demo-vol-2',
      name: 'Priya Natarajan',
      email: '',
      role: 'volunteer',
      subtype: 'parent_volunteer',
      phone: '(925) 555-0187',
    ),
    VolunteerRef(
      id: 'demo-vol-3',
      name: 'Jordan Ellis',
      email: '',
      role: 'volunteer',
      subtype: 'eaf_ambassador',
      phone: '(925) 555-0119',
    ),
  ];

  @override
  Future<AssignmentResult> assign(
    String sessionId,
    String userId, {
    bool confirmRegistered = false,
  }) async {
    final target = _store.sessionById(sessionId);
    if (target == null) {
      return const AssignmentResult(AssignmentOutcome.assigned);
    }
    final existing = _store.assignmentsByUser[userId] ?? <String>{};
    if (existing.contains(sessionId)) {
      return const AssignmentResult(AssignmentOutcome.assigned);
    }
    // Overlap against the volunteer's other assignments + demo registrations
    // (excluding this session — registering for it is not a conflict).
    final commitments = {...existing, ..._store.mySessionIds};
    for (final id in commitments) {
      if (id == sessionId) continue;
      final other = _store.sessionById(id);
      if (other != null && other.overlaps(target)) {
        return AssignmentResult(AssignmentOutcome.conflict, other.title);
      }
    }
    // Signed up for this very session: they remove it first (mirrors
    // registrations_manage_overlap.sql; confirmRegistered no longer applies).
    if (_store.mySessionIds.contains(sessionId)) {
      return AssignmentResult(
        AssignmentOutcome.conflict,
        target.title,
        ConflictKind.registeredThis,
      );
    }
    (_store.assignmentsByUser[userId] ??= <String>{}).add(sessionId);
    final vols = _store.sessionVolunteers[sessionId] ??= <VolunteerRef>[];
    final ref = _store.volunteers.where((v) => v.id == userId);
    vols.add(
      ref.isNotEmpty
          ? ref.first
          : VolunteerRef(id: userId, name: userId, email: ''),
    );
    return const AssignmentResult(AssignmentOutcome.assigned);
  }

  @override
  Future<void> unassign(String sessionId, String userId) async {
    _store.assignmentsByUser[userId]?.remove(sessionId);
    _store.sessionVolunteers[sessionId]?.removeWhere((v) => v.id == userId);
  }

  @override
  Future<AssignmentResult> setManage(String sessionId, bool manage) async {
    if (!manage) {
      _store.myAssignedSessionIds.remove(sessionId);
      return const AssignmentResult(AssignmentOutcome.assigned);
    }
    final target = _store.sessionById(sessionId);
    if (target == null) {
      return const AssignmentResult(AssignmentOutcome.assigned);
    }
    // Overlap against everything already on the demo user's schedule
    // (registrations + other managed sessions), excluding this session.
    final commitments = {
      ..._store.myRegistrations.keys,
      ..._store.myAssignedSessionIds,
    };
    for (final id in commitments) {
      if (id == sessionId) continue;
      final other = _store.sessionById(id);
      if (other != null && other.overlaps(target)) {
        return AssignmentResult(AssignmentOutcome.conflict, other.title);
      }
    }
    _store.myAssignedSessionIds.add(sessionId);
    return const AssignmentResult(AssignmentOutcome.assigned);
  }

  bool _isMe(String userId) => userId == _store.profile?.id;

  @override
  Future<List<ReplacedItem>?> previewManagerAssignment(
    String sessionId,
    String userId,
  ) async {
    final target = _store.sessionById(sessionId);
    if (target == null) return const [];
    final items = <ReplacedItem>[];
    if (_isMe(userId)) {
      for (final e in _store.myRegistrations.entries) {
        final other = _store.sessionById(e.key);
        if (other == null) continue;
        if (e.key == sessionId || other.overlaps(target)) {
          items.add(
            ReplacedItem(
              sessionId: e.key,
              title: other.title,
              kind: e.key == sessionId
                  ? ReplacedKind.registeredThis
                  : ReplacedKind.registered,
              participationType: e.value,
            ),
          );
        }
      }
    }
    final managed = _isMe(userId)
        ? _store.myAssignedSessionIds
        : _store.assignmentsByUser[userId] ?? const <String>{};
    for (final id in managed) {
      final other = _store.sessionById(id);
      if (id != sessionId && other != null && other.overlaps(target)) {
        items.add(
          ReplacedItem(
            sessionId: id,
            title: other.title,
            kind: ReplacedKind.managing,
          ),
        );
      }
    }
    return items;
  }

  @override
  Future<List<ReplacedItem>> assignManagerReplacingConflicts(
    String sessionId,
    String userId,
  ) async {
    final items = await previewManagerAssignment(sessionId, userId) ?? [];
    for (final item in items) {
      if (item.kind == ReplacedKind.managing) {
        if (_isMe(userId)) _store.myAssignedSessionIds.remove(item.sessionId);
        await unassign(item.sessionId, userId);
      } else if (_isMe(userId)) {
        _store.myRegistrations.remove(item.sessionId);
      }
    }
    if (_isMe(userId)) {
      _store.myAssignedSessionIds.add(sessionId);
    } else {
      (_store.assignmentsByUser[userId] ??= <String>{}).add(sessionId);
      final vols = _store.sessionVolunteers[sessionId] ??= <VolunteerRef>[];
      final ref = _store.volunteers.where((v) => v.id == userId);
      vols.add(
        ref.isNotEmpty
            ? ref.first
            : VolunteerRef(id: userId, name: userId, email: ''),
      );
    }
    return items;
  }
}

/// In-memory attendance: per-session rosters and the front-desk directory.
class SampleAttendanceRepository implements AttendanceRepository {
  SampleAttendanceRepository(this._store);

  final SampleStore _store;

  @override
  Future<List<RosterEntry>> fetchSessionRoster(String sessionId) async => [
    ...?_store.rosters[sessionId],
  ];

  @override
  Future<void> markSessionAttendance(
    String sessionId,
    String userId,
    bool attended,
  ) async {
    final roster = _store.rosters[sessionId];
    if (roster == null) return;
    final i = roster.indexWhere((e) => e.userId == userId);
    if (i >= 0) roster[i] = roster[i].copyWith(attended: attended);
  }

  @override
  Future<SessionRemovalOutcome> removeFromSession(
    String sessionId,
    String userId,
  ) async {
    final roster = _store.rosters[sessionId];
    final i = roster?.indexWhere((e) => e.userId == userId) ?? -1;
    if (roster == null || i < 0) return SessionRemovalOutcome.notRegistered;
    final entry = roster.removeAt(i);
    (_store.sessionRemovals[sessionId] ??= []).insert(
      0,
      SessionRemoval(
        userId: entry.userId,
        name: entry.name,
        email: entry.email,
        participationType: entry.participationType,
        removedBy: _store.profile?.fullName,
        removedAt: DateTime.now(),
      ),
    );
    return SessionRemovalOutcome.removed;
  }

  @override
  Future<void> allowBackToSession(String sessionId, String userId) async {
    _store.sessionRemovals[sessionId]?.removeWhere((r) => r.userId == userId);
  }

  @override
  Future<List<SessionRemoval>> fetchSessionRemovals(String sessionId) async => [
    ...?_store.sessionRemovals[sessionId],
  ];

  @override
  Future<List<Attendee>> fetchAttendeeDirectory([String query = '']) async {
    final q = query.trim().toLowerCase();
    return [
      for (final a in _store.attendees)
        if (q.isEmpty ||
            a.name.toLowerCase().contains(q) ||
            a.email.toLowerCase().contains(q))
          a,
    ];
  }

  @override
  Future<void> markSummitCheckin(String attendeeId, bool present) async {
    final i = _store.attendees.indexWhere((a) => a.id == attendeeId);
    if (i >= 0) {
      _store.attendees[i] = _store.attendees[i].copyWith(present: present);
    }
    if (!present) _store.checkedInAt.remove(attendeeId);
    _changes.add(null);
  }

  @override
  Future<ScanCheckinResult> scanSummitCheckin(String attendeeId) async {
    final i = _store.attendees.indexWhere((a) => a.id == attendeeId);
    if (i < 0) {
      return ScanCheckinResult(
        outcome: ScanCheckinOutcome.notFound,
        attendeeId: attendeeId,
      );
    }
    final a = _store.attendees[i];
    final arrivedAt = _store.checkedInAt[a.id];
    if (a.present) {
      return ScanCheckinResult(
        outcome: ScanCheckinOutcome.alreadyCheckedIn,
        attendeeId: a.id,
        name: a.name,
        email: a.email,
        role: a.role,
        checkedInAt: arrivedAt,
      );
    }
    final now = DateTime.now();
    _store.attendees[i] = a.copyWith(present: true);
    _store.checkedInAt[a.id] = now;
    _changes.add(null);
    return ScanCheckinResult(
      outcome: ScanCheckinOutcome.checkedIn,
      attendeeId: a.id,
      name: a.name,
      email: a.email,
      role: a.role,
      checkedInAt: now,
    );
  }

  // Sample mode has nobody signed in, so there's no one to report on.
  @override
  Future<MyCheckinStatus> fetchMyCheckin() async => MyCheckinStatus.notArrived;

  @override
  Future<CheckinStats> fetchCheckinStats() async =>
      CheckinStats.fromAttendees(_store.attendees);

  // Stands in for realtime: fires on every local check-in change.
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> checkinChanges() => _changes.stream;
}

/// No-account auth for demo mode: nobody is ever signed in, and the OTP calls
/// are unreachable because the auth gate isn't shown without a live backend.
class SampleAuthService implements AuthService {
  @override
  Stream<void> get authStateChanges => const Stream.empty();

  @override
  AuthUser? get currentUser => null;

  @override
  bool get isSignedIn => false;

  @override
  Future<void> sendEmailOtp(String email) async {
    throw const AuthFailure('Sign-in is unavailable in demo mode.');
  }

  @override
  Future<void> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    throw const AuthFailure('Sign-in is unavailable in demo mode.');
  }

  @override
  Future<bool> isTestAccount(String email) async => false;

  @override
  Future<void> signInWithTestAccount({
    required String email,
    required String password,
  }) async {
    throw const AuthFailure('Sign-in is unavailable in demo mode.');
  }

  @override
  bool get supportsGoogleSignIn => false;

  @override
  Future<void> signInWithGoogle() async {
    throw const AuthFailure('Sign-in is unavailable in demo mode.');
  }

  @override
  Future<void> signOut() async {}
}

/// In-memory expert approval. Nothing is waiting by default; tests seed
/// [requests] and [sessionExperts].
class SampleExpertsRepository implements ExpertsRepository {
  SampleExpertsRepository({
    List<ExpertRequest>? requests,
    Map<String, List<String>>? sessionExperts,
  }) : requests = requests ?? [],
       sessionExperts = sessionExperts ?? {};

  final List<ExpertRequest> requests;
  final Map<String, List<String>> sessionExperts;

  /// userId → true (approved) / false (declined), in review order.
  final Map<String, bool> reviewed = {};

  @override
  Future<List<String>> fetchSessionExperts(String sessionId) async =>
      sessionExperts[sessionId] ?? const [];

  @override
  Future<List<ExpertRequest>> fetchRequests() async => List.of(requests);

  @override
  Future<bool> review(String userId, {required bool approve}) async {
    final before = requests.length;
    requests.removeWhere((r) => r.userId == userId);
    if (requests.length == before) return false;
    reviewed[userId] = approve;
    return true;
  }

  @override
  Future<void> acknowledgeDecline() async {}
}

/// Demo metrics, built from the sample rosters.
class SampleMetricsRepository implements MetricsRepository {
  SampleMetricsRepository(this._store);

  final SampleStore _store;

  @override
  Future<List<PhotoPermission>> fetchPhotoPermissions() async => const [
    PhotoPermission(
      userId: 'demo-1',
      name: 'Ava Thompson',
      email: 'ava@example.com',
      role: SummitRole.participant,
      school: 'Emerald High School',
      granted: false,
    ),
    PhotoPermission(
      userId: 'demo-2',
      name: 'Ben Ortiz',
      email: 'ben@example.com',
      role: SummitRole.parentSpectator,
      granted: true,
    ),
    PhotoPermission(
      userId: 'demo-3',
      name: 'Chloe Park',
      email: 'chloe@example.com',
      role: SummitRole.volunteer,
    ),
  ];

  @override
  Future<SummitMetrics> fetchSummitMetrics() async {
    final people = <String, MetricsPerson>{};
    final registrations = <MetricsRegistration>[];
    for (final MapEntry(key: sessionId, value: roster)
        in _store.rosters.entries) {
      final session = _store.sessionById(sessionId);
      for (final e in roster) {
        people[e.userId] ??= MetricsPerson(
          id: e.userId,
          role: SummitRoleX.fromId(e.role),
          school: schoolLabel(e.details['school']),
          grade: gradeLabel(e.details['grade']),
        );
        registrations.add(
          MetricsRegistration(
            userId: e.userId,
            sessionId: sessionId,
            disciplineId: session?.disciplineId ?? '',
            disciplineName: session?.disciplineName ?? '',
            type: e.participationType,
          ),
        );
      }
    }
    return SummitMetrics(
      people: people.values.toList(),
      registrations: registrations,
    );
  }
}

/// In-memory bug reports for demo mode.
class SampleBugReportsRepository implements BugReportsRepository {
  final _reports = <BugReport>[];
  var _next = 1;

  @override
  Future<ReportSubmitResult> submit(BugReportInput input) async {
    if (input.name.trim().isEmpty) throw StateError('name_required');
    if (input.description.trim().isEmpty) {
      throw StateError('description_required');
    }
    final ticket = _next++;
    _reports.insert(
      0,
      BugReport(
        id: newUuid(),
        ticketNo: ticket,
        kind: input.kind,
        reporterName: input.name.trim(),
        description: input.description.trim(),
        screenshots: const [],
        client: input.client,
        snapshot: const {},
        resolved: false,
        createdAt: DateTime.now(),
      ),
    );
    return ReportSubmitResult(
      ticketNo: ticket,
      emailed: input.emailCopy ? false : null,
    );
  }

  @override
  Future<int> reportContent({
    required ReportTarget target,
    required ContentReportReason reason,
    String details = '',
    String? personId,
  }) async => _next++;

  @override
  Future<List<BugReport>> fetchAll() async => [..._reports];

  @override
  Future<void> setResolved(String id, bool resolved) async {
    final i = _reports.indexWhere((r) => r.id == id);
    if (i >= 0) _reports[i] = _reports[i].withResolved(resolved);
  }

  @override
  Future<List<String>> screenshotUrls(List<String> paths) async => const [];
}

/// Demo mode has no pushes, so there's nothing to save.
class SampleDeviceTokensRepository implements DeviceTokensRepository {
  @override
  Future<void> register(String token, String platform) async {}

  @override
  Future<void> unregister(String token) async {}
}

/// Demo mode: nothing is emailed; a send only shows up in the Sent list.
class SampleBroadcastsRepository implements BroadcastsRepository {
  final _history = <BroadcastRecord>[];

  @override
  Future<BroadcastStatus> fetchStatus() async => BroadcastStatus(
    emailCount: 3,
    pushEnabled: false,
    history: List.of(_history),
  );

  @override
  Future<String> sendTest(BroadcastDraft draft) async => 'you@example.com';

  @override
  Future<BroadcastRecord> send(String id, BroadcastDraft draft) async {
    final record = BroadcastRecord(
      id: id,
      createdAt: DateTime.now(),
      subject: draft.channel.hasEmail ? draft.subject : null,
      pushTitle: draft.channel.hasPush ? draft.pushTitle : null,
      sent: draft.channel.hasEmail ? 3 : 0,
    );
    _history.insert(0, record);
    return record;
  }

  @override
  Future<BroadcastRecord> finish(String id) async =>
      _history.firstWhere((r) => r.id == id);
}
