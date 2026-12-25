import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/widgets/sign_up_progress.dart';

void main() {
  for (final role in SummitRole.values) {
    test('a new ${role.label} never sees a full bar, and it only moves '
        'forward', () {
      final expert = role == SummitRole.expert;
      final questions = 1 + role.onboardingFields.length + (expert ? 1 : 0);
      final steps = [
        for (var i = 0; i < questions; i++)
          signUpProgress(role, SignUpStage.questions, question: i),
        signUpProgress(role, SignUpStage.agreement),
        if (expert) signUpProgress(role, SignUpStage.beamentor),
        signUpProgress(role, SignUpStage.tracks),
      ];
      // Nothing done on the first step, one more on each, one left on the last.
      for (var i = 0; i < steps.length; i++) {
        expect(steps[i].done, i);
        expect(steps[i].total, steps.length);
      }
    });
  }

  test("an 8th grader's parent questions count too", () {
    const role = SummitRole.participant;
    final steps = [
      for (var i = 0; i < 7; i++)
        signUpProgress(role, SignUpStage.questions, question: i, grade: '8'),
      signUpProgress(role, SignUpStage.agreement, grade: '8'),
      signUpProgress(role, SignUpStage.tracks, grade: '8'),
    ];
    for (var i = 0; i < steps.length; i++) {
      expect(steps[i].done, i);
      expect(steps[i].total, steps.length);
    }
  });
}
