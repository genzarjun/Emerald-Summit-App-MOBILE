import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_repositories.dart';
import 'package:emerald_summit/backend/sample/sample_store.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/exhibit_teams.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/screens/schedule_screen.dart';
import 'package:emerald_summit/screens/session_detail_screen.dart';
import 'package:emerald_summit/theme.dart';

Session track(String title, String start, String end, {bool exhibit = false}) =>
    Session(
      id: title,
      disciplineId: 'techverse',
      title: title,
      disciplineName: 'TechVerse',
      room: '',
      expertName: '',
      start: start,
      end: end,
      capacity: 30,
      enrolled: 0,
      description: 'About $title',
      teamExhibit: exhibit,
    );

final exhibit = track('Engineering Exhibits', '09:30', '12:00', exhibit: true);
final part1 = track('Part 1', '09:30', '10:30');
final part2 = track('Part 2', '11:00', '12:00');
final alsoEarly = track('AI Playground', '10:00', '11:00');
final afternoon = track('Robotics', '13:00', '14:00');

const benAway = <Span>[(start: 570, end: 600)];

ExhibitTeam team({List<Span> ben = const [], bool alone = false}) =>
    ExhibitTeam(
      sessionId: exhibit.id,
      title: exhibit.title,
      projectName: 'Solar Car',
      teamCode: 'TV4821',
      members: [
        const ExhibitMember(name: 'Me', isMe: true),
        if (!alone) ExhibitMember(name: 'Ben', away: ben),
        if (!alone) ExhibitMember(name: 'Cy', away: ben),
      ],
    );

ScheduleEntry entry(
  Session s, [
  ParticipationType? how = ParticipationType.participant,
]) => ScheduleEntry(session: s, managing: how == null, participationType: how);

