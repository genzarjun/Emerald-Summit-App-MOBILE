import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import 'discipline_vibe.dart';

/// "How the Summit works": a three-step diagram for experts new to the
/// Summit, at the top of Pick your tracks. Choose a discipline, choose some
/// tracks, make your own schedule, with an arrow from each to the next. The
/// small pictures use the disciplines' own colors; the frames, outline and
/// arrows stay emerald whatever discipline the screen is in.
///
/// The website has the same diagram with the same words
/// (`src/components/HowTheSummitWorks.tsx`, `src/models/howItWorks.ts`),
/// there and in its landing page's Disciplines section. Keep them in step.
class HowTheSummitWorks extends StatelessWidget {
  const HowTheSummitWorks({
    super.key,
    required this.disciplines,
    this.chosen,
    required this.current,
  });

  final List<Discipline> disciplines;

  /// The discipline the pictures use; the first when null.
  final Discipline? chosen;

  /// The step they are on, from 1.
  final int current;

  static const _numbers = [
    'zero',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
  ];

  @override
  Widget build(BuildContext context) {
    if (disciplines.isEmpty) return const SizedBox.shrink();
    return Theme(
      data: DisciplineVibe.emerald.theme,
      child: Builder(builder: _diagram),
    );
  }

  Widget _diagram(BuildContext context) {
    final theme = Theme.of(context);
    final n = disciplines.length;
    final count = n < _numbers.length ? _numbers[n] : '$n';
    final d = chosen ?? disciplines.first;
    final vibe = DisciplineVibe.of(d);
    final other = disciplines.firstWhere((x) => x.id != d.id, orElse: () => d);
    final steps = [
      (
        'Choose a discipline',
        'The Summit has $count, each covering a different field. Start with '
            'the one closest to your work.',
        _disciplines(d),
      ),
      (
        'Choose some tracks',
        'Each discipline has its own tracks. A track is a session on one '
            "topic. Pick the ones you'd like to serve in.",
        _tracks(vibe),
      ),
      (
        'Make your own schedule',
        'Your tracks go on your schedule for the day. You can add others to '
            'watch, from any discipline.',
        _schedule(theme, vibe, DisciplineVibe.of(other)),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'How the Summit works',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 14),
        for (final (i, (title, text, picture)) in steps.indexed) ...[
          if (i > 0)
            SizedBox(
              width: _Picture.size,
              height: 28,
              child: Center(
                child: CustomPaint(
                  size: const Size(14, 22),
                  painter: _ArrowPainter(theme.colorScheme.primary),
                ),
              ),
            ),
          MergeSemantics(
            child: Row(
              children: [
                _Picture(on: current == i + 1, child: picture),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}. $title',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Every discipline in its color, one of them chosen.
  Widget _disciplines(Discipline d) => Column(
    children: [
      for (var row = 0; row * 2 < disciplines.length; row++) ...[
        if (row > 0) const SizedBox(height: 6),
        Expanded(
          child: Row(
            children: [
              for (var col = 0; col < 2; col++) ...[
                if (col > 0) const SizedBox(width: 6),
                Expanded(
                  child: row * 2 + col < disciplines.length
                      ? _tile(disciplines[row * 2 + col], d)
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ],
    ],
  );

  Widget _tile(Discipline x, Discipline d) {
    final v = DisciplineVibe.of(x);
    final on = x.id == d.id;
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? v.accent : v.accent.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(6),
      ),
      child: on ? Icon(Icons.check, size: 14, color: v.background) : null,
    );
  }

  /// Three tracks, two of them ticked.
  Widget _tracks(DisciplineVibe v) => Column(
    children: [
      for (final (i, on) in const [true, false, true].indexed) ...[
        if (i > 0) const SizedBox(height: 6),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              color: v.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: v.accent.withValues(alpha: on ? .75 : .25),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: on ? v.accent : null,
                    border: Border.all(
                      color: v.accent.withValues(alpha: on ? 1 : .5),
                    ),
                  ),
                  child: on
                      ? Icon(Icons.check, size: 9, color: v.background)
                      : null,
                ),
                const SizedBox(width: 5),
                Expanded(child: _line(v.textDim.withValues(alpha: .6))),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  /// The day top to bottom: the ticked tracks, and one from elsewhere.
  Widget _schedule(ThemeData theme, DisciplineVibe v, DisciplineVibe other) =>
      Row(
        children: [
          Container(
            width: 2,
            decoration: BoxDecoration(
              color: theme.colorScheme.outlineVariant,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              children: [
                for (final (i, x) in [v, v, other].indexed) ...[
                  if (i > 0) const SizedBox(height: 6),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: x.accent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: _line(x.background.withValues(alpha: .55)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );

  static Widget _line(Color color) => Align(
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: .7,
      child: Container(
        height: 4,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.on, required this.child});

  static const double size = 88;

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: on ? scheme.primary : scheme.outlineVariant,
          width: on ? 1.6 : 1,
        ),
      ),
      child: ExcludeSemantics(child: child),
    );
  }
}

/// A drawn arrow pointing down to the next step.
class _ArrowPainter extends CustomPainter {
  const _ArrowPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final x = size.width / 2;
    final head = math.min(6.0, size.width / 2);
    canvas.drawPath(
      Path()
        ..moveTo(x - 1, 1)
        ..quadraticBezierTo(x + 2, size.height / 2, x, size.height - 1)
        ..moveTo(x - head, size.height - 1 - head)
        ..lineTo(x, size.height - 1)
        ..lineTo(x + head, size.height - 1 - head),
      pen,
    );
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.color != color;
}
