import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/track_joins.dart';
import 'package:emerald_summit/models/user_profile.dart';

Session track(
  String id, {
  bool spectateOnly = false,
  bool eighth = false,
  DateTime? deadline,
}) => Session(
  id: id,
  disciplineId: 'techverse',
  title: id,
  disciplineName: 'TechVerse',
  room: '',
  expertName: '',
  start: '09:00',
  end: '10:00',
  capacity: 30,
  enrolled: 0,
  description: '',
  spectateOnly: spectateOnly,
  allowEighthGraders: eighth,
  participantDeadline: deadline,
);

const p = ParticipationType.participant;
const s = ParticipationType.spectator;

void main() {
  List<ParticipationType> types(
    List<Session> picked, {
    SummitRole role = SummitRole.participant,
    Map<String, ParticipationType> choices = const {},
    String? grade = '11',
    int? cap,
    int participating = 0,
  }) => [
    for (final j in trackJoins(
      picked,
      role: role,
      choices: choices,
      grade: grade,
      cap: cap,
      participating: participating,
    ))
      j.type,
  ];

  test('who starts on what', () {
    for (final role in [
      SummitRole.participant,
      SummitRole.volunteer,
      SummitRole.admin,
    ]) {
      expect(types([track('a'), track('b')], role: role, choices: {'b': s}), [
        p,
        s,
      ]);
    }
    expect(
      types([track('a')], role: SummitRole.parentSpectator, choices: {'a': p}),
      [s],
    );
    expect(types([track('a')], role: SummitRole.expert), [
      ParticipationType.expert,
    ]);
  });

  test('where they cannot participate, they spectate, with the reason', () {
    final joins = trackJoins(
      [
        track('chat', spectateOnly: true),
        track('past', deadline: DateTime(2020)),
      ],
      role: SummitRole.participant,
      choices: const {'chat': p},
    );
    expect(joins.map((j) => j.type), [s, s]);
    expect(joins.first.block, 'This track is spectate only.');
    expect(joins.last.block, contains('has closed'));
  });

  test('an 8th grader participates only where the track allows it', () {
    expect(types([track('a'), track('b', eighth: true)], grade: '8'), [s, p]);
    expect(types([track('b', eighth: true)], grade: '7'), [s]);
    // Where they can't, there is no switch and no reason; where they can,
    // they choose like anyone else.
    final joins = trackJoins(
      [track('a'), track('chat', spectateOnly: true), track('b', eighth: true)],
      role: SummitRole.participant,
      grade: '8',
    );
    expect(joins.map((j) => j.choice), [false, false, true]);
    expect(joins.map((j) => j.block), [null, null, null]);
  });

  test('past the cap the rest spectate; switching one frees a place', () {
    final two = [track('a'), track('b')];
    expect(types(two, cap: 2, participating: 1), [p, s]);
    expect(types(two, cap: 2, participating: 1, choices: {'a': s}), [s, p]);
  });
}
