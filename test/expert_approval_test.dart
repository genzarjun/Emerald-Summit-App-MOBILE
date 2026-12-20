import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_people_repository.dart';
import 'package:emerald_summit/backend/sample/sample_repositories.dart';
import 'package:emerald_summit/backend/sample/sample_store.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/expert_approvals_screen.dart';
import 'package:emerald_summit/screens/session_detail_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/expert_card.dart';

UserProfile _profile(SummitRole role, String? status) => UserProfile.fromMap({
  'id': 'u1',
  'email': 'expert@example.com',
  'full_name': 'Dana Expert',
  'role': role.id,
  'onboarded': true,
  'expert_status': status,
});

void main() {
  tearDown(() => appState.profile = null);

  group('expert status', () {
    test('is read from the profile row', () {
      expect(
        _profile(SummitRole.expert, 'pending').expertStatus,
        ExpertStatus.pending,
      );
      expect(
        _profile(SummitRole.expert, 'approved').expertStatus,
        ExpertStatus.approved,
      );
      expect(
        _profile(SummitRole.participant, 'declined').expertStatus,
        ExpertStatus.declined,
      );
      expect(_profile(SummitRole.participant, null).expertStatus, isNull);
    });

    test('only an approved expert gets past the waiting screen', () {
      appState.profile = _profile(SummitRole.expert, 'pending');
      expect(appState.needsExpertApproval, isTrue);
      // No status yet (e.g. the database change hasn't run) still waits.
      appState.profile = _profile(SummitRole.expert, null);
      expect(appState.needsExpertApproval, isTrue);
      appState.profile = _profile(SummitRole.expert, 'approved');
      expect(appState.needsExpertApproval, isFalse);
      appState.profile = _profile(SummitRole.participant, null);
      expect(appState.needsExpertApproval, isFalse);
    });

    test('a declined account is a participant with a note to show', () {
      appState.profile = _profile(SummitRole.participant, 'declined');
      expect(appState.needsExpertApproval, isFalse);
      expect(appState.expertRequestDeclined, isTrue);
    });

    test('the server refusal reads as a plain message', () {
      expect(
        projectProblemMessage('expert_not_approved'),
        'Only approved expert accounts can serve as an expert.',
      );
    });

    test(
      'the sample backend refuses experts the server would refuse',
      () async {
        final store = SampleStore();
        final repo = SampleScheduleRepository(store);
        for (final profile in [
          _profile(SummitRole.expert, 'pending'),
          _profile(SummitRole.expert, null),
          _profile(SummitRole.participant, 'declined'),
        ]) {
          store.profile = profile;
          final result = await repo.toggle(
            's1',
            type: ParticipationType.expert,
          );
          expect(result.outcome, RegistrationOutcome.invalidProject);
          expect(result.message, projectProblemMessage('expert_not_approved'));
          expect(await repo.fetchMyRegistrations(), isEmpty);
        }

        store.profile = _profile(SummitRole.expert, 'approved');
        final ok = await repo.toggle('s1', type: ParticipationType.expert);
        expect(ok.outcome, RegistrationOutcome.added);
      },
    );
  });

  group('expert verification screen', () {
    late _FakePeople people;

    setUp(() async {
      await getIt.reset();
      await configureBackend();
      people = _FakePeople(
        rows: [
          _row('a', 'Ana Rivera', expertise: 'Robotics'),
          _row('b', 'Ben Cho', verified: true),
        ],
      );
      getIt
        ..unregister<PeopleRepository>()
        ..registerSingleton<PeopleRepository>(people);
    });

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: EmeraldTheme.light(),
          home: const ExpertApprovalsScreen(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('splits experts into not verified and verified', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Not verified (1)'), findsOneWidget);
      expect(find.text('Verified (1)'), findsOneWidget);
      expect(find.text('Ana Rivera'), findsOneWidget);
      expect(find.text('Ben Cho'), findsNothing);
      await tester.tap(find.text('Verified (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Ben Cho'), findsOneWidget);
    });

    testWidgets('verify asks first, then moves them over', (tester) async {
      await pump(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Verify'));
      await tester.pumpAndSettle();
      expect(find.text('Verify Ana Rivera?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Verify').last);
      await tester.pumpAndSettle();
      expect(people.verified, ['a']);
      expect(find.text('Ana Rivera is verified.'), findsOneWidget);
      expect(find.text('Not verified (0)'), findsOneWidget);
    });

    testWidgets('says so when everyone is verified', (tester) async {
      people.rows.removeAt(0);
      await pump(tester);
      expect(
        find.text('Every expert who submitted BeAMentor is verified.'),
        findsOneWidget,
      );
    });
  });

  group('track page experts', () {
    late SampleStore store;

    setUp(() async {
      await getIt.reset();
      await configureBackend();
      store = SampleStore();
      getIt
        ..unregister<CatalogRepository>()
        ..registerSingleton<CatalogRepository>(SampleCatalogRepository(store));
      await appState.loadCatalog();
    });

    Future<void> pump(WidgetTester tester, List<String> experts) async {
      tester.view.physicalSize = const Size(375 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final session = store.allSessions.first;
      getIt
        ..unregister<PeopleRepository>()
        ..registerSingleton<PeopleRepository>(
          _FakePeople(
            sessionExperts: {
              session.id: [
                for (final n in experts) PublicExpert(id: n, name: n),
              ],
            },
          ),
        );
      // The track page's motif animates forever; turn motion off so
      // pumpAndSettle can settle.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: EmeraldTheme.light(),
          home: SessionDetailScreen(session: session),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('has no Experts section until an expert serves', (
      tester,
    ) async {
      await pump(tester, const []);
      expect(find.byType(ExpertCard), findsNothing);
    });

    testWidgets('shows a card for each verified expert', (tester) async {
      await pump(tester, const ['Ana Rivera', 'Ben Cho']);
      expect(find.text('Experts', skipOffstage: false), findsWidgets);
      expect(find.byType(ExpertCard, skipOffstage: false), findsNWidgets(2));
      expect(find.text('Ana Rivera', skipOffstage: false), findsOneWidget);
    });
  });
}

ExpertDashboardRow _row(
  String id,
  String name, {
  String? expertise,
  bool verified = false,
}) => ExpertDashboardRow(
  userId: id,
  fullName: name,
  email: '$id@example.com',
  details: {'expertise': ?expertise},
  beamentorSubmittedAt: DateTime(2026, 12, 1),
  verifiedAt: verified ? DateTime(2026, 12, 2) : null,
);

class _FakePeople extends SamplePeopleRepository {
  _FakePeople({List<ExpertDashboardRow>? rows, this.sessionExperts = const {}})
    : rows = rows ?? [];

  final List<ExpertDashboardRow> rows;
  final Map<String, List<PublicExpert>> sessionExperts;
  final List<String> verified = [];

  @override
  Future<List<ExpertDashboardRow>> expertDashboard() async => [...rows];

  @override
  Future<bool> verifyExpert(String userId) async {
    verified.add(userId);
    final i = rows.indexWhere((r) => r.userId == userId);
    final r = rows[i];
    rows[i] = ExpertDashboardRow(
      userId: r.userId,
      fullName: r.fullName,
      email: r.email,
      details: r.details,
      beamentorSubmittedAt: r.beamentorSubmittedAt,
      verifiedAt: DateTime(2026, 12, 3),
    );
    return true;
  }

  @override
  Future<List<PublicExpert>> sessionExpertProfiles(String sessionId) async =>
      sessionExperts[sessionId] ?? const [];
}
