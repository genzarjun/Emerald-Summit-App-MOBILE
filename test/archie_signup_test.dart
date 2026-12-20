import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/auth_service.dart';
import 'package:emerald_summit/backend/sample/sample_backend.dart';
import 'package:emerald_summit/backend/sample/sample_repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/backend/supabase/supabase_auth_service.dart';
import 'package:emerald_summit/models/schools.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/auth/archie_onboarding_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/school_picker.dart';

/// Signed in with Google: the provider sent a name.
class _GoogleAuth extends SampleAuthService {
  @override
  AuthUser? get currentUser =>
      const AuthUser(id: 'u1', email: 'maya@example.com', name: 'Maya Chen');
}

/// Archie's picture never stops moving, so wait a fixed time for the step
/// change and the typed-out question instead of pumpAndSettle.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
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
