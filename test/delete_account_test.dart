import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_people_repository.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/widgets/delete_account_dialog.dart';

/// Records what Delete account sent, then refuses so nothing signs out.
class _People extends SamplePeopleRepository {
  final sent = <bool>[];

  @override
  Future<void> deleteMyAccount({bool futurePrograms = false}) {
    sent.add(futurePrograms);
    return super.deleteMyAccount();
  }
}

void main() {
  late _People people;

  setUp(() async {
    await getIt.reset();
    await configureBackend();
    people = _People();
    getIt
      ..unregister<PeopleRepository>()
      ..registerSingleton<PeopleRepository>(people);
  });
  tearDown(() => appState.profile = null);

  Future<void> open(
    WidgetTester tester, {
    SummitRole role = SummitRole.participant,
    Map<String, dynamic>? details,
    bool? ask = true,
  }) async {
    appState.profile = UserProfile(
      id: 'u1',
      email: 'maya@example.com',
      role: role,
      onboarded: true,
      details: details,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ask == null
                  ? confirmDeleteAccount(context)
                  : confirmDeleteAccount(context, askFuturePrograms: ask),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.tap(find.text('Yes, delete my account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'maya@example.com');
    await tester.pump();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Delete account forever'),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the future programs box starts empty, and no tick is a no', (
    tester,
  ) async {
    await open(tester);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await finish(tester);
    expect(people.sent, [false]);
  });

  testWidgets('ticking it is sent with the delete', (tester) async {
    await open(tester, role: SummitRole.expert);
    await tester.tap(find.text(futureProgramsLabel));
    await tester.pumpAndSettle();
    await finish(tester);
    expect(people.sent, [true]);
  });

  testWidgets('a tick is forgotten after Cancel', (tester) async {
    await open(tester);
    await tester.tap(find.text(futureProgramsLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await finish(tester);
    expect(people.sent, [false]);
  });

  testWidgets('only students and experts are asked', (tester) async {
    await open(tester, role: SummitRole.parentSpectator);
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await open(tester, role: SummitRole.volunteer, details: {'grade': '11'});
    expect(find.byType(CheckboxListTile), findsOneWidget);
  });

  testWidgets('nobody is asked until it is turned on', (tester) async {
    await open(tester, ask: null);
    expect(
      find.byType(CheckboxListTile),
      kFutureProgramsChoice ? findsOneWidget : findsNothing,
    );
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byType(CheckboxListTile));
    expect(tester.takeException(), isNull);
  });
}
