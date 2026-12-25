import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emerald_summit/app_navigation.dart';
import 'package:emerald_summit/app_state.dart';
import 'package:emerald_summit/backend/service_locator.dart';
import 'package:emerald_summit/screens/root_nav.dart';
import 'package:emerald_summit/theme.dart';
import 'package:emerald_summit/widgets/floating_tab_bar.dart';

void main() {
  testWidgets('the Archie tab shows only when its chat is on', (tester) async {
    await getIt.reset();
    await configureBackend();
    await appState.loadCatalog();
    await tester.pumpWidget(
      MaterialApp(theme: EmeraldTheme.light(), home: const RootNav()),
    );
    await tester.pump();
    final bar = tester.widget<FloatingTabBar>(find.byType(FloatingTabBar));
    expect(bar.tabs.map((t) => t.label), [
      'Home',
      'Schedule',
      'Explore',
      'News',
      if (kArchieChatEnabled) 'Ask Archie',
    ]);
    await tester.pumpWidget(const SizedBox());
  });
}
