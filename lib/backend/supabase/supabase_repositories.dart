import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import '../../models/broadcast.dart';
import '../../models/exhibit_teams.dart';
import '../../models/metrics.dart';
import '../../models/models.dart';
import '../../models/user_profile.dart';
import '../repositories.dart';

/// Supabase implementations of the app's repository interfaces. All Supabase
/// query syntax lives here (and in the auth service) — nowhere else in the app.

/// Reads the catalog: disciplines with their sessions nested in. Sessions come
/// from the `sessions_with_counts` view so each carries a live `enrolled` count
/// and its discipline name.
class SupabaseCatalogRepository implements CatalogRepository {
  SupabaseCatalogRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Discipline>> fetchAll() async {
    final discRows =
        await _client.from('disciplines').select().order('sort_order', ascending: true);

    final sessRows = await _client
        .from('sessions_with_counts')
        .select()
        .order('start_time', ascending: true);

    final byDiscipline = <String, List<Session>>{};
    for (final row in sessRows) {
      final did = row['discipline_id'].toString();
      (byDiscipline[did] ??= <Session>[]).add(Session.fromMap(row));
    }

    return discRows
        .map((d) => Discipline.fromMap(
              d,
              sessions: byDiscipline[d['id'].toString()] ?? const [],
            ))
        .toList();
  }

  @override
  Future<List<DayBlock>> fetchDayBlocks() async {
    final rows = await _client
        .from('summit_day_blocks')
        .select()
        .order('start_time', ascending: true);
    return rows.map(DayBlock.fromMap).toList();
  }

  @override
  Future<void> createDiscipline(Map<String, dynamic> data) async {
    await _client.from('disciplines').insert(data);
  }
}

/// Create/update/delete sessions. Creates and edits are gated by RLS to admins
/// and volunteers who can edit sessions and are scoped to the session's
/// discipline; deletes are admin-only.
class SupabaseContentRepository implements ContentRepository {
  SupabaseContentRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> createSession(Map<String, dynamic> data) async {
    try {
      await _client.from('sessions').insert(data);
    } on PostgrestException catch (e) {
      // An insert RLS refuses fails with insufficient_privilege.
      if (e.code == '42501') throw const SessionWriteDeniedException();
      rethrow;
    }
  }

  @override
  Future<void> updateSession(String id, Map<String, dynamic> data) async {
    // An update RLS refuses doesn't error — it just matches no rows — so ask
    // for the updated row back to tell a denial apart from success.
    final rows =
        await _client.from('sessions').update(data).eq('id', id).select('id');
    if (rows.isEmpty) throw const SessionWriteDeniedException();
  }

  @override
  Future<void> deleteSession(String id) async {
    // Like updateSession: a delete RLS refuses matches no rows and no error.
    final rows =
        await _client.from('sessions').delete().eq('id', id).select('id');
    if (rows.isEmpty) throw const SessionWriteDeniedException();
  }

  @override
  Future<int> previewTimeConflicts(
      String sessionId, String start, String end) async {
    try {
      final res = await _client.rpc('session_time_conflicts', params: {
        'p_session_id': sessionId,
        'p_start': start,
        'p_end': end,
      });
      return (res as List).length;
    } catch (_) {
      // RPC not deployed yet / transient — don't block the save over a warning.
      return 0;
    }
  }

  @override
  Future<void> notifyTimeConflicts(String sessionId) async {
    await _client.rpc('notify_session_time_conflicts', params: {
      'p_session_id': sessionId,
    });
  }
}

