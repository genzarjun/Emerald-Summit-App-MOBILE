import 'dart:ui' as ui;

import 'package:emerald_summit/widgets/discipline_worlds.dart';
import 'package:emerald_summit/widgets/summit_loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the loading screen is a plain spinner', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SummitLoading()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Did you know?'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('This is taking longer than usual.'), findsOneWidget);
  });

  test('flag lettering paints from the front and from behind', () {
    for (final yaw in [0.0, _pi]) {
      final rec = ui.PictureRecorder();
      final sc = Scene3D(center: const Offset(100, 100), scale: 80, yaw: yaw);
      sc.decal(
        const V3(0, .4, 0),
        const V3(.3, .4, 0),
        const V3(0, .3, 0),
        'EHS',
        Colors.white,
      );
      sc.paint(Canvas(rec));
      rec.endRecording().dispose();
    }
  });
}

const _pi = 3.141592653589793;
