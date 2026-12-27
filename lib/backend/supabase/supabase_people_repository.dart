import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import '../../models/people.dart';
import '../repositories.dart';
import 'supabase_config.dart';

/// [PeopleRepository] on the shared Supabase project, calling the same RPCs
/// as the website.
class SupabasePeopleRepository implements PeopleRepository {
  SupabasePeopleRepository(this._client);

  final SupabaseClient _client;

  List<Map<String, dynamic>> _rows(Object? data) => [
    for (final r in (data as List? ?? const []))
      if (r is Map) r.cast<String, dynamic>(),
  ];

  @override
  String? get photoBase => SupabaseConfig.supabaseUrl;

  @override
  Future<List<PublicExpert>> publicExperts() async {
    final data = await _client.rpc('public_experts');
    return [
      for (final r in _rows(data))
        PublicExpert.fromMap(r, photoBase: photoBase),
    ];
  }

  @override
  Future<List<PublicExpert>> sessionExpertProfiles(String sessionId) async {
    final data = await _client.rpc(
      'session_expert_profiles',
      params: {'p_session_id': sessionId},
    );
    return [
      for (final r in _rows(data))
        PublicExpert.fromMap(r, photoBase: photoBase),
    ];
  }

  @override
  Future<List<TeamProfile>> publicTeam() async {
    final data = await _client.rpc('public_team_members');
    return [
      for (final r in _rows(data)) TeamProfile.fromMap(r, photoBase: photoBase),
    ];
  }