/// The signed-in user's schedule (`registrations`). Reads are RLS-scoped to the
/// caller; toggles go through the `register_for_session` RPC, which enforces
/// capacity + no-time-overlap server-side.
class SupabaseScheduleRepository implements ScheduleRepository {
  SupabaseScheduleRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, ParticipationType>> fetchMyRegistrations() async {
    final rows = await _client
        .from('registrations')
        .select('session_id, participation_type');
    return {
      for (final r in rows)
        r['session_id'].toString():
            ParticipationTypeX.fromId(r['participation_type'] as String?),
    };
  }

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
    final Object? res;
    try {
      res = await _client.rpc(
        'register_for_session',
        params: {
          'p_session_id': sessionId,
          'p_participation_type': type.id,
          'p_answers': answers,
          'p_project_mode': project?.modeId,
          'p_project_name': project?.projectName,
          'p_team_code': project?.teamCode,
          // Only sent when set, so the call also matches the pre-ownership
          // signature of the RPC (teams_setup.sql).
          'p_new_owner_id': ?newOwnerId,
          // Only sent when set, like the owner id above.
          'p_intent': ?switch (add) {
            true => 'add',
            false => 'remove',
            null => null,
          },
          if (confirmOverlap) 'p_confirm_overlap': true,
        },
      );
    } on PostgrestException catch (e) {
      // Refusals raised as errors: a removed team member or session
      // registrant, registration not open yet, or a grade that can't
      // participate here.
      if (e.message.contains('participation_limit_reached')) {
        return RegistrationResult.invalidProject(
            (e.hint?.trim().isNotEmpty ?? false)
                ? e.hint!
                : participationLimitMessage);
      }
      final refusal = registrationRefusalMessage(e.message);
      if (refusal != null) return RegistrationResult.invalidProject(refusal);
      rethrow;
    }
    final map = (res as Map).cast<String, dynamic>();
    final raw = (map['outcome'] ?? 'added') as String;
    final problem = projectProblemMessage(raw);
    if (problem != null) return RegistrationResult.invalidProject(problem);
    return switch (raw) {
      'removed' => const RegistrationResult(RegistrationOutcome.removed),
      'full' => const RegistrationResult(RegistrationOutcome.full),
      'participation_closed' =>
        const RegistrationResult(RegistrationOutcome.participationClosed),
      'conflict' => RegistrationResult(
          RegistrationOutcome.conflict,
          map['conflicting_title'] as String?,
          conflictKindFrom(map['conflict_kind']),
        ),
      _ => RegistrationResult.added(teamCode: map['team_code'] as String?),
    };
  }

  @override
  Future<List<ExhibitTeam>> fetchMyExhibitTeams() async {
    try {
      return ExhibitTeam.parse(await _client.rpc('my_exhibit_teams'));
    } catch (e) {
      if (kDebugMode) debugPrint('Exhibit teams load failed: $e');
      return const [];
    }
  }

  @override
  Future<Map<String, String>> fetchMyAnswers(String sessionId) async {
    final row = await _client
        .from('registrations')
        .select('answers')
        .eq('session_id', sessionId)
        .maybeSingle();
    return RosterEntry.parseAnswers(row?['answers']);
  }

  @override
  Future<MyProject?> fetchMyProject(String sessionId) async {
    final res = await _client.rpc(
      'fetch_my_project',
      params: {'p_session_id': sessionId},
    );
    return MyProject.fromMap((res as Map?)?.cast<String, dynamic>());
  }

  @override
  Future<TeamLookup> findTeam(String sessionId, String code) async {
    final res = await _client.rpc(
      'find_team',
      params: {'p_session_id': sessionId, 'p_code': code},
    );
    final map = (res as Map).cast<String, dynamic>();
    return switch (map['outcome']) {
      'found' || 'full' => TeamLookup(
          map['outcome'] == 'full'
              ? TeamLookupOutcome.full
              : TeamLookupOutcome.found,
          projectName: map['project_name'] as String?,
          memberCount: (map['member_count'] as num?)?.toInt() ?? 0,
          maxTeamSize: (map['max_team_size'] as num?)?.toInt() ??
              kDefaultMaxTeamSize,
        ),
      'teams_not_allowed' =>
        const TeamLookup(TeamLookupOutcome.teamsNotAllowed),
      'removed' => TeamLookup(
          TeamLookupOutcome.removed,
          projectName: map['project_name'] as String?,
        ),
      'wrong_session' => TeamLookup(
          TeamLookupOutcome.wrongSession,
          sessionTitle: map['session_title'] as String?,
        ),
      'too_many_tries' => const TeamLookup(TeamLookupOutcome.tooManyTries),
      _ => const TeamLookup(TeamLookupOutcome.notFound),
    };
  }

  @override
  Future<MyProject> updateMyRegistration(
    String sessionId, {
    required Map<String, String> answers,
    required ProjectChoice project,
    String? newOwnerId,
  }) async {
    final Object? res;
    try {
      res = await _client.rpc(
        'update_my_registration',
        params: {
          'p_session_id': sessionId,
          'p_answers': answers,
          'p_project_mode': project.modeId,
          'p_project_name': project.projectName,
          'p_team_code': project.teamCode,
          'p_new_owner_id': ?newOwnerId,
        },
      );
    } on PostgrestException catch (e) {
      if (e.message.contains('removed_from_team')) {
        throw TeamCodeException(projectProblemMessage('removed_from_team')!);
      }
      rethrow;
    }
    final map = (res as Map).cast<String, dynamic>();
    final outcome = map['outcome'] as String?;
    final problem = projectProblemMessage(outcome);
    if (problem != null) throw TeamCodeException(problem);
    if (outcome == 'exhibit_overlap') {
      throw TeamCodeException(
          soloBlockedReason(['${map['conflicting_title'] ?? 'Another track'}'])!);
    }
    if (outcome != 'updated') {
      throw StateError("You're not registered as a participant here.");
    }
    // Re-read so a team edit comes back with its full member list.
    return await fetchMyProject(sessionId) ??
        MyProject(
          isTeam: map['team_code'] != null,
          projectName: (map['project_name'] ?? '') as String,
          teamCode: map['team_code'] as String?,
        );
  }

  @override
  Future<void> transferTeamOwnership(
      String sessionId, String newOwnerId) async {
    final res = await _client.rpc(
      'transfer_team_ownership',
      params: {'p_session_id': sessionId, 'p_new_owner_id': newOwnerId},
    );
    final outcome = (res as Map?)?['outcome'];
    if (outcome == 'transferred') return;
    throw TeamCodeException(projectProblemMessage(outcome as String?) ??
        "Only the team's owner can hand it over.");
  }

  @override
  Future<void> removeTeamMember(String sessionId, String userId) async {
    final res = await _client.rpc(
      'remove_team_member',
      params: {'p_session_id': sessionId, 'p_user_id': userId},
    );
    switch ((res as Map?)?['outcome']) {
      case 'removed':
        return;
      case 'not_member':
        throw const TeamCodeException("That person isn't on your team anymore.");
      case 'cannot_remove_self':
        throw const TeamCodeException(
            'To leave your own team, use "Leave team and continue solo".');
      default:
        throw const TeamCodeException(
            "Only the team's owner can remove members.");
    }
  }
}

/// Reads and writes the signed-in user's own `profiles` row (RLS-scoped to
/// `auth.uid()`).
class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<UserProfile?> fetchMine() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    final row = await _client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();

    if (row == null) {
      return UserProfile(id: user.id, email: user.email ?? '');
    }
    return UserProfile.fromMap(row);
  }

  @override
  Future<void> save(UserProfile profile) async {
    await _client.from('profiles').upsert(profile.toMap());
  }

  @override
  Future<void> patch(Map<String, dynamic> fields) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    await _client.from('profiles').update(fields).eq('id', user.id);
  }

  @override
  Future<void> agreeToCodeOfConduct(String version,
      {bool? photoConsent}) async {
    await _client.rpc('agree_to_code_of_conduct', params: {
      'p_version': version,
      'p_photo_consent': photoConsent,
    });
  }

  @override
  Future<List<RoleChangeItem>> previewRoleChange(SummitRole role) async {
    final res = await _client.rpc(
      'preview_role_change',
      params: {'p_role': role.id},
    );
    return [
      for (final m in (res as List? ?? const []))
        RoleChangeItem.fromMap((m as Map).cast<String, dynamic>()),
    ];
  }
}

/// Expert approval RPCs (`supabase/expert_approval.sql`).
class SupabaseExpertsRepository implements ExpertsRepository {
  SupabaseExpertsRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<String>> fetchSessionExperts(String sessionId) async {
    final res = await _client.rpc(
      'session_experts',
      params: {'p_session_id': sessionId},
    );
    return [for (final name in res as List) name as String];
  }

