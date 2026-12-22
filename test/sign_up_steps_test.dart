import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/models/sign_up_steps.dart';
import 'package:emerald_summit/models/user_profile.dart';

/// The agreement screen's title, for someone with this profile.
String title(String role, {bool newAccount = true, bool beamentorDue = false}) {
  appState.profile = UserProfile.fromMap({
    'id': 'u1',
    'email': 'dana@example.com',
    'full_name': 'Dana Lee',
    'role': role,
    'onboarded': true,
    'details': {
      'school': 'Emerald High School',
      'grade': '11',
      'phone': '9255550100',
    },
    if (beamentorDue) 'beamentor_submitted_at': null,
  });
  appState.trackPickPending = newAccount && role != 'expert';
  return stepsLeftTitle(appState.stepsAfterAgreement);
}

void main() {
  tearDown(() {
    appState.profile = null;
    appState.trackPickPending = false;
  });

  test('a new account still has its tracks to pick', () {
    expect(title('participant'), 'Two steps left');
    expect(
      stepsAfterLine(appState.stepsAfterAgreement),
      'After this: picking your tracks.',
    );
  });

  test('an expert has BeAMentor, then their tracks', () {
    expect(title('expert', beamentorDue: true), 'Three steps left');
    expect(
      stepsAfterLine(appState.stepsAfterAgreement),
      'After this: BeAMentor clearance, then picking your tracks.',
    );
  });

  test('an older account that only has to agree is on its last step', () {
    expect(title('participant', newAccount: false), 'One last step');
    expect(stepsAfterLine(appState.stepsAfterAgreement), isNull);
  });
}
