import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_backend.dart';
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
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'u1', email: 'maya@example.com', name: 'Maya Chen');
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
      expect(name({'name': 'Dana Ruiz'}, [{'name': 'D'}]), 'Dana Ruiz');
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
      appState.pendingSignUpRole = null;
      appState.profile = UserProfile(id: 'u1', email: 'maya@example.com');
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: EmeraldTheme.light(),
          home: const ArchieOnboardingScreen(),
        ),
      );
      await settle(tester);
    }

    testWidgets('fills in the name and greets by first name next', (
      tester,
    ) async {
      await pump(tester);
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
          'Hi Maya! How are you joining the Summit?',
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
      appState.pendingSignUpRole = SummitRole.expert;
      await pump(tester);
      Finder says(String words) =>
          find.textContaining(words, findRichText: true);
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
          find.textContaining('What is your full name?', findRichText: true),
          findsOneWidget,
        );
      }
    });

    for (final role in SummitRole.values) {
      testWidgets('the name is filled in for a new ${role.name}, and the '
          'agreement step does not ask for it again', (tester) async {
        // Tall enough for the whole agreement step, whose list is lazy.
        tester.view.physicalSize = const Size(402 * 3, 2000 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        appState.pendingSignUpRole = role;
        await pump(tester);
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
        await tester.pumpWidget(
          const MaterialApp(home: CodeOfConductScreen()),
        );
        await tester.pump();
        expect(find.text('Agree and continue'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
      });
    }

    testWidgets('a role picked before sign-in greets on its first question', (
      tester,
    ) async {
      appState.pendingSignUpRole = SummitRole.participant;
      await pump(tester);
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