  @override
  Future<List<ExpertRequest>> fetchRequests() async {
    final res = await _client.rpc('fetch_expert_requests');
    return [
      for (final row in res as List)
        ExpertRequest.fromMap((row as Map).cast<String, dynamic>()),
    ];
  }

  @override
  Future<bool> review(String userId, {required bool approve}) async {
    final res = await _client.rpc(
      'review_expert',
      params: {'p_user_id': userId, 'p_approve': approve},
    );
    return res != 'not_pending';
  }

  @override
  Future<void> acknowledgeDecline() async {
    await _client.rpc('acknowledge_expert_decline');
  }
}

/// Announcements feed + Realtime. Realtime is best-effort: connection errors
/// are swallowed and never reach the UI.
class SupabaseAnnouncementsRepository implements AnnouncementsRepository {
  SupabaseAnnouncementsRepository(this._client);

  final SupabaseClient _client;

  RealtimeChannel? _channel;
  StreamController<AnnouncementEvent>? _controller;

  @override
  Future<List<Announcement>> fetch() async {
    final rows = await _client
        .from('announcements')
        .select()
        .order('pinned', ascending: false)
        .order('created_at', ascending: false);
    return rows.map((r) => Announcement.fromMap(r)).toList();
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
    await _client.from('announcements').insert({
      'title': title,
      'body': body,
      'author': author,
      'audience': audience,
      'pinned': pinned,
      'discipline_id': disciplineId,
      'created_by': _client.auth.currentUser?.id,
      // Only sent when used, so plain posts still work on a project that
      // hasn't run announcement_attachments.sql yet.
      if (attachments.isNotEmpty)
        'attachments': [for (final a in attachments) a.toMap()],
    });
  }

  Future<Map<String, dynamic>> _announcementEmail(
    String mode,
    String title,
    String body,
    String? disciplineId,
    List<String> attachmentNames,
  ) async {
    final res = await _client.functions.invoke(
      'announcement-email',
      body: {
        'mode': mode,
        'title': title,
        'body': body,
        'discipline_id': disciplineId,
        'attachments': [
          for (final name in attachmentNames) {'name': name},
        ],
      },
    );
    return Map<String, dynamic>.from(res.data as Map);
  }

  @override
  Future<AnnouncementReview> review({
    required String title,
    required String body,
    String? disciplineId,
    List<String> attachmentNames = const [],
  }) async {
    final res = await _announcementEmail(
      'preview',
      title,
      body,
      disciplineId,
      attachmentNames,
    );
    return AnnouncementReview(
      people: (res['people'] as num).toInt(),
      emails: (res['emails'] as num).toInt(),
      phones: (res['phones'] as num).toInt(),
      subject: res['subject'] as String,
      html: res['html'] as String,
      pushTitle: res['push_title'] as String,
      pushBody: res['push_body'] as String,
    );
  }

  @override
  Future<String> emailTest({
    required String title,
    required String body,
    String? disciplineId,
    List<String> attachmentNames = const [],
  }) async {
    try {
      final res = await _announcementEmail(
        'test',
        title,
        body,
        disciplineId,
        attachmentNames,
      );
      return res['sent_to'] as String;
    } on FunctionException catch (e) {
      final details = e.details;
      throw BroadcastException.fromCode(
        details is Map ? details['error'] as String? : null,
        test: true,
      );
    } catch (_) {
      throw BroadcastException.fromCode(null, test: true);
    }
  }

  @override
  Future<bool> update(
    String id, {
    required String title,
    required String body,
    required List<AnnouncementAttachment> attachments,
  }) async {
    // RLS lets authors update only their own posts; a refused update matches
    // no rows, so ask for the row back.
    final rows = await _client
        .from('announcements')
        .update({
          'title': title,
          'body': body,
          'attachments': [for (final a in attachments) a.toMap()],
        })
        .eq('id', id)
        .select('id');
    return rows.isNotEmpty;
  }

  static const String _attachmentsBucket = 'announcement_attachments';

