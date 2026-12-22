import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/metrics.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/schools.dart';
import 'package:emerald_summit/models/user_profile.dart';

UserProfile _expert({DateTime? submitted, bool tracked = true}) =>
    UserProfile.fromMap({
      'id': 'u1',
      'email': 'dana@example.com',
      'full_name': 'Dana Expert',
      'role': 'expert',
      'onboarded': true,
      'expert_status': 'pending',
      if (tracked) 'beamentor_submitted_at': submitted?.toIso8601String(),
    });

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
  });
  tearDown(() => appState.profile = null);

  group('BeAMentor', () {
    test('an expert who has not ticked the box still needs to', () {
      expect(_expert().needsBeamentor, isTrue);
      expect(_expert(submitted: DateTime(2026, 12, 1)).needsBeamentor, isFalse);
      // A database without the BeAMentor columns never blocks anyone.
      expect(_expert(tracked: false).needsBeamentor, isFalse);
    });

    test('ticking the box moves on to picking tracks', () async {
      await profileRepository.save(_expert());
      appState.profile = await profileRepository.fetchMine();
      expect(appState.needsBeamentor, isTrue);
      await appState.markBeamentorSubmitted();
      expect(appState.needsBeamentor, isFalse);
      expect(appState.trackPickPending, isTrue);
      appState.finishTrackPick();
      expect(appState.trackPickPending, isFalse);
    });
  });

  test('a new account picks its tracks next; an edited one does not', () async {
    UserProfile maya(SummitRole role) => UserProfile(
      id: 'u1',
      email: 'maya@example.com',
      fullName: 'Maya Chen',
      role: role,
    );
    for (final role in SummitRole.values) {
      appState.profile = maya(role);
      await appState.completeOnboarding(maya(role));
      // An expert picks after BeAMentor.
      expect(appState.trackPickPending, role != SummitRole.expert);
      appState.finishTrackPick();
      await appState.updateProfileInfo(fullName: 'Maya C', details: {});
      expect(appState.trackPickPending, isFalse);
    }
  });

  test('school answers must name a school', () {
    for (final ok in ['Dublin High', 'dublin high school.', 'Ohlone College']) {
      expect(isRealSchoolName(ok), isTrue, reason: ok);
    }
    for (final bad in [
      null,
      42,
      '',
      '   ',
      '.',
      'ab',
      '12',
      'n/a',
      'N.A.',
      'None',
      'idk',
      'test',
      'No school',
      'nothing',
    ]) {
      expect(isRealSchoolName(bad), isFalse, reason: '$bad');
    }
  });

  test('participants and spectators need a real school', () {
    UserProfile p(SummitRole role, Map<String, dynamic> details) => UserProfile(
      id: 'u1',
      email: 'a@example.com',
      fullName: 'A B',
      role: role,
      onboarded: true,
      details: details,
    );
    appState.profile = p(SummitRole.participant, {'school': '.'});
    expect(appState.needsSchool, isTrue);
    appState.profile = p(SummitRole.parentSpectator, {});
    expect(appState.needsSchool, isTrue);
    appState.profile = p(SummitRole.parentSpectator, {'school': 'Dublin High'});
    expect(appState.needsSchool, isFalse);
    appState.profile = p(SummitRole.volunteer, {});
    expect(appState.needsSchool, isFalse);
  });

  test('sign in refuses an account that never finished sign-up', () async {
    await profileRepository.save(
      UserProfile(
        id: 'u1',
        email: 'half@example.com',
        fullName: '',
        role: SummitRole.expert,
      ),
    );
    appState.signInOnlyExisting = true;
    appState.pendingSignUpRole = SummitRole.expert;
    await appState.loadProfile();
    expect(appState.profile, isNull);
    expect(appState.refusedSignInEmail, 'half@example.com');
    expect(appState.refusedSignInRole, SummitRole.expert);
    expect(appState.signInOnlyExisting, isFalse);
  });

  group('edited announcements', () {
    Announcement a({DateTime? edited, String ago = '2h ago'}) => Announcement(
      id: '1',
      title: 'T',
      body: 'B',
      author: 'Sam',
      audience: 'Everyone',
      timeAgo: ago,
      editedAt: edited,
    );

    test('say edited after the time', () {
      expect(a().whenLabel, '2h ago');
      expect(a(edited: DateTime(2026, 12, 1)).whenLabel, '2h ago · edited');
      expect(a(edited: DateTime(2026, 12, 1), ago: '').whenLabel, 'edited');
      expect(
        Announcement.fromMap({
          'id': 1,
          'created_at': '2026-12-01T10:00:00Z',
          'edited_at': '2026-12-01T11:00:00Z',
        }).editedAt,
        isNotNull,
      );
    });

    test('only keep files from the poster\'s own folder', () {
      Announcement.storageRoot = 'https://p.supabase.co';
      addTearDown(() => Announcement.storageRoot = null);
      const base =
          'https://p.supabase.co/storage/v1/object/public/announcement_attachments';
      final post = Announcement.fromMap({
        'id': 1,
        'created_by': 'u1',
        'attachments': [
          {'url': '$base/u1/a.pdf', 'path': 'u1/a.pdf', 'name': 'a.pdf'},
          {'url': 'https://phish.example/x', 'path': 'u1/b.pdf', 'name': 'b'},
          {'url': '$base/u2/c.pdf', 'path': 'u2/c.pdf', 'name': 'c.pdf'},
        ],
      });
      expect([for (final f in post.attachments) f.name], ['a.pdf']);
    });
  });

  group('metrics people', () {
    test('experts carry their BeAMentor stage', () {
      MetricsPerson m(String role, Object? stage) => MetricsPerson.fromMap({
        'id': 'x',
        'role': role,
        'expert_stage': stage,
      });
      expect(m('expert', 'verified').expertStage, ExpertStage.verified);
      expect(m('expert', 'not_verified').expertStage, ExpertStage.notVerified);
      expect(m('expert', null).expertStage, ExpertStage.noBeamentor);
      expect(m('participant', 'verified').expertStage, isNull);
    });

    test('fall back to email, then a plain label, for the name', () {
      expect(
        MetricsPerson.fromMap({
          'id': 'x',
          'full_name': '  ',
          'email': 'e@x.com',
        }).displayName,
        'e@x.com',
      );
      expect(MetricsPerson.fromMap({'id': 'x'}).displayName, 'No name given');
      expect(
        SummitMetrics.fromMap({'test_accounts_excluded': 4.0})
            .testAccountsExcluded,
        4,
      );
    });
  });
}
