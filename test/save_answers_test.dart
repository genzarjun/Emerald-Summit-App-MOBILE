import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/onboarding_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The backend's copy of one profile, which the website changes too.
class _Profiles implements ProfileRepository {
  _Profiles(this.saved);
  UserProfile? saved;
  bool offline = false;

  @override
  Future<UserProfile?> fetchMine() async {
    if (offline) throw Exception('offline');
    return saved;
  }

  @override
  Future<void> save(UserProfile profile) async {
    if (offline) throw Exception('offline');
    saved = profile;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserProfile _profile(
  Map<String, dynamic> details, {
  SummitRole role = SummitRole.participant,
  bool onboarded = true,
}) => UserProfile(
  id: 'u1',
  email: 'maya@example.com',
  fullName: 'Maya Chen',
  role: role,
  onboarded: onboarded,
  details: {...details},
);

void main() {
  late _Profiles profiles;

  setUp(() async {
    await getIt.reset();
    await configureBackend();
    profiles = _Profiles(_profile({'school': 'Emerald High School'}));
    getIt
      ..unregister<ProfileRepository>()
      ..registerSingleton<ProfileRepository>(profiles);
    appState.profile = _profile({'school': 'Emerald High School'});
  });
  tearDown(() => appState.profile = null);

  test(
    'a save keeps what the website saved since this phone read it',
    () async {
      profiles.saved = _profile({
        'school': 'Emerald High School',
        'linkedin_visible': 'yes',
      }, role: SummitRole.expert);
      await appState.saveAnswers({'phone': '9255550123'});
      expect(appState.profile!.details, {
        'school': 'Emerald High School',
        'linkedin_visible': 'yes',
        'phone': '9255550123',
      });
      expect(appState.profile!.role, SummitRole.expert);
      expect(appState.profile!.fullName, 'Maya Chen');
    },
  );

  test('null takes an answer away', () async {
    await appState.saveAnswers({'school': null, 'grade': '11'});
    expect(appState.profile!.details, {'grade': '11'});
  });

  test('offline, nothing is saved over', () async {
    profiles.offline = true;
    await expectLater(appState.saveAnswers({'grade': '11'}), throwsException);
    expect(profiles.saved!.details, {'school': 'Emerald High School'});
  });

  test('a form changes only what it asks', () {
    final asked = SummitRole.participant.onboardingFields;
    final changes = answerChanges(asked, (key) => key == 'grade' ? ' 11 ' : '');
    expect(changes['grade'], '11');
    expect(changes['school'], isNull);
    expect(changes.containsKey('school'), isTrue);
    expect(changes.containsKey('bio'), isFalse);
    // Not in 8th grade any more: the parent's details go.
    for (final f in parentFields) {
      expect(changes.containsKey(f.key), isTrue);
      expect(changes[f.key], isNull);
    }
  });

  testWidgets('changing role keeps the answers the new role is not asked', (
    tester,
  ) async {
    profiles.saved = _profile({
      'school': 'Emerald High School',
      'grade': '11',
      'expertise': 'Robotics',
      'email_note': 'kept',
    });
    appState.profile = profiles.saved;
    tester.view.physicalSize = const Size(402 * 3, 1600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OnboardingScreen(
                    initialRole: SummitRole.parentSpectator,
                    startOnDetails: true,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save role'));
    await tester.pumpAndSettle();
    expect(profiles.saved!.role, SummitRole.parentSpectator);
    expect(profiles.saved!.details, {
      'school': 'Emerald High School',
      'grade': '11',
      'expertise': 'Robotics',
      'email_note': 'kept',
    });
    expect(find.text('You’re now a spectator.'), findsOneWidget);
  });

  testWidgets('switching to Expert asks for a headshot', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: EmeraldTheme.light(),
        home: const OnboardingScreen(
          initialRole: SummitRole.expert,
          startOnDetails: true,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Photo (optional)'), findsOneWidget);
    expect(find.text('Add a headshot'), findsOneWidget);
    expect(find.textContaining('apply on BeAMentor'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('another account on this phone starts clean', () async {
    appState.myAssignedSessionIds = {'s1'};
    appState.forgetOtherAccount('u1');
    expect(appState.profile, isNotNull);
    appState.forgetOtherAccount('u2');
    expect(appState.profile, isNull);
    expect(appState.myAssignedSessionIds, isEmpty);
  });
}
