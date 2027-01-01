import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_backend.dart';
import 'package:emerald_summit/backend/sample/sample_people_repository.dart';
import 'package:emerald_summit/backend/sample/sample_repositories.dart';
import 'package:emerald_summit/backend/sample/sample_store.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/backend/supabase/supabase_auth_service.dart';
import 'package:emerald_summit/models/archie_questions.dart';
import 'package:emerald_summit/models/schools.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/archie_onboarding_screen.dart';
import 'package:emerald_summit/screens/auth/code_of_conduct_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/school_picker.dart';

/// Signed in with Google: the provider sent a name.
class _GoogleAuth extends SampleAuthService {
  String email = 'maya@example.com';

  @override
  AuthUser? get currentUser =>
      AuthUser(id: 'u1', email: email, name: 'Maya Chen');
}

/// [_GoogleAuth] that can connect LinkedIn for its photo.
class _LinkedInAuth extends _GoogleAuth implements LinkedInPhoto {
  final events = StreamController<void>.broadcast();
  int opened = 0;
  int fetched = 0;

  @override
  Stream<void> get authStateChanges => events.stream;
  @override
  bool supportsLinkedIn = true;
  @override
  bool hasLinkedIn = false;
  @override
  bool hasLinkedInPhoto = true;
  @override
  Future<void> connectLinkedIn() async => opened++;
  @override
  Future<Uint8List> fetchLinkedInPhoto() async {
    fetched++;
    return base64Decode(
      'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
    );
  }
}

/// Photo storage that keeps nothing.
class _Photos extends SamplePeopleRepository {
  @override
  Future<String> uploadPhoto(
    String bucket,
    String folder,
    Uint8List bytes,
  ) async => 'https://example.com/$bucket/$folder/photo.jpg';
}

/// The volunteer and organizer lists: the roles this email is on.
class _Listed implements AllowlistRepository {
  _Listed(this.roles);
  final Set<SummitRole> roles;

  @override
  Future<bool> isEligible(SummitRole role) async => roles.contains(role);
}

/// The shared `archie_questions` table, answering with [rows].
class _Questions extends SampleSummitRepository {
  _Questions(Map<String, String> rows) : this.later(Future.value(rows));
  _Questions.later(this.rows) : super(SampleStore());

  final Future<Map<String, String>> rows;

  @override
  Future<Map<String, String>> fetchArchieQuestions() => rows;
}

