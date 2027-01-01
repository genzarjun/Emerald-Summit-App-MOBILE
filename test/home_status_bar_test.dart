import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/screens/dashboard_screen.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/home_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Home has no app bar, so the clock used to keep the color the screen before
/// it left: white on a pale background.
void main() {
  setUp(() async {
    await getIt.reset();
    await configureBackend();
    await appState.loadCatalog();
  });

  testWidgets("the clock shows over Home's pale and dark parts", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(top: 62);
    tester.view.padding = const FakeViewPadding(top: 62);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.light(), home: const DashboardScreen()),
    );
    await tester.pump();

    Brightness? clock() => SystemChrome.latestStyle?.statusBarIconBrightness;
    expect(clock(), Brightness.light);

    final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
    Future<void> under(Finder part) async {
      await tester.scrollUntilVisible(
        part,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      list.position.jumpTo(
        list.position.pixels + tester.getTopLeft(part).dy - 20,
      );
      await tester.pump();
      await tester.pump();
    }

    await under(find.byType(YourDayCard));
    expect(clock(), Brightness.dark);
    await under(find.text("Summit '27"));
    expect(clock(), Brightness.light);
    await tester.pumpWidget(const SizedBox());
  });
}
