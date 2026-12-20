import 'dart:ui' as ui;

import 'package:emerald_summit/widgets/discipline_intros.dart';
import 'package:emerald_summit/widgets/discipline_vibe.dart';
import 'package:emerald_summit/widgets/discipline_worlds.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void paintOnce(CustomPainter painter, Size size) {
  final rec = ui.PictureRecorder();
  painter.paint(Canvas(rec), size);
  rec.endRecording().dispose();
}

void main() {
  const vibes = [
    DisciplineVibe.techVerse,
    DisciplineVibe.ventureVerse,
    DisciplineVibe.bioSphere,
    DisciplineVibe.novaSphere,
    DisciplineVibe.civicVerse,
    DisciplineVibe.imagineX,
    DisciplineVibe.emerald,
  ];

  test('every discipline gets its own world', () {
    final kinds = {for (final v in vibes) worldFor(v)};
    expect(kinds.length, vibes.length);
    expect(worldFor(DisciplineVibe.emerald), WorldKind.emerald);
  });

  test('worlds and openings paint at every stage without throwing', () {
    for (final v in vibes) {
      for (final t in [0.0, 1.3, 7.9]) {
        final clock = ValueNotifier<double>(t);
        paintOnce(WorldPainter(v, clock), const Size(393, 320));
        paintOnce(WorldPainter(v, clock, compact: true), const Size(180, 120));
      }
      final kind = worldFor(v);
      for (final p in [0.0, .2, .5, .58, .8, 1.0]) {
        paintOnce(IntroPainter(kind, v, p, p * 2), const Size(393, 852));
      }
    }
  });
}