/// Archie's picture never stops moving, so wait a fixed time for the step
/// change and the typed-out question instead of pumpAndSettle.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  test('the table starts with the same words the app has built in', () {
    final sql = File('supabase/archie_questions.sql').readAsStringSync();
    final rows = {
      for (final m in RegExp(
        r"^  \('(\w+)',\s+\d+, '(?:[^']|'')*',\s+'((?:[^']|'')*)'\)",
        multiLine: true,
      ).allMatches(sql))
        m[1]!: m[2]!.replaceAll("''", "'"),
    };
    expect(rows, {
      for (final id in ArchieQuestions.ids) id: ArchieQuestions.builtIn[id],
    });
  });

  group('name from the sign-in provider', () {
    final read = SupabaseAuthService.nameFromMetadata;

    test('Google full_name', () {
      expect(read({'full_name': 'Maya Chen', 'name': 'M'}), 'Maya Chen');
    });
    test('LinkedIn name, or given and family name', () {
      expect(read({'name': 'Dana Ruiz'}), 'Dana Ruiz');
      expect(read({'given_name': 'Dana', 'family_name': 'Ruiz'}), 'Dana Ruiz');
    });
    test('a LinkedIn photo, only over https', () {
      final photo = SupabaseAuthService.linkedInPhotoUrl;
      expect(photo({'picture': 'https://media.licdn.com/a'})?.path, '/a');
      expect(photo({'avatar_url': 'https://media.licdn.com/b'})?.path, '/b');
      expect(photo({'picture': 'http://media.licdn.com/a'}), isNull);
      expect(photo({'picture': ''}), isNull);
      expect(photo(null), isNull);
    });
    test('a LinkedIn already on another account says so', () {
      final said = SupabaseAuthService.linkedInFailure;
      expect(
        said(Exception('Identity is already linked to another user')).message,
        contains('already used by another Summit account'),
      );
      expect(said(Exception('x')).message, contains("Couldn't connect"));
    });
    test('none after an emailed code', () {
      expect(read(null), isNull);
      expect(read({'email': 'a@b.c'}), isNull);
      expect(read({'full_name': '  '}), isNull);
    });
    test('a Google or LinkedIn sign-in connected to an email account', () {
      final name = SupabaseAuthService.signInName;
      expect(
        name(
          {'email': 'a@b.c'},
          [
            {'email': 'a@b.c'},
            {'full_name': 'Maya Chen'},
          ],
        ),
        'Maya Chen',
      );
      expect(
        name(
          {'name': 'Dana Ruiz'},
          [
            {'name': 'D'},
          ],
        ),
        'Dana Ruiz',
      );
      expect(name(null, null), isNull);
      expect(name({'email': 'a@b.c'}, [null]), isNull);
    });
  });

  group('Archie sign-up', () {
    setUp(() async {
      await getIt.reset();
      SampleBackend.register(getIt);
      getIt
        ..unregister<AuthService>()
        ..registerSingleton<AuthService>(_GoogleAuth());
      appState.profile = UserProfile(id: 'u1', email: 'maya@example.com');
    });

    Future<void> pump(
      WidgetTester tester, {
      Size phone = const Size(402, 874),
    }) async {
      tester.view.physicalSize = phone * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: EmeraldTheme.light(),
          home: const ArchieOnboardingScreen(),
        ),
      );
      await settle(tester);
    }

    void lists(Set<SummitRole> roles) => getIt
      ..unregister<AllowlistRepository>()
      ..registerSingleton<AllowlistRepository>(_Listed(roles));

    Finder says(String words) => find.textContaining(words, findRichText: true);

    Future<void> next(WidgetTester tester) async {
      await tester.tap(find.text('Continue'));
      await settle(tester);
    }

    /// Answers the first question.
    Future<void> pick(WidgetTester tester, SummitRole role) async {
      final card = find.text(role.label);
      await tester.ensureVisible(card);
      await tester.pump();
      await tester.tap(card);
      await settle(tester);
      await next(tester);
    }

    testWidgets('the first question is how they are joining, with nothing '
        'ticked', (tester) async {
      await pump(tester);
      expect(says('How are you joining the Summit?'), findsOneWidget);
      expect(find.text('Organizer'), findsNothing);
      // Continue waits for a pick.
      await next(tester);
      expect(says('How are you joining the Summit?'), findsOneWidget);
      await pick(tester, SummitRole.expert);
      expect(
        says('Thank you for choosing to serve as an expert'),
        findsOneWidget,
      );
      // Back changes it.
      await tester.tap(find.byTooltip('Back'));
      await settle(tester);
      await pick(tester, SummitRole.participant);
      expect(says("Let's get your experience for the Emerald"), findsOneWidget);
    });

    testWidgets('Switch role goes to the role question, and the same role '
        'goes back to where they were', (tester) async {
      await pump(tester);
      expect(find.text('Switch role'), findsNothing);
      await pick(tester, SummitRole.participant);
      expect(find.text('Signing up as a participant'), findsOneWidget);
      await next(tester);
      expect(says('Which school do you go to?'), findsOneWidget);

      await tester.tap(find.text('Switch role'));
      await settle(tester);
      expect(says('How are you joining the Summit?'), findsOneWidget);
      await next(tester);
      expect(says('Which school do you go to?'), findsOneWidget);

      // Another role starts its own questions.
      await tester.tap(find.text('Switch role'));
      await settle(tester);
      await pick(tester, SummitRole.expert);
      expect(find.text('Signing up as an expert'), findsOneWidget);
      expect(
        says('Thank you for choosing to serve as an expert'),
        findsOneWidget,
      );
    });

    testWidgets('a role picked on the website is ticked; Organizer shows only '
        'to someone on the list', (tester) async {
      lists({SummitRole.admin});
      appState.profile!.role = SummitRole.expert;
      await pump(tester);
      expect(find.text('Organizer'), findsOneWidget);
      await next(tester);
      expect(
        says('Thank you for choosing to serve as an expert'),
        findsOneWidget,
      );
    });

    testWidgets('a volunteer who is not on the list is told why and stays', (
      tester,
    ) async {
      lists({});
      // An iPhone SE: the message has to fit above Continue.
      await pump(tester, phone: const Size(320, 568));
      await pick(tester, SummitRole.volunteer);
      expect(
        find.textContaining('Your email is not on the list'),
        findsOneWidget,
      );
      expect(says('What is your full name?'), findsNothing);
      // Apple's Hide My Email can't be on any list, so say that instead.
      (authService as _GoogleAuth).email = 'x7@privaterelay.appleid.com';
      await next(tester);
      expect(find.textContaining('Apple is hiding your email'), findsOneWidget);
      lists({SummitRole.volunteer});
      await next(tester);
      expect(says('What is your full name?'), findsOneWidget);
    });

    group('LinkedIn photo', () {
      late _LinkedInAuth auth;
      late UserProfile me;

      Future<void> toHeadshot(WidgetTester tester) async {
        // Every answer already there, so Continue gets to the last question.
        appState.profile = me;
        await pump(tester);
        for (var i = 0; i < 12; i++) {
          if (find.text('Skip for now').evaluate().isNotEmpty) return;
          await next(tester);
        }
        fail('never reached the headshot');
      }

      setUp(() {
        auth = _LinkedInAuth();
        getIt
          ..unregister<AuthService>()
          ..registerSingleton<AuthService>(auth)
          ..unregister<PeopleRepository>()
          ..registerSingleton<PeopleRepository>(_Photos());
        me = UserProfile(
          id: 'u1',
          email: 'maya@example.com',
          role: SummitRole.expert,
          details: {
            'title': 'Engineer',
            'company': 'Acme',
            'expertise': 'Robotics',
            'bio': 'I build robots.',
          },
        );
      });

      testWidgets('connects LinkedIn, then copies its photo', (tester) async {
        await toHeadshot(tester);
        await tester.tap(find.text('Use my LinkedIn photo'));
        await settle(tester);
        expect(auth.opened, 1);
        // Something else on the stream (a token refresh) is not an answer.
        auth.events.add(null);
        await settle(tester);
        expect(auth.fetched, 0);
        auth.hasLinkedIn = true;
        auth.events.add(null);
        await settle(tester);
        expect(auth.fetched, 1);
        expect(find.text('Change photo'), findsOneWidget);
        // Connected now, so the next tap doesn't leave the app.
        await tester.tap(find.text('Use my LinkedIn photo'));
        await settle(tester);
        expect((auth.opened, auth.fetched), (1, 2));
        await next(tester);
        expect(
          appState.profile!.details['photo_url'],
          'https://example.com/expert_photos/u1/photo.jpg',
        );
      });

      testWidgets('says why when it does not work', (tester) async {
        await toHeadshot(tester);
        // Not connecting: a dropped connection is not about LinkedIn.
        auth.events.addError(const AuthFailure('Used by another account.'));
        await settle(tester);
        expect(find.text('Used by another account.'), findsNothing);
        await tester.tap(find.text('Use my LinkedIn photo'));
        await settle(tester);
        auth.events.addError(const AuthFailure('Used by another account.'));
        await settle(tester);
        expect(find.text('Used by another account.'), findsOneWidget);
        auth
          ..hasLinkedIn = true
          ..hasLinkedInPhoto = false;
        await tester.tap(find.text('Use my LinkedIn photo'));
        await settle(tester);
        expect(find.textContaining('has no photo to use'), findsOneWidget);
        expect(find.text('Used by another account.'), findsNothing);
      });

      testWidgets('is not offered when it is not set up', (tester) async {
        auth.supportsLinkedIn = false;
        await toHeadshot(tester);
        expect(find.text('Choose a photo'), findsOneWidget);
        expect(find.text('Use my LinkedIn photo'), findsNothing);
      });
    });

    testWidgets('fills in the name and greets by first name next', (
      tester,
    ) async {
      await pump(tester);
      await pick(tester, SummitRole.participant);
      expect(
        find.textContaining(
          "Let's get your experience for the Emerald "
          "Summit '27 started. What is your full name?",
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(TextField, 'Maya Chen'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(
        find.textContaining(
          'Hi Maya! Which school do you go to?',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('asks in the words of the shared table, and in the built-in '
        'ones for a blank or missing row', (tester) async {
      getIt
        ..unregister<SummitRepository>()
        ..registerSingleton<SummitRepository>(
          _Questions({
            'name_expert': 'Welcome, expert. Your full name?',
            'greeting': 'Hello {name},',
            'title': '  what do you do for work?  ',
            'company': ' ',
          }),
        );
      await pump(tester);
      await pick(tester, SummitRole.expert);
      expect(says('Welcome, expert. Your full name?'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(says('Hello Maya, what do you do for work?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Engineer');
      await tester.tap(find.text('Continue'));
      await settle(tester);
      expect(says('Where do you work?'), findsOneWidget);
    });

    testWidgets('asks in the built-in words when the table fails or is slow', (
      tester,
    ) async {
      for (final rows in [
        Future<Map<String, String>>.delayed(
          const Duration(milliseconds: 1),
          () => throw Exception('offline'),
        )..ignore(),
        Completer<Map<String, String>>().future,
      ]) {
        getIt
          ..unregister<SummitRepository>()
          ..registerSingleton<SummitRepository>(_Questions.later(rows));
        await tester.pumpWidget(const SizedBox());
        await pump(tester);
        await tester.pump(const Duration(seconds: 1));
        await settle(tester);
        expect(
          find.textContaining(
            'How are you joining the Summit?',
            findRichText: true,
          ),
          findsOneWidget,
        );
      }
    });

    for (final role in SummitRole.values) {
      testWidgets('the name is filled in for a new ${role.name}, and the '
          'agreement step does not ask for it again', (tester) async {
        lists({role});
        // Tall enough for the whole agreement step, whose list is lazy.
        await pump(tester, phone: const Size(402, 2000));
        await pick(tester, role);
        expect(find.widgetWithText(TextField, 'Maya Chen'), findsOneWidget);
        // Experts are thanked for signing up; everyone else gets the usual hello.
        expect(
          find.textContaining(
            role == SummitRole.expert
                ? 'Hi there. Thank you for choosing to serve as an expert for '
                      "the Emerald Summit '27. Let's get your experience "
                      'started. What is your full name?'
                : "Hi there! Let's get your experience for the Emerald Summit "
                      "'27 started. What is your full name?",
            findRichText: true,
          ),
          findsOneWidget,
        );

        appState.profile = UserProfile(
          id: 'u1',
          email: 'maya@example.com',
          fullName: 'Maya Chen',
          role: role,
          onboarded: true,
          tracksCodeOfConduct: true,
        );
        await tester.pumpWidget(const MaterialApp(home: CodeOfConductScreen()));
        await tester.pump();
        expect(find.text('Agree and continue'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      });
    }
  });

  testWidgets('the school list starts with Emerald High School', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SchoolPicker(
            field: SummitRole.participant.onboardingFields.firstWhere(
              (f) => f.key == 'school',
            ),
            controller: TextEditingController(),
          ),
        ),
      ),
    );
    final menu = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>),
    );
    final first = menu.items!.first.value;
    expect(first, hostSchool);
  });
}
