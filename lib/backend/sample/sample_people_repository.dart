import 'dart:typed_data';

import '../../models/people.dart';
import '../repositories.dart';
import '../service_locator.dart';

/// [PeopleRepository] for the in-memory sample backend: no experts or Team
/// yet, and the organizer tools do nothing.
class SamplePeopleRepository implements PeopleRepository {
  final Map<String, dynamic> _metadata = {};

  @override
  String? get photoBase => null;

  @override
  Future<List<PublicExpert>> publicExperts() async => const [];

  @override
  Future<List<PublicExpert>> sessionExpertProfiles(String sessionId) async =>
      const [];

  final _team = <TeamProfile>[];

  @override
  Future<List<TeamProfile>> publicTeam() async => List.of(_team);

  @override
  Future<List<AdminTeamMember>> adminTeam() async => [
    for (final t in _team) AdminTeamMember(profile: t),
  ];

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
    final i = id == null ? -1 : _team.indexWhere((t) => t.id == id);
    if (id != null && i < 0) return null;
    final saved = TeamProfile(
      id: id ?? 'member-${_team.length + 1}',
      name: name,
      role: role,
      section: section,
      leadsSection: leadsSection,
      photoUrl: photoUrl,
      bio: bio,
      affiliations: i < 0 ? const [] : _team[i].affiliations,
    );
    if (i < 0) {
      _team.add(saved);
    } else {
      _team[i] = saved;
    }
    return saved.id;
  }

  @override
  Future<void> deleteTeamMember(String id) async =>
      _team.removeWhere((t) => t.id == id);

  @override
  Future<TeamProfile?> myTeamMember() async => null;

  @override
  Future<bool> editMyTeamProfile(String bio, String? photoUrl) async => false;

  @override
  Future<String> uploadPhoto(
    String bucket,
    String folder,
    Uint8List bytes,
  ) async => throw UnsupportedError('Photos need the live backend.');

  @override
  Future<void> removeOtherPhotos(
    String bucket,
    String folder,
    String? keepUrl,
  ) async {}

  @override
  Future<void> deleteMyAccount({bool futurePrograms = false}) async =>
      throw const AccountDeleteException(
        "Deleting accounts isn't turned on yet. Contact the Summit team to "
        'delete your account.',
      );

  @override
  Future<void> markBeamentorSubmitted() async {
    // Stamp the sample profile, like the RPC does, so the gate moves on.
    final me = await profileRepository.fetchMine();
    me?.beamentorSubmittedAt ??= DateTime.now();
  }

  @override
  Future<List<ExpertDashboardRow>> expertDashboard() async => const [];

  @override
  Future<bool> verifyExpert(String userId) async => false;

  @override
  Future<bool> setBeamentorCleared(String userId, bool cleared) async => false;

  @override
  Future<bool> adminEditExpert(
    String userId,
    String fullName,
    Map<String, String> details,
  ) async => false;

  @override
  Future<Map<String, List<ExpertTrack>>> adminExpertTracks() async => const {};

  @override
  Future<ExpertTracksResult> adminSetExpertTracks(
    String userId,
    List<String> sessionIds,
  ) async => const ExpertTracksResult(ExpertTracksOutcome.error);

  @override
  Future<void> updateDisciplineTagline(
    String disciplineId,
    String tagline,
  ) async {}

  @override
  Map<String, dynamic> get authMetadata => _metadata;

  @override
  Future<void> setAuthFlag(String key, [Object value = true]) async =>
      _metadata[key] = value;

  @override
  Future<void> refreshAuthMetadata() async {}
}