void main() {
  group('what an overlap means', () {
    DayOverlap at(
      Session s,
      List<ScheduleEntry> day, {
      List<ExhibitTeam> teams = const [],
      bool canTeamUp = true,
    }) => dayOverlap(s, day, teams, canTeamUp: canTeamUp);

    test('exhibiting with a team, another track can be added', () {
      final o = at(part1, [entry(exhibit)], teams: [team()]);
      expect((o as ExhibitOverlap).during.single.exhibit, exhibit);
    });

    test('exhibiting solo, it is a conflict', () {
      expect((at(part1, [entry(exhibit)]) as BlockedOverlap).by, exhibit);
    });

    test('two other tracks at the same time still conflict', () {
      final day = [entry(exhibit), entry(part1)];
      expect(at(alsoEarly, day, teams: [team()]), isA<BlockedOverlap>());
    });

    test('so does anything they manage', () {
      expect(at(exhibit, [entry(part1, null)]), isA<BlockedOverlap>());
    });

    test('the exhibit second: only for someone who can be on a team', () {
      final day = [entry(part1, ParticipationType.spectator)];
      expect((at(exhibit, day) as ExhibitOverlap).alongside, [part1]);
      expect(at(exhibit, day, canTeamUp: false), isA<BlockedOverlap>());
    });

    test('only spectating the exhibit is an ordinary conflict', () {
      final day = [entry(exhibit, ParticipationType.spectator)];
      expect(at(part1, day, teams: [team()]), isA<BlockedOverlap>());
    });

    test('back to back is free', () {
      expect(
        at(afternoon, [entry(exhibit)], teams: [team()]),
        isA<NoOverlap>(),
      );
    });
  });

  group('the warning', () {
    test('names the teammates and says they will be notified', () {
      final w = awayWarning(part1, team(), exhibit);
      expect(
        w.overlap,
        '"Part 1" is from 9:30 AM to 10:30 AM, during '
        '"Engineering Exhibits", where your team is exhibiting "Solar Car".',
      );
      expect(w.ask, contains("agreed with Ben and Cy on who will be there"));
      expect(w.gap, isNull);
      expect(
        w.told,
        "If you add this, Ben and Cy will be notified that you'll be away, "
        'and when.',
      );
    });

    test('gives the time nobody would be there', () {
      final w = awayWarning(part1, team(ben: benAway), exhibit);
      expect(
        w.gap,
        contains(
          'nobody would be at your exhibit from 9:30 AM to 10:00 AM',
        ),
      );
    });

    test('alone on the team, it gives the code to share', () {
      final w = awayWarning(part1, team(alone: true), exhibit);
      expect(w.gap, contains("You're the only one on your team so far"));
      expect(w.gap, contains('TV4821'));
      expect(w.told, isNull);
    });

    test('joining the exhibit second', () {
      expect(
        joinExhibitWarning(exhibit, [part1, part2], joining: true).overlap,
        '"Part 1" from 9:30 AM to 10:30 AM and "Part 2" from 11:00 AM to '
        '12:00 PM are already on your day, during "Engineering Exhibits".',
      );
      expect(soloBlockedReason([]), isNull);
      expect(
        soloBlockedReason(['Part 1']),
        contains('take it off your day first'),
      );
    });
  });

  test('gaps join up and ignore time outside the exhibit', () {
    expect(
      gapsIn(
        (start: 570, end: 720),
        [
          [(start: 540, end: 600), (start: 600, end: 630)],
          [(start: 570, end: 660)],
        ],
      ),
      [(start: 570, end: 630)],
    );
    expect(gapsIn((start: 570, end: 720), [<Span>[]]), isEmpty);
  });

  test('reads my_exhibit_teams, dropping times that make no sense', () {
    final t = ExhibitTeam.parse([
      {
        'session_id': 's',
        'title': 'Exhibits',
        'project_name': 'P',
        'team_code': 'TV1',
        'gaps': [
          [630, 660],
          [700, 700],
          'x',
        ],
        'members': [
          {
            'name': 'Ana',
            'is_me': true,
            'away': [
              [570, 630],
            ],
          },
          {'name': 'Ben', 'is_me': false, 'away': null},
        ],
      },
    ]).single;
    expect(t.gaps, [(start: 630, end: 660)]);
    expect(t.members.first.away, [(start: 570, end: 630)]);
    expect(t.teammates, ['Ben']);
    expect(ExhibitTeam.parse(null), isEmpty);
    expect(ExhibitTeam.parse('nope'), isEmpty);
  });

  test('a track and its exhibit read their new columns', () {
    expect(Session.fromMap({'id': 1, 'team_exhibit': true}).teamExhibit, isTrue);
    // A database without the column.
    expect(Session.fromMap({'id': 1}).teamExhibit, isFalse);
    expect(conflictKindFrom('exhibit_team'), ConflictKind.exhibitTeam);
    expect(conflictKindFrom('exhibiting_solo'), ConflictKind.exhibitingSolo);
    expect(
      conflictKindFrom('exhibit_needs_team'),
      ConflictKind.exhibitNeedsTeam,
    );
  });

  test('booked time counts tracks at the same time once', () {
    expect(bookedMinutes([exhibit, part1]), 150);
    expect(bookedMinutes([part1, part2, afternoon]), 180);
    expect(bookedMinutes([]), 0);
  });

  group('in the app', () {
    late SampleStore store;

    setUp(() async {
      await getIt.reset();
      await configureBackend();
      store = SampleStore()
        ..disciplines.clear()
        ..disciplines.add(
          Discipline(
            id: 'techverse',
            name: 'TechVerse',
            tagline: '',
            icon: Icons.memory,
            sessions: [exhibit, part1, part2, alsoEarly, afternoon],
          ),
        );
      getIt
        ..unregister<CatalogRepository>()
        ..registerSingleton<CatalogRepository>(SampleCatalogRepository(store))
        ..unregister<ScheduleRepository>()
        ..registerSingleton<ScheduleRepository>(
          SampleScheduleRepository(store),
        );
      appState.profile = UserProfile(
        id: 'p1',
        email: 'student@example.com',
        fullName: 'Ana Student',
        role: SummitRole.participant,
        onboarded: true,
        details: {'grade': '10'},
      );
      await appState.loadCatalog();
      await appState.loadSchedule();
    });
    tearDown(() async => appState.signOut());

    Future<void> exhibitAs(ProjectChoice project) async {
      final res = await appState.toggle(exhibit, project: project);
      expect(res.outcome, AddOutcome.added);
    }

    /// Puts Ben on the user's team, away for [away].
    Future<void> addBen([List<Span> away = const []]) async {
      store.teams.values.single.members['ben'] = 'Ben';
      store.awayByUser['ben'] = away;
      await appState.loadExhibitTeams();
    }

    Future<void> pump(
      WidgetTester tester,
      Widget home, {
      double height = 812,
    }) async {
      tester.view.physicalSize = Size(375 * 3, height * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        MaterialApp(theme: EmeraldTheme.light(), home: home),
      );
      await tester.pumpAndSettle();
    }

    /// Greyed out, the button doesn't take the tap itself; the note does.
    Future<void> tapAdd(WidgetTester tester, {bool greyed = false}) async {
      final add = find.text('Add to my day');
      await tester.scrollUntilVisible(
        add,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(add, warnIfMissed: !greyed);
      await tester.pumpAndSettle();
    }

    test('the server rule: team, unconfirmed, confirmed, solo', () async {
      await exhibitAs(ProjectChoice.createTeam('Solar Car'));
      final asked = await appState.toggle(part1);
      expect(asked.outcome, AddOutcome.conflict);
      expect(asked.conflictKind, ConflictKind.exhibitTeam);
      final yes = await appState.toggle(part1, confirmOverlap: true);
      expect(yes.outcome, AddOutcome.added);
      // Two other tracks at once stay a conflict, confirmed or not.
      final two = await appState.toggle(alsoEarly, confirmOverlap: true);
      expect(two.conflictKind, ConflictKind.registered);
      // And they can't go solo while it overlaps.
      await expectLater(
        appState.updateMyRegistration(
          exhibit,
          answers: const {},
          project: ProjectChoice.solo('Alone'),
        ),
        throwsA(isA<TeamCodeException>()),
      );
      // Taking the track off frees them again.
      await appState.toggle(part1);
      expect(appState.exhibitTeams.single.members.single.away, isEmpty);
      await appState.updateMyRegistration(
        exhibit,
        answers: const {},
        project: ProjectChoice.solo('Alone'),
      );
      expect(appState.exhibitTeams, isEmpty);
      final solo = await appState.toggle(part1, confirmOverlap: true);
      expect(solo.conflictKind, ConflictKind.exhibitingSolo);
      expect(appState.clashFor(part1), exhibit);
    });

    test('signing out forgets the teams', () async {
      await exhibitAs(ProjectChoice.createTeam('Solar Car'));
      expect(appState.exhibitTeams, isNotEmpty);
      await appState.signOut();
      expect(appState.exhibitTeams, isEmpty);
    });

    testWidgets('on a team: a warning, then the track is added', (
      tester,
    ) async {
      await exhibitAs(ProjectChoice.createTeam('Solar Car'));
      await addBen(benAway);
      await pump(tester, SessionDetailScreen(session: part1));

      await tapAdd(tester);
      expect(find.text("You'll be away from your exhibit"), findsOneWidget);
      expect(find.textContaining('agreed with Ben'), findsOneWidget);
      expect(find.textContaining('Ben will be notified'), findsOneWidget);
      expect(find.textContaining('9:30 AM to 10:00 AM'), findsOneWidget);

      // Going back adds nothing.
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Add Part 1 to my day'), findsNothing);
      expect(appState.isRegistered(part1.id), isFalse);

      await tapAdd(tester);
      await tester.tap(find.text('Add it anyway'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spectate'));
      await tester.pumpAndSettle();
      expect(
        appState.participationOf(part1.id),
        ParticipationType.spectator,
      );
      await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This is during "Engineering Exhibits"'),
        findsOneWidget,
      );
    });

    testWidgets('solo at the exhibit: the track stays greyed out', (
      tester,
    ) async {
      await exhibitAs(ProjectChoice.solo('Solar Car'));
      await pump(tester, SessionDetailScreen(session: part1));
      await tapAdd(tester, greyed: true);
      expect(find.text("You'll be away from your exhibit"), findsNothing);
      expect(find.textContaining(clashNote), findsWidgets);
      expect(appState.isRegistered(part1.id), isFalse);
    });

    testWidgets('joining the exhibit second: only with a team', (tester) async {
      await appState.toggle(part1, type: ParticipationType.spectator);
      await pump(tester, SessionDetailScreen(session: exhibit));
      await tapAdd(tester);
      expect(
        find.text('You already have another track at this time.'),
        findsOneWidget, // Spectate
      );
      await tester.tap(find.text('Participate'));
      await tester.pumpAndSettle();
      // Solo is off, with the reason; Team is already picked.
      expect(find.textContaining('To go solo, take it off'), findsOneWidget);
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Solar Car');
      await tester.ensureVisible(find.text('Confirm & add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm & add'));
      await tester.pumpAndSettle();
      expect(find.text("You'll be away from your exhibit"), findsOneWidget);
      expect(
        find.textContaining('Teammates who join will be notified'),
        findsOneWidget,
      );
      await tester.tap(find.text('Add it anyway'));
      await tester.pumpAndSettle();
      expect(find.text('Your team is ready'), findsOneWidget);
      expect(
        appState.participationOf(exhibit.id),
        ParticipationType.participant,
      );
    });

    testWidgets('a team made elsewhere still gets the warning', (tester) async {
      // The page thinks the day is empty; the server knows better.
      await pump(tester, SessionDetailScreen(session: part1));
      await SampleScheduleRepository(store).toggle(
        exhibit.id,
        project: ProjectChoice.createTeam('Solar Car'),
      );
      await tapAdd(tester);
      await tester.tap(find.text('Spectate'));
      await tester.pumpAndSettle();
      expect(find.text("You'll be away from your exhibit"), findsOneWidget);
      await tester.tap(find.text('Add it anyway'));
      await tester.pumpAndSettle();
      expect(appState.isRegistered(part1.id), isTrue);
    });

    testWidgets('My Day says who is away on the exhibit, and why on the other '
        'track', (tester) async {
      await exhibitAs(ProjectChoice.createTeam('Solar Car'));
      await appState.toggle(
        part1,
        type: ParticipationType.spectator,
        confirmOverlap: true,
      );
      await appState.toggle(afternoon, type: ParticipationType.spectator);
      await addBen(benAway);
      // Tall enough for every card, the keynote's included.
      await pump(tester, const ScheduleScreen(), height: 1400);
      expect(find.text('Away from your exhibit'), findsOneWidget);
      expect(find.text('You: 9:30 AM to 10:30 AM'), findsOneWidget);
      expect(find.text('Ben: 9:30 AM to 10:00 AM'), findsOneWidget);
      expect(
        find.textContaining('nobody on your team will be at your exhibit from '
            '9:30 AM to 10:00 AM'),
        findsOneWidget,
      );
      expect(
        find.textContaining('This is during "Engineering Exhibits"'),
        findsOneWidget,
      );
      // 9:30 to 12:00 and 1:00 to 2:00: the hour in Part 1 isn't counted
      // twice, and free time starts when the exhibit ends.
      expect(
        find.textContaining('3 hr 30 min booked', findRichText: true),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('1 hr free'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('2 hr 30 min free'), findsNothing);
    });

    testWidgets('leaving the team is refused while a track overlaps', (
      tester,
    ) async {
      await exhibitAs(ProjectChoice.createTeam('Solar Car'));
      await appState.toggle(part1, confirmOverlap: true);
      await pump(tester, SessionDetailScreen(session: exhibit));
      final leave = find.text('Leave team and continue solo');
      await tester.scrollUntilVisible(
        leave,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(leave);
      await tester.pumpAndSettle();
      await tester.tap(leave);
      await tester.pumpAndSettle();
      expect(find.text("You can't go solo yet"), findsOneWidget);
      expect(find.textContaining('"Part 1"'), findsWidgets);
    });
  });
}
