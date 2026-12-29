import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/screens/schedule_screen.dart';
import 'package:emerald_summit/screens/summit27_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/home_day.dart';
import 'package:emerald_summit/widgets/track_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A backend whose day changes, or can't be read.
class _Catalog implements CatalogRepository {
  List<DayBlock>? blocks;

  @override
  Future<List<DayBlock>> fetchDayBlocks() async =>
      blocks ?? (throw Exception('offline'));

  @override
  Future<List<Discipline>> fetchAll() async => const [];

  @override
  Future<void> createDiscipline(Map<String, dynamic> data) async {}
}

DayBlock _row(String id, String start, String end, {bool required = false}) =>
    DayBlock.fromMap({
      'id': id,
      'title': 'The $id',
      'start_time': start,
      'end_time': end,
      'required': required,
      'speaker': null,
    });

void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
    await appState.loadCatalog();
    await appState.loadSchedule();
  });
  tearDown(() async => appState.signOut());

  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(500, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.dark(), home: child),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  test('a row from summit_day_blocks', () {
    final b = DayBlock.fromMap({
      'id': 'keynote',
      'title': 'Welcome and keynote',
      'start_time': '09:30',
      'end_time': '10:15',
      'is_break': false,
      'required': true,
      'speaker': ' Someone ',
      'about': null,
    });
    expect((b.startMinutes, b.endMinutes), (570, 615));
    expect(b.timeLabel, '9:30 AM – 10:15 AM');
    expect((b.required, b.isBreak, b.speaker, b.about), (true, false, 'Someone', ''));
  });

  test('the hours run from check-in to the end of the last part', () {
    expect(
      summit27DateLine,
      'Saturday, January 23, 2027 · 8:30 AM to 4:30 PM · '
      'Emerald High School, Dublin, CA',
    );
    expect(
      summitHours([
        _row('keynote', '10:00', '10:30', required: true),
        _row('check-in', '09:00', '10:00'),
        _row('closing', '16:00', '17:00'),
      ]),
      '9:00 AM to 5:00 PM',
    );
    expect(summitHours(const []), isNull);
  });

  test('the day follows the backend, and a failed read keeps it', () async {
    final catalog = _Catalog()
      ..blocks = [_row('keynote', '11:00', '11:30', required: true)];
    getIt.unregister<CatalogRepository>();
    getIt.registerSingleton<CatalogRepository>(catalog);
    await appState.loadCatalog();
    expect(appState.dayItems.single.timeLabel, '11:00 AM – 11:30 AM');
    catalog.blocks = null;
    await appState.loadCatalog();
    expect(appState.catalogError, isNull);
    expect(appState.dayItems.single.id, 'keynote');
  });

  testWidgets('My Day has the keynote, required, before any track', (
    tester,
  ) async {
    expect(appState.scheduleEntries, isEmpty);
    await pump(tester, const ScheduleScreen());
    expect(find.text('Welcome and keynote'), findsOneWidget);
    expect(find.text('9:30 AM – 10:15 AM'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    expect(find.text('Speaker to be announced'), findsOneWidget);
    expect(find.text('No tracks on your schedule yet.'), findsOneWidget);
    expect(find.byType(PopupMenuButton<String>), findsNothing);
  });

  testWidgets('the keynote is not counted, and only tracks can be removed', (
    tester,
  ) async {
    final s1 = appState.allSessions.firstWhere((s) => s.id == 's1');
    await tester.runAsync(
      () => appState.toggle(s1, type: ParticipationType.spectator),
    );
    expect(appState.dayItems.map((i) => i.id), ['keynote', 's1']);
    await pump(tester, const ScheduleScreen());
    expect(find.textContaining('1 track', findRichText: true), findsOneWidget);
    expect(find.text('No tracks on your schedule yet.'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Welcome and keynote')).dy,
      lessThan(tester.getTopLeft(find.text(s1.title)).dy),
    );
  });

  testWidgets("Home's Your day starts with the keynote", (tester) async {
    await pump(
      tester,
      const Scaffold(body: SingleChildScrollView(child: YourDayCard())),
    );
    expect(find.text('Welcome and keynote'), findsOneWidget);
    expect(find.text('Required · Speaker to be announced'), findsOneWidget);
    expect(find.text('No tracks yet'), findsOneWidget);
  });

  testWidgets('the calendar draws the day it is given', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: TrackCalendar(
            disciplines: appState.disciplines,
            dayBlocks: [_row('lunch', '13:15', '14:00')],
          ),
        ),
      ),
    );
    expect(find.text('1:15  The lunch'), findsOneWidget);
    expect(find.textContaining('keynote'), findsNothing);
  });
}
