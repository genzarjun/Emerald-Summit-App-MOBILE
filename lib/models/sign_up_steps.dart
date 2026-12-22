/// How many sign-up steps are left, for the agreement screen (the Code of
/// Conduct or the Guest Expert Policy). It used to say "One last step" to a
/// new account with BeAMentor or Pick your tracks still to come. The website
/// says the same (`src/models/signUpSteps.ts`).
library;

const _counts = [
  'One last step',
  'Two steps left',
  'Three steps left',
  'Four steps left',
];

/// The screen's title, counting this step and the ones [after] it.
String stepsLeftTitle(List<String> after) =>
    _counts[after.length.clamp(0, _counts.length - 1)];

/// "After this: BeAMentor clearance, then picking your tracks." Null when this
/// is the last one.
String? stepsAfterLine(List<String> after) =>
    after.isEmpty ? null : 'After this: ${after.join(', then ')}.';