  @override
  Future<TeamProfile?> myTeamMember() async {
    try {
      final rows = _rows(await _client.rpc('my_team_member'));
      return rows.isEmpty
          ? null
          : TeamProfile.fromMap(rows.first, photoBase: photoBase);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> editMyTeamProfile(String bio, String? photoUrl) async {
    final res = await _client.rpc(
      'edit_my_team_profile',
      params: {
        'p_bio': bio,
        'p_photo_url': (photoUrl ?? '').isEmpty ? null : photoUrl,
      },
    );
    return res == 'ok';
  }

  @override
  Future<List<AdminTeamMember>> adminTeam() async {
    final data = await _client.rpc('admin_team_members');
    return [
      for (final r in _rows(data))
        AdminTeamMember.fromMap(r, photoBase: photoBase),
    ];
  }

  @override
  Future<String?> saveTeamMember(
    String? id, {
    required String name,
    required String role,
    required TeamSection section,
    required bool leadsSection,
    required String? photoUrl,
    required String bio,
  }) async {
    final res = await _client.rpc(
      'admin_save_team_member',
      params: {
        'p_id': id,
        'p_member': {
          'name': name,
          'role': role,
          'section': section.name,
          'leads_section': leadsSection,
          'photo_url': (photoUrl ?? '').isEmpty ? null : photoUrl,
          'bio': bio,
        },
      },
    );
    return res == 'not_found' ? null : '$res';
  }

  @override
  Future<void> deleteTeamMember(String id) async {
    await _client.rpc('admin_delete_team_member', params: {'p_id': id});
  }

  @override
  Future<String> uploadPhoto(
    String bucket,
    String folder,
    Uint8List bytes,
  ) async {
    final path = '$folder/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await _client.storage
        .from(bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return _client.storage.from(bucket).getPublicUrl(path);
  }

  @override
  Future<void> removeOtherPhotos(
    String bucket,
    String folder,
    String? keepUrl,
  ) async {
    try {
      final store = _client.storage.from(bucket);
      final files = await store.list(path: folder);
      final stale = [
        for (final f in files)
          if (keepUrl == null ||
              !keepUrl.endsWith('/$bucket/$folder/${f.name}'))
            '$folder/${f.name}',
      ];
      if (stale.isNotEmpty) await store.remove(stale);
    } catch (_) {
      // An old photo left behind does no harm.
    }
  }

  @override
  Future<void> deleteMyAccount({bool futurePrograms = false}) async {
    try {
      await _client.rpc(
        'delete_my_account',
        // Left out means no.
        params: futurePrograms ? {'p_future_programs': true} : null,
      );
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw const AccountDeleteException(
          "Deleting accounts isn't turned on yet. Contact the Summit team "
          'to delete your account.',
        );
      }
      throw const AccountDeleteException(
        "Couldn't delete your account. Nothing was changed. Try again, or "
        'contact the Summit team.',
      );
    }
  }

  @override
  Future<void> markBeamentorSubmitted() async {
    await _client.rpc('mark_beamentor_submitted');
  }

  @override
  Future<List<ExpertDashboardRow>> expertDashboard() async {
    final data = await _client.rpc('fetch_expert_dashboard');
    return [for (final r in _rows(data)) ?ExpertDashboardRow.fromMap(r)];
  }

  @override
  Future<bool> verifyExpert(String userId) async {
    final res = await _client.rpc(
      'review_expert',
      params: {'p_user_id': userId, 'p_approve': true},
    );
    return res != 'not_pending';
  }

  @override
  Future<bool> setBeamentorCleared(String userId, bool cleared) async {
    final res = await _client.rpc(
      'set_beamentor_cleared',
      params: {'p_user_id': userId, 'p_cleared': cleared},
    );
    return res == 'ok';
  }

  @override
  Future<bool> adminEditExpert(
    String userId,
    String fullName,
    Map<String, String> details,
  ) async {
    final res = await _client.rpc(
      'admin_edit_expert',
      params: {
        'p_user_id': userId,
        'p_full_name': fullName.trim(),
        'p_details': {for (final e in details.entries) e.key: e.value.trim()},
      },
    );
    return res == 'ok';
  }

  @override
  Future<Map<String, List<ExpertTrack>>> adminExpertTracks() async {
    final data = await _client.rpc('admin_expert_tracks');
    final out = <String, List<ExpertTrack>>{};
    for (final r in _rows(data)) {
      (out['${r['user_id']}'] ??= []).add(
        ExpertTrack(
          id: '${r['session_id']}',
          title: '${r['title'] ?? ''}',
          disciplineId: '${r['discipline_id'] ?? ''}',
        ),
      );
    }
    return out;
  }

  @override
  Future<ExpertTracksResult> adminSetExpertTracks(
    String userId,
    List<String> sessionIds,
  ) async {
    final res = await _client.rpc(
      'admin_set_expert_tracks',
      params: {'p_user_id': userId, 'p_session_ids': sessionIds},
    );
    final map = (res as Map?)?.cast<String, dynamic>() ?? const {};
    return ExpertTracksResult(
      ExpertTracksOutcome.parse(map['outcome']),
      map['title'] as String?,
    );
  }

  @override
  Future<void> updateDisciplineTagline(
    String disciplineId,
    String tagline,
  ) async {
    final rows = await _client
        .from('disciplines')
        .update({'tagline': tagline.trim()})
        .eq('id', disciplineId)
        .select('id');
    if ((rows as List).isEmpty) {
      throw StateError('Only organizers can change the description.');
    }
  }

  /// Metadata read straight from the server by [refreshAuthMetadata]. The
  /// signed-in session's copy only updates when its token refreshes.
  Map<String, dynamic>? _serverMetadata;
  String? _serverMetadataUser;

  @override
  Map<String, dynamic> get authMetadata {
    final user = _client.auth.currentUser;
    if (user == null) return const {};
    final fromServer = _serverMetadataUser == user.id ? _serverMetadata : null;
    // Banner flags only ever turn on, so a flag in either copy counts.
    return {...?fromServer, ...user.userMetadata ?? const {}};
  }

  @override
  Future<void> refreshAuthMetadata() async {
    final user = (await _client.auth.getUser()).user;
    if (user == null) return;
    _serverMetadata = user.userMetadata;
    _serverMetadataUser = user.id;
  }

  @override
  Future<void> setAuthFlag(String key, [Object value = true]) async {
    await _client.auth.updateUser(UserAttributes(data: {key: value}));
  }
}
