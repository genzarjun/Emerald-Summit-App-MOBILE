import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/archie_onboarding_screen.dart';
import 'package:emerald_summit/screens/edit_profile_screen.dart';
import 'package:emerald_summit/theme.dart';

List<String> keys(SummitRole role, String? grade) => [
  for (final f in askedFields(role.onboardingFields, grade)) f.key,
];

void main() {
  test('only an 8th grade participant is asked, right after the grade', () {
    expect(keys(SummitRole.participant, '8'), [
      'school',
      'grade',
      'parent_name',
      'parent_phone',
      'parent_email',
      'phone',
    ]);
    for (final grade in [null, '', '9', '12']) {
      expect(keys(SummitRole.participant, grade), ['school', 'grade', 'phone']);
    }
    for (final role in SummitRole.values) {
      if (role == SummitRole.participant) continue;
      expect(keys(role, '8').join(), isNot(contains('parent')));
    }
    expect(parentFields.every((f) => f.required), isTrue);
  });

  test('a number needs 10 digits and an email needs to look like one', () {
    final [name, phone, email] = parentFields;
    expect(name.parentProblem('Ana'), isNull);
    expect(phone.parentProblem('925555'), contains('10-digit'));
    expect(phone.parentProblem('9255550100'), isNull);
    expect(email.parentProblem('ana@'), contains('email address'));
    expect(email.parentProblem(' ana@example.com '), isNull);
  });

  test('bug reports leave the parent details out', () {
    final sql = File('supabase/eighth_grade_parents.sql').readAsStringSync();
    for (final f in parentFields) {
      expect(sql.split('create or replace').last, contains("'${f.key}'"));
    }
  });

  group('screens', () {
    setUp(() async {
      await getIt.reset();
      await configureBackend();
      appState.pendingSignUpRole = SummitRole.participant;
    });
    tearDown(() {
      appState
        ..profile = null
        ..pendingSignUpRole = null;
    });

    Future<void> show(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(375 * 3, 1600 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: EmeraldTheme.light(), home: home),
      );
    }

    testWidgets('sign-up asks and saves a parent for an 8th grader', (
      tester,
    ) async {
      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      appState.profile = UserProfile(
        id: 'u1',
        email: 'maya@example.com',
        fullName: 'Maya Chen',
        details: {'school': 'Emerald High School', 'grade': '8'},
      );
      await show(tester, const ArchieOnboardingScreen());
      await settle();
      Future<void> next([String? answer]) async {
        if (answer != null) {
          await tester.enterText(find.byType(TextField).last, answer);
        }
        await tester.tap(find.text('Continue'));
        await settle();
      }

      await next();
      await next();
      await next();
      expect(
        find.textContaining("Since you're in 8th grade", findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Skip'), findsNothing);
      await next('Ana Chen');
      await next('925');
      expect(find.textContaining('10-digit'), findsOneWidget);
      await next('9255550100');
      await next('ana@example.com');
      await tester.tap(find.text('Skip'));
      await settle();
      expect(appState.profile!.details, {
        'school': 'Emerald High School',
        'grade': '8',
        'parent_name': 'Ana Chen',
        'parent_phone': '9255550100',
        'parent_email': 'ana@example.com',
      });
    });

    testWidgets('Edit profile adds the questions for 8th and clears them after', (
      tester,
    ) async {
      appState.profile = UserProfile(
        id: 'u1',
        email: 'maya@example.com',
        fullName: 'Maya Chen',
        onboarded: true,
        details: {
          'school': 'Emerald High School',
          'grade': '8',
          'parent_name': 'Ana Chen',
          'parent_phone': '9255550100',
          'parent_email': 'ana@example.com',
        },
      );
      await show(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const EditProfileScreen(),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Ana Chen'), findsOneWidget);
      await tester.tap(find.text('8th grade'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('9th grade').last);
      await tester.pumpAndSettle();
      expect(find.text('Ana Chen'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(appState.profile!.details, {
        'school': 'Emerald High School',
        'grade': '9',
      });
    });
  });
}
