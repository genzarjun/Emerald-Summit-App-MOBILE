import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Snow falls over the app through the holidays: all of December and up to
/// January 9. From January 10 it's gone, with no update needed.
bool holidaySnowOn([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.month == 12 || (d.month == 1 && d.day < 10);
}

/// Light snowfall drawn over [child]. Touches pass straight through, and it
/// stays still when the system asks for less motion.
class HolidaySnow extends StatelessWidget {
  const HolidaySnow({super.key, required this.child, this.now});

  final Widget child;

  /// For tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    if (!holidaySnowOn(now)) return child;
    return Stack(
      children: [
        child,
        const Positioned.fill(
          child: IgnorePointer(child: RepaintBoundary(child: _Snowfall())),
        ),
      ],
    );
  }
}

class _Flake {
  _Flake(math.Random r)
    : x = r.nextDouble(),
      phase = r.nextDouble(),
      depth = r.nextDouble(),
      sway = r.nextDouble() * math.pi * 2,
      spin = (r.nextDouble() - .5) * 1.2;
  final double x, phase, depth, sway, spin;
}

class _Snowfall extends StatefulWidget {
  const _Snowfall();

  @override
  State<_Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<_Snowfall>
    with SingleTickerProviderStateMixin {
  final _clock = ValueNotifier<double>(0);
  // Snow drifts slowly, so 30 frames a second looks the same as 60 and
  // halves the drawing work while it's on screen all month.
  late final Ticker _ticker = createTicker((e) {
    final t = e.inMicroseconds / 1e6;
    if (t - _clock.value >= 1 / 30) _clock.value = t;
  });
  static final _flakes = () {
    final r = math.Random(1210);
    return [for (var i = 0; i < 42; i++) _Flake(r)];
  }();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _SnowPainter(_flakes, _clock), size: Size.infinite);
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.flakes, this.clock) : super(repaint: clock);

  final List<_Flake> flakes;
  final ValueNotifier<double> clock;

  static final _fill = Paint()..color = Colors.white.withValues(alpha: .9);
  static final _edge = Paint()
    ..color = const Color(0xFF7FA7C9).withValues(alpha: .45)
    ..style = PaintingStyle.stroke
    ..strokeWidth = .8;
  static final _arm = Paint()
    ..color = Colors.white.withValues(alpha: .85)
    ..strokeCap = StrokeCap.round;
  static final _armEdge = Paint()
    ..color = const Color(0xFF7FA7C9).withValues(alpha: .35)
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value;
    for (final f in flakes) {
      // Nearer flakes are bigger and fall faster.
      final r = 1.4 + f.depth * 3.2;
      final fall = 16 + f.depth * 34; // px per second
      final travel = size.height + 40;
      final y = (f.phase * travel + t * fall) % travel - 20;
      final x =
          f.x * size.width + math.sin(t * .6 + f.sway) * (10 + 14 * f.depth);
      final c = Offset(x, y);
      if (f.depth > .72) {
        // A small six-armed crystal.
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(t * f.spin);
        final len = r * 1.9;
        for (var i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          final tip = Offset(math.cos(a), math.sin(a)) * len;
          canvas.drawLine(Offset.zero, tip, _armEdge..strokeWidth = 2.4);
          canvas.drawLine(Offset.zero, tip, _arm..strokeWidth = 1.3);
        }
        canvas.restore();
      } else {
        canvas.drawCircle(c, r, _fill);
        canvas.drawCircle(c, r, _edge);
      }
    }
  }

  @override
  bool shouldRepaint(_SnowPainter old) => false;
}
