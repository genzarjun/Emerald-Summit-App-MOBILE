import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_repositories.dart';
import 'package:emerald_summit/backend/sample/sample_store.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/models.dart';
import 'package:emerald_summit/screens/schedule_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/home_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Schedule extends SampleScheduleRepository {
  _Schedule() : super(SampleStore());
  bool offline = true;

  @override
  Future<Map<String, ParticipationType>> fetchMyRegistrations() async =>
      offline ? throw Exception('offline') : {};
}

void main() {
  late _Schedule schedule;

  setUp(() async {
    await getIt.reset();
    await configureBackend();
    schedule = _Schedule();
    getIt
      ..unregister<ScheduleRepository>()
      ..registerSingleton<ScheduleRepository>(schedule);
    await appState.loadCatalog();
  });
  tearDown(() async => appState.signOut());

  const failed =
      "Couldn't load your tracks. Check your connection and try again.";

  for (final (name, screen, empty) in [
    (
      'My Day',
      const ScheduleScreen() as Widget,
      'No tracks on your schedule yet.',
    ),
    (
      'Home',
      const Scaffold(body: SingleChildScrollView(child: YourDayCard())),
      'No tracks yet',
    ),
  ]) {
    testWidgets('$name says the tracks did not load, and tries again', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(500, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(appState.loadSchedule);
      expect(appState.dayFailed, isTrue);
      await tester.pumpWidget(
        MaterialApp(theme: EmeraldTheme.dark(), home: screen),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(failed), findsOneWidget);
      expect(find.text(empty), findsNothing);

      schedule.offline = false;
      await tester.tap(find.text('Try again'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(failed), findsNothing);
      expect(find.text(empty), findsOneWidget);
    });
  }
}
