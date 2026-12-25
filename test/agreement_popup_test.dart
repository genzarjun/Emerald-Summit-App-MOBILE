import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_backend.dart';
import 'package:emerald_summit/backend/sample/sample_people_repository.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:emerald_summit/widgets/agreement_popup.dart';

class _Account extends SamplePeopleRepository {
  final server = <String, dynamic>{};
  final local = <String, dynamic>{};
  bool offline = false;

  @override
  Map<String, dynamic> get authMetadata => local;

  @override
  Future<void> setAuthFlag(String key, [Object value = true]) async =>
      local[key] = value;

  @override
  Future<void> refreshAuthMetadata() async {
    if (offline) throw Exception('offline');
    local.addAll(server);
  }
}

void main() {
  late _Account account;

  setUp(() async {
    await getIt.reset();
    SampleBackend.register(getIt);
    account = _Account();
    getIt
      ..unregister<PeopleRepository>()
      ..registerSingleton<PeopleRepository>(account);
  });

  Future<void> pump(WidgetTester tester, {bool published = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AgreementGate(
          policyPublished: published,
          child: const Scaffold(body: Text('The app')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('must be accepted, and saves when', (tester) async {
    await pump(tester);
    expect(find.text('Our Privacy Policy'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);

    // Neither a tap outside nor Android's back button closes it.
    await tester.tapAt(const Offset(5, 5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Our Privacy Policy'), findsOneWidget);

    await tester.tap(find.text('Agree and continue'));
    await tester.pumpAndSettle();
    expect(find.text('Our Privacy Policy'), findsNothing);
    // The website saves the same key.
    expect(privacyAgreementKey, 'privacy_agreed_2026_12_23');
    expect(
      DateTime.tryParse(account.local[privacyAgreementKey] as String),
      isNotNull,
    );
  });

  testWidgets('not asked again after agreeing on the website', (tester) async {
    account.server[privacyAgreementKey] = '2026-12-24T00:00:00Z';
    await pump(tester);
    expect(find.text('Our Privacy Policy'), findsNothing);
  });

  testWidgets('a bad connection does not lock anyone out', (tester) async {
    account.offline = true;
    await pump(tester);
    expect(find.text('Our Privacy Policy'), findsNothing);
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('not asked while the policy is a draft', (tester) async {
    await pump(tester, published: false);
    expect(find.text('Our Privacy Policy'), findsNothing);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Agree and continue'), findsOneWidget);
  });
}
