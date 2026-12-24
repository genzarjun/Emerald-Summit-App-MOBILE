import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/repositories.dart';
import 'package:emerald_summit/backend/sample/sample_backend.dart';
import 'package:emerald_summit/backend/sample/sample_people_repository.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/models/people.dart';
import 'package:emerald_summit/models/user_profile.dart';
import 'package:emerald_summit/widgets/account_banners.dart';

/// The server copy of the account: what the website wrote, which the app's
/// session copy doesn't have until [refreshAuthMetadata] reads it.
class _Account extends SamplePeopleRepository {
  final server = <String, dynamic>{};
  final local = <String, dynamic>{};
  int refreshes = 0;

  @override
  Map<String, dynamic> get authMetadata => local;

  @override
  Future<void> setAuthFlag(String key, [Object value = true]) async =>
      local[key] = value;

  @override
  Future<void> refreshAuthMetadata() async {
    refreshes++;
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
    appState.profile = UserProfile(
      id: 'e1',
      email: 'expert@example.com',
      fullName: 'Dana Ruiz',
      role: SummitRole.expert,
      onboarded: true,
      expertStatus: ExpertStatus.approved,
    );
    appState.scheduleLoaded = true;
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AccountBanners())),
    );
    await tester.pump();
  }

  testWidgets('an expert with no track sees the banner', (tester) async {
    await pump(tester);
    expect(find.text(expertNoTrackBannerText), findsOneWidget);
    expect(account.refreshes, 1);
  });

  testWidgets('closed on the website: hidden when Home opens', (tester) async {
    account.server[expertNoTrackBannerDismissedKey] = true;
    await pump(tester);
    expect(find.text(expertNoTrackBannerText), findsNothing);
  });

  testWidgets('closed on the website while the app was in the background', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(expertNoTrackBannerText), findsOneWidget);

    account.server[expertNoTrackBannerDismissedKey] = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text(expertNoTrackBannerText), findsNothing);
  });

  testWidgets('the X here saves the flag on the account', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.text(expertNoTrackBannerText), findsNothing);
    expect(account.local[expertNoTrackBannerDismissedKey], isTrue);
  });
}