  @override
  Future<AnnouncementAttachment> uploadAttachment(
      Uint8List bytes, String fileName) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Not signed in');
    // Keys live under the uploader's folder (Storage RLS checks it) and use a
    // generated name; the original name is kept in the row for display.
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot).toLowerCase();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final path = '${user.id}/a_$stamp$ext';
    final type = contentTypeForFileName(fileName);
    final store = _client.storage.from(_attachmentsBucket);
    await store.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: type),
    );
    return AnnouncementAttachment(
      url: store.getPublicUrl(path),
      path: path,
      name: fileName,
      contentType: type,
      size: bytes.length,
    );
  }

  @override
  Future<void> deleteAttachments(
      Iterable<AnnouncementAttachment> attachments) async {
    final paths = [
      for (final a in attachments)
        if (a.path.isNotEmpty) a.path,
    ];
    if (paths.isEmpty) return;
    try {
      await _client.storage.from(_attachmentsBucket).remove(paths);
    } catch (_) {
      // Best-effort: an orphaned file is harmless.
    }
  }

  @override
  Future<({Set<String> seen, Set<String> opened})> fetchReadState() async {
    if (_client.auth.currentUser == null) {
      return (seen: <String>{}, opened: <String>{});
    }
    try {
      final rows = await _client
          .from('announcement_reads')
          .select('announcement_id, opened_at');
      final seen = <String>{};
      final opened = <String>{};
      for (final r in rows) {
        final id = r['announcement_id'].toString();
        seen.add(id);
        if (r['opened_at'] != null) opened.add(id);
      }
      return (seen: seen, opened: opened);
    } catch (_) {
      // The opened_at column may not exist yet (second migration not run). Fall
      // back to seen-only so the red badge still persists; dots just won't.
      try {
        final rows = await _client
            .from('announcement_reads')
            .select('announcement_id');
        return (
          seen: rows.map((r) => r['announcement_id'].toString()).toSet(),
          opened: <String>{},
        );
      } catch (_) {
        // Reads table not set up at all: treat as none-read.
        return (seen: <String>{}, opened: <String>{});
      }
    }
  }

  @override
  Future<void> markSeen(Iterable<String> ids) async {
    final user = _client.auth.currentUser;
    if (user == null || ids.isEmpty) return;
    final rows = [
      for (final id in ids) {'user_id': user.id, 'announcement_id': id},
    ];
    try {
      // ignoreDuplicates so an already-seen row keeps its opened_at.
      await _client.from('announcement_reads').upsert(
            rows,
            onConflict: 'user_id,announcement_id',
            ignoreDuplicates: true,
          );
    } catch (_) {
      // Best-effort: a missing table / transient error just leaves them unread.
    }
  }

  @override
  Future<void> markOpened(String id) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      // Upsert (update on conflict) so opened_at is set whether or not a "seen"
      // row already exists.
      await _client.from('announcement_reads').upsert(
        {
          'user_id': user.id,
          'announcement_id': id,
          'opened_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'user_id,announcement_id',
      );
    } catch (_) {
      // Best-effort: a missing column / transient error just leaves the dot.
    }
  }

  @override
  Future<Set<String>> fetchDismissed() async {
    if (_client.auth.currentUser == null) return <String>{};
    try {
      final rows = await _client
          .from('announcement_dismissals')
          .select('announcement_id');
      return rows.map((r) => r['announcement_id'].toString()).toSet();
    } catch (_) {
      // Dismissals table not set up (migration not run) → nothing hidden.
      return <String>{};
    }
  }

  @override
  Future<void> hideForMe(String id) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      await _client.from('announcement_dismissals').upsert(
        {'user_id': user.id, 'announcement_id': id},
        onConflict: 'user_id,announcement_id',
        ignoreDuplicates: true,
      );
    } catch (_) {
      // Best-effort: a missing table / transient error just leaves it visible.
    }
  }

  @override
  Future<void> unhideForMe(String id) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      await _client
          .from('announcement_dismissals')
          .delete()
          .eq('user_id', user.id)
          .eq('announcement_id', id);
    } catch (_) {
      // Best-effort: a transient error just leaves it hidden until next sync.
    }
  }

  @override
  Future<void> deleteForEveryone(String id) async {
    // Admin-only, enforced by the DELETE RLS policy — a non-admin call is
    // rejected server-side. Let errors surface so the UI can report them.
    final deleted = await _client
        .from('announcements')
        .delete()
        .eq('id', id)
        .select();
    // A delete RLS refuses matches no rows instead of erroring.
    if (deleted.isEmpty) {
      throw StateError('Announcement $id was not deleted');
    }
    // Clean up its photos/files too (admins may delete any attachment).
    for (final row in deleted) {
      await deleteAttachments(Announcement.fromMap(row).attachments);
    }
  }

  @override
  Stream<AnnouncementEvent> get events {
    final existing = _controller;
    if (existing != null) return existing.stream;

    final controller = StreamController<AnnouncementEvent>.broadcast();
    _controller = controller;
    try {
      _channel = _client
          .channel('public:announcements')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'announcements',
            callback: (payload) {
              final row = payload.newRecord;
              controller.add(AnnouncementEvent(
                id: row['id'].toString(),
                title: (row['title'] ?? 'New announcement') as String,
                body: (row['body'] ?? '') as String,
                createdBy: row['created_by']?.toString(),
                author: (row['author'] ?? '') as String,
                audience: (row['audience'] ?? '') as String,
                disciplineId: row['discipline_id'] as String?,
                targetUserId: row['target_user_id'] as String?,
                announcement: _fullRow(payload),
              ));
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.delete,
            schema: 'public',
            table: 'announcements',
            callback: (payload) {
              // A delete-for-everyone: drop it from every open feed. Default
              // replica identity gives us the primary key in oldRecord, which is
              // all the app needs to remove the row.
              final id = payload.oldRecord['id'];
              if (id == null) return;
              controller.add(AnnouncementEvent(
                id: id.toString(),
                title: '',
                body: '',
                deleted: true,
              ));
            },
          )
          .subscribe((status, error) {
        if (error != null && kDebugMode) {
          debugPrint('Realtime announcements: $status ($error)');
        }
      });
    } catch (e) {
      if (kDebugMode) debugPrint('Realtime subscribe skipped: $e');
    }
    return controller.stream;
  }

  /// The inserted row as a feed item, or null when Realtime flagged the
  /// message (it drops long values from rows that are too big to send) or the
  /// row doesn't parse. Null makes the app reload the feed instead.
  static Announcement? _fullRow(PostgresChangePayload payload) {
    final errors = payload.errors;
    if (errors != null && !(errors is List && errors.isEmpty)) return null;
    try {
      return Announcement.fromMap(payload.newRecord);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> stopEvents() async {
    if (_channel != null) {
      await _client.removeChannel(_channel!);
      _channel = null;
    }
    await _controller?.close();
    _controller = null;
  }
}

/// Lists every image in a public storage [bucket] and resolves each to a public
/// CDN URL. The bucket IS the source of truth — no curation table — so photos
/// are managed purely by uploading/deleting files. Best-effort: any error
/// (missing bucket, offline) yields an empty list so the caller just shows
/// nothing. Listing requires a public SELECT policy on storage.objects for the
/// bucket (see gallery_setup.sql).
class SupabaseGalleryRepository implements GalleryRepository {
  SupabaseGalleryRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<GalleryPhoto>> fetchPhotos(String bucket) async {
    try {
      final store = _client.storage.from(bucket);
      final objects = await store.list();
      final photos = <GalleryPhoto>[];
      for (final o in objects) {
        // Skip subfolders (null id) and the hidden .emptyFolderPlaceholder /
        // any dotfile Supabase keeps for empty prefixes.
        if (o.id == null || o.name.startsWith('.')) continue;
        photos.add(GalleryPhoto(
          id: o.name,
          imageUrl: store.getPublicUrl(o.name),
        ));
      }
      return photos;
    } catch (_) {
      return const [];
    }
  }
}

/// Session photos, stored one folder per session in the `session_photos`
/// bucket. Public read/list; writes are gated server-side (Storage RLS) to
/// admins and the session's discipline editors.
class SupabaseSessionMediaRepository implements SessionMediaRepository {
  SupabaseSessionMediaRepository(this._client);

  final SupabaseClient _client;

  static const String _bucket = 'session_photos';

  @override
  Future<List<GalleryPhoto>> fetchPhotos(String sessionId) async {
    try {
      final store = _client.storage.from(_bucket);
      final objects = await store.list(path: sessionId);
      final photos = <GalleryPhoto>[];
      for (final o in objects) {
        // Skip subfolders (null id) and Supabase's empty-folder placeholder.
        if (o.id == null || o.name.startsWith('.')) continue;
        photos.add(GalleryPhoto(
          id: o.name,
          imageUrl: store.getPublicUrl('$sessionId/${o.name}'),
        ));
      }
      return photos;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<GalleryPhoto> uploadPhoto(
      String sessionId, Uint8List bytes, String fileName) async {
    final store = _client.storage.from(_bucket);
    final path = '$sessionId/$fileName';
    await store.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        upsert: true,
        contentType: _contentTypeFor(fileName),
      ),
    );
    return GalleryPhoto(id: fileName, imageUrl: store.getPublicUrl(path));
  }

  @override
  Future<void> deletePhoto(String sessionId, String fileName) async {
    await _client.storage.from(_bucket).remove(['$sessionId/$fileName']);
  }

  static String _contentTypeFor(String fileName) {
    final f = fileName.toLowerCase();
    if (f.endsWith('.png')) return 'image/png';
    if (f.endsWith('.webp')) return 'image/webp';
    if (f.endsWith('.heic')) return 'image/heic';
    return 'image/jpeg';
  }
}

/// Advisory gated-role eligibility check. RLS only ever returns the caller's own
/// allowlist row; the real guarantee is the server-side enforcement trigger.
/// The bell's Notifications list. Rows are written only by the backend
/// (`notifications_setup.sql`); this reads them and marks them read.
class SupabaseNotificationsRepository implements NotificationsRepository {
  SupabaseNotificationsRepository(this._client);

  final SupabaseClient _client;
  RealtimeChannel? _channel;
  StreamController<void>? _controller;

  @override
  Future<List<AppNotification>> fetch({int limit = 100}) async {
    if (_client.auth.currentUser == null) return const [];
    final rows = await _client
        .from('notifications')
        .select()
        .order('created_at', ascending: false)
        .limit(limit);
    return [for (final r in rows) AppNotification.fromMap(r)];
  }

  @override
  Future<void> markRead([Iterable<String>? ids]) async {
    if (_client.auth.currentUser == null) return;
    if (ids != null && ids.isEmpty) return;
    try {
      await _client.rpc('mark_notifications_read',
          params: {'p_ids': ids?.toList()});
    } catch (e) {
      if (kDebugMode) debugPrint('mark_notifications_read failed: $e');
    }
  }

  @override
  Future<void> queueMyReminders() async {
    if (_client.auth.currentUser == null) return;
    try {
      await _client.rpc('queue_my_session_reminders');
    } catch (e) {
      if (kDebugMode) debugPrint('queue_my_session_reminders failed: $e');
    }
  }

  @override
  Stream<void> get changes {
    final existing = _controller;
    if (existing != null) return existing.stream;
    final controller = StreamController<void>.broadcast();
    _controller = controller;
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return controller.stream;
    try {
      _channel = _client
          .channel('public:notifications:$userId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: userId,
            ),
            callback: (_) => controller.add(null),
          )
          .subscribe((status, error) {
        if (error != null && kDebugMode) {
          debugPrint('Realtime notifications: $status ($error)');
        }
      });
    } catch (e) {
      if (kDebugMode) debugPrint('Realtime notifications skipped: $e');
    }
    return controller.stream;
  }

  @override
  Future<void> stopChanges() async {
    if (_channel != null) {
      await _client.removeChannel(_channel!);
      _channel = null;
    }
    await _controller?.close();
    _controller = null;
  }
}

