import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/models/models.dart';

void main() {
  test('ten wrong team codes read the same when looking one up and joining',
      () {
    final lookup = const TeamLookup(TeamLookupOutcome.tooManyTries).problem;
    expect(lookup, contains('Wait 15 minutes'));
    expect(projectProblemMessage('too_many_tries'), lookup);
    expect(registrationRefusalMessage('too_many_tries'), lookup);
    expect(
      registrationRefusalMessage(
          'PostgrestException(message: too_many_tries, code: P0001)'),
      lookup,
    );
  });

  test('other errors are left for the caller', () {
    expect(registrationRefusalMessage('connection closed'), isNull);
  });
}