class SupabaseAllowlistRepository implements AllowlistRepository {
  SupabaseAllowlistRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<bool> isEligible(SummitRole role) async {
    final email = _client.auth.currentUser?.email;
    if (email == null) return false;
    final row = await _client
        .from('role_allowlist')
        .select('email')
        .eq('email', email.toLowerCase())
        .eq('role', role.id)
        .maybeSingle();
    return row != null;
  }
}

/// The admin-managed rooms catalog. Public read; writes are RLS-gated to admins.
class SupabaseRoomsRepository implements RoomsRepository {
  SupabaseRoomsRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Room>> fetchAll() async {
    final rows = await _client
        .from('rooms')
        .select()
        .order('sort_order', ascending: true)
        .order('name', ascending: true);
    return rows.map((r) => Room.fromMap(r)).toList();
  }

  @override
  Future<void> create(Map<String, dynamic> data) async {
    await _client.from('rooms').insert(data);
  }

  @override
  Future<void> update(String id, Map<String, dynamic> data) async {
    await _client.from('rooms').update(data).eq('id', id);
  }

  @override
  Future<void> delete(String id) async {
    await _client.from('rooms').delete().eq('id', id);
  }
}

/// Volunteer↔session assignments. Reads are RLS-scoped; the assign path goes
/// through the `assign_volunteer_to_session` RPC (admin-only, overlap-guarded),
/// and the admin directory/list come from SECURITY DEFINER RPCs.
class SupabaseAssignmentRepository implements AssignmentRepository {
  SupabaseAssignmentRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<Set<String>> fetchMyAssignedSessionIds() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return {};
    final rows = await _client
        .from('session_volunteers')
        .select('session_id')
        .eq('user_id', uid);
    return rows.map((r) => r['session_id'].toString()).toSet();
  }

  @override
  Future<List<VolunteerRef>> fetchSessionVolunteers(String sessionId) async {
    final res = await _client.rpc(
      'fetch_session_volunteers',
      params: {'p_session_id': sessionId},
    );
    return (res as List)
        .map((r) => VolunteerRef.fromMap((r as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<List<VolunteerRef>> fetchVolunteers() async {
    final res = await _client.rpc('fetch_volunteers');
    return (res as List)
        .map((r) => VolunteerRef.fromMap((r as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<List<VolunteerRef>> fetchVolunteerHub() async {
    final res = await _client.rpc('fetch_volunteer_hub');
    return (res as List)
        .map((r) => VolunteerRef.fromMap((r as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<AssignmentResult> assign(String sessionId, String userId,
      {bool confirmRegistered = false}) async {
    final res = await _client.rpc(
      'assign_volunteer_to_session',
      params: {
        'p_session_id': sessionId,
        'p_user_id': userId,
        'p_confirm_registered': confirmRegistered,
      },
    );
    final map = (res as Map).cast<String, dynamic>();
    final outcome = switch ((map['outcome'] ?? 'assigned') as String) {
      'conflict' => AssignmentOutcome.conflict,
      'registered_confirm' => AssignmentOutcome.registeredConfirm,
      _ => AssignmentOutcome.assigned,
    };
    return AssignmentResult(
      outcome,
      map['conflicting_title'] as String?,
      conflictKindFrom(map['conflict_kind']),
    );
  }

  @override
  Future<void> unassign(String sessionId, String userId) async {
    // SECURITY DEFINER RPC: deletes the assignment and notifies the volunteer
    // (personal announcement + in-app banner). Admin-only, enforced server-side.
    await _client.rpc('unassign_volunteer_from_session', params: {
      'p_session_id': sessionId,
      'p_user_id': userId,
    });
  }

  @override
  Future<AssignmentResult> setManage(String sessionId, bool manage) async {
    // Admin self-manage: overlap-guarded self add/remove into session_volunteers.
    final res = await _client.rpc('set_session_manage', params: {
      'p_session_id': sessionId,
      'p_manage': manage,
    });
    final map = (res as Map).cast<String, dynamic>();
    final outcome = switch ((map['outcome'] ?? 'managing') as String) {
      'conflict' => AssignmentOutcome.conflict,
      _ => AssignmentOutcome.assigned,
    };
    return AssignmentResult(
      outcome,
      map['conflicting_title'] as String?,
      conflictKindFrom(map['conflict_kind']),
    );
  }

  @override
  Future<List<ReplacedItem>?> previewManagerAssignment(
      String sessionId, String userId) async {
    try {
      final res = await _client.rpc('preview_manager_assignment',
          params: {'p_session_id': sessionId, 'p_user_id': userId});
      return ReplacedItem.listFrom((res as Map?)?['replaces']);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<ReplacedItem>> assignManagerReplacingConflicts(
      String sessionId, String userId) async {
    final res = await _client.rpc('assign_manager_replacing_conflicts',
        params: {'p_session_id': sessionId, 'p_user_id': userId});
    return ReplacedItem.listFrom((res as Map?)?['replaced']);
  }
}

/// Manual volunteer hour logs, read and written straight against
/// `volunteer_hour_logs`. RLS keeps every row to its owner and only lets
/// volunteers and admins write.
class SupabaseVolunteerHoursRepository implements VolunteerHoursRepository {
  SupabaseVolunteerHoursRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<VolunteerHourLog>> fetchMine() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await _client
        .from('volunteer_hour_logs')
        .select('id, started_at, ended_at, description')
        .eq('user_id', uid)
        .order('started_at', ascending: false);
    return rows.map((r) => VolunteerHourLog.fromMap(r)).toList();
  }

  @override
  Future<void> add(
    DateTime startedAt,
    DateTime endedAt,
    String description,
  ) async {
    await _client.from('volunteer_hour_logs').insert({
      'started_at': startedAt.toUtc().toIso8601String(),
      'ended_at': endedAt.toUtc().toIso8601String(),
      'description': description,
    });
  }

  @override
  Future<void> update(
    String id,
    DateTime startedAt,
    DateTime endedAt,
    String description,
  ) async {
    await _client
        .from('volunteer_hour_logs')
        .update({
          'started_at': startedAt.toUtc().toIso8601String(),
          'ended_at': endedAt.toUtc().toIso8601String(),
          'description': description,
        })
        .eq('id', id);
  }

  @override
  Future<void> delete(String id) async {
    await _client.from('volunteer_hour_logs').delete().eq('id', id);
  }
}

/// Summit date + follow-ups. Reads are RLS-scoped to the caller; writes go
/// through `submit_expert_feedback` / `set_eaf_future_interest`, which check
/// the role and that feedback is open.
class SupabaseSummitRepository implements SummitRepository {
  SupabaseSummitRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<SummitStatus> fetchStatus() async {
    final res = await _client.rpc('fetch_summit_status');
    final row = (res as Map).cast<String, dynamic>();
    // The participate cap and the time-conflict switch (participation_cap.sql)
    // sit on the same row; the website reads them the same way. Best-effort.
    try {
      final switches = await _client
          .from('summit_settings')
          .select('max_participating, schedule_conflicts_on')
          .maybeSingle();
      if (switches != null) row.addAll(switches);
    } catch (_) {}
    try {
      final open = await _client
          .from('summit_settings')
          .select('website_registration_open')
          .maybeSingle();
      if (open != null) row.addAll(open);
    } catch (_) {}
    return SummitStatus.fromMap(row);
  }

  @override
  Future<List<ExpertFeedback>> fetchMyFeedback() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const [];
    final rows = await _client
        .from('expert_feedback')
        .select('kind, session_id, rating, comment')
        .eq('expert_id', uid);
    return rows.map((r) => ExpertFeedback.fromMap(r)).toList();
  }

  @override
  Future<void> submitFeedback(List<ExpertFeedback> items) async {
    await _client.rpc(
      'submit_expert_feedback',
      params: {
        'p_items': [for (final i in items) i.toMap()],
      },
    );
  }

  @override
  Future<bool?> fetchMyEafInterest() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    final row = await _client
        .from('eaf_future_interest')
        .select('wants_to_volunteer')
        .eq('user_id', uid)
        .maybeSingle();
    return row?['wants_to_volunteer'] as bool?;
  }

  @override
  Future<void> setEafInterest(bool yes) async {
    await _client.rpc('set_eaf_future_interest', params: {'p_yes': yes});
  }

  @override
  Future<Map<String, String>> fetchArchieQuestions() async {
    final rows = await _client.from('archie_questions').select('id, question');
    return {
      for (final r in rows) r['id'] as String: r['question'] as String? ?? '',
    };
  }
}

/// Attendance: session rosters + mark, and the front-desk attendee directory +
/// check-in. Every call is a SECURITY DEFINER RPC that enforces the right gate
/// (session assignment / discipline editor, or the front-desk capability)
/// server-side.
class SupabaseAttendanceRepository implements AttendanceRepository {
  SupabaseAttendanceRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<RosterEntry>> fetchSessionRoster(String sessionId) async {
    final res = await _client.rpc(
      'fetch_session_roster',
      params: {'p_session_id': sessionId},
    );
    return (res as List)
        .map((r) => RosterEntry.fromMap((r as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<void> markSessionAttendance(
      String sessionId, String userId, bool attended) async {
    await _client.rpc('mark_session_attendance', params: {
      'p_session_id': sessionId,
      'p_user_id': userId,
      'p_attended': attended,
    });
  }

  @override
  Future<SessionRemovalOutcome> removeFromSession(
      String sessionId, String userId) async {
    final res = await _client.rpc('remove_session_registration',
        params: {'p_session_id': sessionId, 'p_user_id': userId});
    return switch ((res as Map?)?['outcome']) {
      'not_registered' => SessionRemovalOutcome.notRegistered,
      'cannot_remove_self' => SessionRemovalOutcome.cannotRemoveSelf,
      _ => SessionRemovalOutcome.removed,
    };
  }

  @override
  Future<void> allowBackToSession(String sessionId, String userId) async {
    await _client.rpc('allow_back_to_session',
        params: {'p_session_id': sessionId, 'p_user_id': userId});
  }

  @override
  Future<List<SessionRemoval>> fetchSessionRemovals(String sessionId) async {
    final res = await _client.rpc('fetch_session_removals',
        params: {'p_session_id': sessionId});
    return [
      for (final r in res as List)
        SessionRemoval.fromMap((r as Map).cast<String, dynamic>()),
    ];
  }

  @override
  Future<List<Attendee>> fetchAttendeeDirectory([String query = '']) async {
    final res = await _client.rpc(
      'fetch_attendee_directory',
      params: {'p_query': query},
    );
    return (res as List)
        .map((r) => Attendee.fromMap((r as Map).cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<void> markSummitCheckin(String attendeeId, bool present) async {
    await _client.rpc('mark_summit_checkin', params: {
      'p_attendee_id': attendeeId,
      'p_present': present,
    });
  }

  @override
  Future<ScanCheckinResult> scanSummitCheckin(String attendeeId) async {
    final res = await _client.rpc(
      'scan_summit_checkin',
      params: {'p_attendee_id': attendeeId},
    );
    final rows = res as List;
    return rows.isEmpty
        ? ScanCheckinResult(
            outcome: ScanCheckinOutcome.notFound, attendeeId: attendeeId)
        : ScanCheckinResult.fromMap(
            attendeeId, (rows.first as Map).cast<String, dynamic>());
  }

  @override
  Future<MyCheckinStatus> fetchMyCheckin() async {
    final rows = await _client.rpc('my_summit_checkin') as List;
    return rows.isEmpty
        ? MyCheckinStatus.notArrived
        : MyCheckinStatus.fromMap((rows.first as Map).cast<String, dynamic>());
  }

  @override
  Future<CheckinStats> fetchCheckinStats() async {
    final rows = await _client.rpc('fetch_checkin_stats') as List;
    return CheckinStats.fromRows(
        [for (final r in rows) (r as Map).cast<String, dynamic>()]);
  }

  // One channel per listener (each front-desk screen), torn down on cancel.
  // Delivery relies on the front-desk read policy + publication in
  // qr_checkin_setup.sql; without them this simply never emits.
  @override
  Stream<void> checkinChanges() {
    RealtimeChannel? channel;
    late final StreamController<void> controller;
    controller = StreamController<void>(
      onListen: () {
        try {
          channel = _client
              .channel('public:summit_checkins:${identityHashCode(controller)}')
              .onPostgresChanges(
                event: PostgresChangeEvent.all,
                schema: 'public',
                table: 'summit_checkins',
                callback: (_) => controller.add(null),
              )
              .subscribe((status, error) {
            if (error != null && kDebugMode) {
              debugPrint('Realtime summit_checkins: $status ($error)');
            }
          });
        } catch (e) {
          if (kDebugMode) debugPrint('Realtime subscribe skipped: $e');
        }
      },
      onCancel: () async {
        final c = channel;
        channel = null;
        if (c != null) await _client.removeChannel(c);
      },
    );
    return controller.stream;
  }
}

/// Admin metrics: one admin-gated RPC (`summit_metrics.sql`).
class SupabaseMetricsRepository implements MetricsRepository {
  SupabaseMetricsRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<SummitMetrics> fetchSummitMetrics() async {
    final res = await _client.rpc('fetch_summit_metrics');
    return SummitMetrics.fromMap((res as Map).cast<String, dynamic>());
  }

  @override
  Future<List<PhotoPermission>> fetchPhotoPermissions() async {
    final res = await _client.rpc('fetch_photo_permissions');
    return [
      for (final r in res as List)
        PhotoPermission.fromMap((r as Map).cast<String, dynamic>()),
    ];
  }
}

/// Bug reports and feedback: screenshots in the private
/// `bug_report_screenshots` bucket, then `submit_bug_report`, then the
/// `bug-report-email` Edge Function.
class SupabaseBugReportsRepository implements BugReportsRepository {
  SupabaseBugReportsRepository(this._client);

  final SupabaseClient _client;
  static const _bucket = 'bug_report_screenshots';

  @override
  Future<ReportSubmitResult> submit(BugReportInput input) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw StateError('not_signed_in');
    final id = newUuid();
    final store = _client.storage.from(_bucket);
    final paths = <String>[];
    final shots = input.screenshots.take(maxReportScreenshots).toList();
    for (var i = 0; i < shots.length; i++) {
      final shot = shots[i];
      final ext = reportScreenshotTypes[shot.mimeType] ?? 'png';
      final path = '$userId/$id/${i + 1}.$ext';
      try {
        await store.uploadBinary(path, shot.bytes,
            fileOptions: FileOptions(contentType: shot.mimeType));
      } catch (_) {
        throw StateError("Couldn't upload ${shot.name}.");
      }
      paths.add(path);
    }

    final Object? rows;
    try {
      rows = await _client.rpc('submit_bug_report', params: {
        'p_id': id,
        'p_kind': input.kind.name,
        'p_name': input.name.trim(),
        'p_description': input.description.trim(),
        'p_screenshots': paths,
        'p_client': input.client,
        'p_email_copy': input.emailCopy,
      });
    } catch (_) {
      if (paths.isNotEmpty) {
        try {
          await store.remove(paths);
        } catch (_) {}
      }
      rethrow;
    }
    final row = rows is List && rows.isNotEmpty ? rows.first : rows;
    final ticketNo = ((row as Map?)?['ticket_no'] as num?)?.toInt() ?? 0;

    bool? emailed;
    try {
      final res = await _client.functions
          .invoke('bug-report-email', body: {'report_id': id});
      if (input.emailCopy) {
        emailed = (res.data as Map?)?['sent_copy'] == true;
      }
    } catch (_) {
      emailed = input.emailCopy ? false : null;
    }
    return ReportSubmitResult(ticketNo: ticketNo, emailed: emailed);
  }

  @override
  Future<int> reportContent({
    required ReportTarget target,
    required ContentReportReason reason,
    String details = '',
    String? personId,
  }) async {
    if (_client.auth.currentUser == null) throw StateError('not_signed_in');
    final id = newUuid();
    final rows = await _client.rpc('submit_content_report', params: {
      'p_id': id,
      'p_target': target.kind,
      'p_target_id': target.id,
      'p_reason': reason.code,
      'p_details': details.trim(),
      'p_person': personId,
      'p_app': defaultTargetPlatform.name,
    });
    final row = rows is List && rows.isNotEmpty ? rows.first : rows;
    try {
      await _client.functions
          .invoke('bug-report-email', body: {'report_id': id});
    } catch (_) {
      // Saved either way.
    }
    return ((row as Map?)?['ticket_no'] as num?)?.toInt() ?? 0;
  }

  @override
  Future<List<BugReport>> fetchAll() async {
    final rows = await _client
        .from('bug_reports')
        .select()
        .order('created_at', ascending: false)
        .limit(500);
    return [for (final r in rows) BugReport.fromMap(r)];
  }

  @override
  Future<void> setResolved(String id, bool resolved) async {
    await _client.rpc('set_bug_report_status',
        params: {'p_id': id, 'p_status': resolved ? 'resolved' : 'open'});
  }

  @override
  Future<List<String>> screenshotUrls(List<String> paths) async {
    if (paths.isEmpty) return const [];
    try {
      final signed = await _client.storage
          .from(_bucket)
          .createSignedUrlsResult(paths, 3600);
      return [
        for (final s in signed)
          if (s is SignedUrlSuccess) s.signedUrl,
      ];
    } catch (_) {
      return const [];
    }
  }
}

class SupabaseDeviceTokensRepository implements DeviceTokensRepository {
  SupabaseDeviceTokensRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> register(String token, String platform) async {
    if (_client.auth.currentUser == null) return;
    try {
      await _client.rpc('register_device_token',
          params: {'p_token': token, 'p_platform': platform});
    } catch (e) {
      if (kDebugMode) debugPrint('register_device_token failed: $e');
    }
  }

  @override
  Future<void> unregister(String token) async {
    if (_client.auth.currentUser == null) return;
    try {
      await _client.rpc('unregister_device_token', params: {'p_token': token});
    } catch (e) {
      if (kDebugMode) debugPrint('unregister_device_token failed: $e');
    }
  }
}

/// Notifications to everyone, through the `broadcast` Edge Function.
class SupabaseBroadcastsRepository implements BroadcastsRepository {
  SupabaseBroadcastsRepository(this._client);

  final SupabaseClient _client;

  Future<Map<String, dynamic>> _call(Map<String, dynamic> body) async {
    final test = body['mode'] == 'test';
    final Object? data;
    try {
      data = (await _client.functions.invoke('broadcast', body: body)).data;
    } on FunctionException catch (e) {
      final details = e.details;
      throw BroadcastException.fromCode(
        details is Map ? details['error'] as String? : null,
        test: test,
      );
    } catch (_) {
      throw BroadcastException.fromCode(null, test: test);
    }
    if (data is! Map) throw BroadcastException.fromCode(null, test: test);
    return data.cast<String, dynamic>();
  }

  BroadcastRecord _record(Map<String, dynamic> res) => BroadcastRecord.fromMap(
    (res['broadcast'] as Map).cast<String, dynamic>(),
  );

  @override
  Future<BroadcastStatus> fetchStatus() async {
    final res = await _call({'mode': 'status'});
    return BroadcastStatus(
      emailCount: (res['email_count'] as num).toInt(),
      pushEnabled: res['push_enabled'] == true,
      pushCount: (res['push_count'] as num).toInt(),
      bellCount: (res['bell_count'] as num).toInt(),
      history: [
        for (final r in res['history'] as List)
          BroadcastRecord.fromMap((r as Map).cast<String, dynamic>()),
      ],
    );
  }

  @override
  Future<String> sendTest(BroadcastDraft draft) async {
    final res = await _call({
      'mode': 'test',
      'subject': draft.subject,
      'html': draft.html,
    });
    return res['sent_to'] as String;
  }

  @override
  Future<BroadcastRecord> send(String id, BroadcastDraft draft) async =>
      _record(await _call({'mode': 'send', 'id': id, ...draft.toMap()}));

  @override
  Future<BroadcastRecord> finish(String id) async =>
      _record(await _call({'mode': 'finish', 'id': id}));
}
