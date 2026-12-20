import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'discipline_vibe.dart';
import 'discipline_worlds.dart';

// A discipline's opening, played over its page the first time it's opened
// in a launch (the website's DisciplineIntro.tsx and worlds/intros.ts): the
// page blurs, the scene plays with its own haptics, then the scene blurs and
// grows away while the page comes clear. A tap skips it.

/// Disciplines whose opening already played since the app started.
final Set<String> _played = {};

/// How long each scene plays before it clears.
int _sceneMs(WorldKind k) => switch (k) {
  WorldKind.atom => 1600, // the campfire is a little shorter
  WorldKind.piano => 3200, // the painting needs a moment to look at
  _ => 2000,
};

const _fadeInMs = 160;
const _clearMs = 1300;

/// Whether opening [disciplineId] should play its scene now.
bool introDue(BuildContext context, String disciplineId, DisciplineVibe vibe) =>
    !MediaQuery.disableAnimationsOf(context) &&
    worldFor(vibe) != WorldKind.emerald &&
    !_played.contains(disciplineId);

/// Haptic beats for each scene, as (ms from the start, tap).
List<(int, HapticTap)> _beats(WorldKind k) {
  switch (k) {
    case WorldKind.rack:
      return [
        (380, HapticTap.medium), // the monitor lands
        (620, HapticTap.light), // the tube switches on
        for (var ms = 760; ms < 1900; ms += 75) (ms, HapticTap.selection),
      ];
    case WorldKind.city:
      return [
        (300, HapticTap.heavy), // the bag lands
        (560, HapticTap.light),
        (720, HapticTap.light),
        (850, HapticTap.light),
        (950, HapticTap.medium),
        (1030, HapticTap.medium),
        (1100, HapticTap.heavy), // it bursts
        (1170, HapticTap.heavy),
        (1420, HapticTap.light), // coins landing
        (1560, HapticTap.light),
        (1680, HapticTap.selection),
        (1790, HapticTap.selection),
      ];
    case WorldKind.helix:
      return [
        (150, HapticTap.selection),
        (380, HapticTap.light),
        (620, HapticTap.light),
        (900, HapticTap.medium), // the brain takes shape
        (1100, HapticTap.light),
        (1300, HapticTap.selection),
        (1480, HapticTap.selection),
        (1660, HapticTap.selection),
      ];
    case WorldKind.temple:
      return [
        (350, HapticTap.selection),
        (700, HapticTap.selection),
        (1150, HapticTap.heavy), // the strike
        (1210, HapticTap.heavy),
        (1330, HapticTap.medium),
        (1450, HapticTap.light),
      ];
    case WorldKind.piano:
      return [
        for (var ms = 150; ms < 1440; ms += 130) (ms, HapticTap.selection),
        for (var ms = 1500; ms < 2560; ms += 210) (ms, HapticTap.light),
        (2620, HapticTap.medium), // the lettering
        (2900, HapticTap.light),
      ];
    case WorldKind.atom:
      return [
        (120, HapticTap.light),
        (260, HapticTap.medium), // it catches
        (420, HapticTap.light),
        (610, HapticTap.selection),
        (800, HapticTap.light),
        (1010, HapticTap.selection),
        (1240, HapticTap.light),
      ];
    case WorldKind.emerald:
      return const [];
  }
}

void _tap(HapticTap t) {
  switch (t) {
    case HapticTap.selection:
      HapticFeedback.selectionClick();
    case HapticTap.light:
      HapticFeedback.lightImpact();
    case HapticTap.medium:
      HapticFeedback.mediumImpact();
    case HapticTap.heavy:
      HapticFeedback.heavyImpact();
  }
}

/// The opening overlay. Put it on top of the discipline page; it calls
/// [onDone] once it has cleared (or was tapped away).
class DisciplineIntro extends StatefulWidget {
  const DisciplineIntro({
    super.key,
    required this.disciplineId,
    required this.vibe,
    required this.onDone,
    this.delay = Duration.zero,
  });

  final String disciplineId;
  final DisciplineVibe vibe;
  final VoidCallback onDone;

  /// How long to wait before the scene starts. By default it starts at
  /// once, while the page's circle reveal is still growing.
  final Duration delay;

  @override
  State<DisciplineIntro> createState() => _DisciplineIntroState();
}

class _DisciplineIntroState extends State<DisciplineIntro>
    with SingleTickerProviderStateMixin {
  late final WorldKind _kind = worldFor(widget.vibe);
  late final int _scene = _sceneMs(_kind);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _scene + _clearMs),
  );
  late final List<(int, HapticTap)> _haptics = _beats(_kind);
  int _nextBeat = 0;
  bool _started = false;
  bool _skipping = false;

  @override
  void initState() {
    super.initState();
    _played.add(widget.disciplineId);
    _c.addListener(_onTick);
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });
    if (widget.delay == Duration.zero) {
      _started = true;
      _c.forward();
    } else {
      Future<void>.delayed(widget.delay, () {
        if (!mounted) return;
        setState(() => _started = true);
        _c.forward();
      });
    }
  }

  void _onTick() {
    if (_skipping) return;
    final ms = _c.value * (_scene + _clearMs);
    while (_nextBeat < _haptics.length && _haptics[_nextBeat].$1 <= ms) {
      _tap(_haptics[_nextBeat].$2);
      _nextBeat++;
    }
  }

  void _skip() {
    if (_skipping) return;
    _skipping = true;
    HapticFeedback.selectionClick();
    final clearFrom = _scene / (_scene + _clearMs);
    if (!_started) {
      widget.onDone();
      return;
    }
    if (_c.value < clearFrom) {
      // Jump to the clearing and let it run quickly.
      _c.value = clearFrom;
      _c.animateTo(
        1,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final ms = _c.value * (_scene + _clearMs);
          final sceneIn = _started ? (ms / _fadeInMs).clamp(0.0, 1.0) : 0.0;
          final clear = Curves.easeInOut.transform(
            ((ms - _scene) / _clearMs).clamp(0, 1),
          );
          final p = (ms / _scene).clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              // The page stays hidden behind the scene, then shows through
              // as the scene clears: the opening first, then the tracks.
              if (clear < 1)
                ColoredBox(
                  color: widget.vibe.background.withValues(alpha: 1 - clear),
                ),
              if (_started && clear < 1)
                Opacity(
                  opacity: (1 - clear) * sceneIn,
                  child: Transform.scale(
                    scale: 1 + .08 * clear,
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: 18 * clear,
                        sigmaY: 18 * clear,
                      ),
                      enabled: clear > 0,
                      child: CustomPaint(
                        painter: IntroPainter(_kind, widget.vibe, p, ms / 1000),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

double _ease(double x) => 1 - math.pow(1 - x.clamp(0, 1), 3).toDouble();
double _easeIn(double x) => math.pow(x.clamp(0, 1), 3).toDouble();
double _seg(double p, double a, double b) => ((p - a) / (b - a)).clamp(0, 1);

final _rand = () {
  final r = math.Random(23);
  return [for (var i = 0; i < 1024; i++) r.nextDouble()];
}();
double _r(int i) => _rand[i % _rand.length];

/// Paints one frame of an opening; public for previews and tests.
class IntroPainter extends CustomPainter {
  IntroPainter(this.kind, this.vibe, this.p, this.t);

  final WorldKind kind;
  final DisciplineVibe vibe;

  /// Scene progress, 0 to 1.
  final double p;

  /// Seconds since the scene started.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * .44);
    final u = math.min(size.width, size.height) * .36;
    switch (kind) {
      case WorldKind.rack:
        _computer(canvas, size, c, u);
      case WorldKind.city:
        _moneyBag(canvas, size, c, u);
      case WorldKind.helix:
        _brain(canvas, size, c, u);
      case WorldKind.temple:
        _gavel(canvas, size, c, u);
      case WorldKind.piano:
        _studio(canvas, size, c, u);
      case WorldKind.atom:
        _campfire(canvas, size, c, u);
      case WorldKind.emerald:
        break;
    }
  }

  void _glow(Canvas canvas, Offset at, double r, Color color, double alpha) {
    canvas.drawCircle(
      at,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: at, radius: r)),
    );
  }

  // ---- TechVerse: a computer writing code ----------------------------------

  static const _code = [
    "import { Summit } from '@emerald/summit';",
    '',
    "const techverse = new Discipline('TechVerse');",
    'for (const track of techverse.tracks) {',
    '  await track.open({ seats: track.capacity });',
    r'  console.log(`${track.name} is ready`);',
    '}',
    '',
    'function build(idea: Idea): Prototype {',
    '  const model = train(idea.data, { epochs: 12 });',
    "  return deploy(model, { to: 'robot' });",
    '}',
    '',
    "robot.on('sensor', (d) => robot.move(d.x, d.y));",
    'cad.extrude(sketch, 24).fillet(2);',
    '// build passed: 0 errors, 128 tests',
  ];

  void _computer(Canvas canvas, Size size, Offset c, double u) {
    final rise = _ease(_seg(p, 0, .2));
    final turn = _ease(_seg(p, .05, .35));
    final sc = Scene3D(
      center: c,
      scale: u * 1.05,
      yaw: .95 * (1 - turn) + .12 * turn,
      pitch: -.16,
      distance: 5 - .9 * _ease(_seg(p, .3, 1)),
    );
    final y = -1.6 * (1 - rise);
    const frame = Color(0xFF1A1E27);
    _glow(canvas, sc.project(V3(0, y - .7, 0)), u * .9, Colors.black, .5);
    sc.box(V3(0, y - .78, .12), const V3(.42, .03, .26), frame);
    sc.box(V3(0, y - .58, .14), const V3(.07, .2, .04), frame);
    sc.box(V3(0, y, 0), const V3(.82, .5, .05), frame);
    sc.paint(canvas);

    final tl = sc.project(V3(-.76, y + .44, -.052));
    final tr = sc.project(V3(.76, y + .44, -.052));
    final bl = sc.project(V3(-.76, y - .44, -.052));
    const w = 380.0, h = 220.0;
    final a = (tr - tl) / w, b = (bl - tl) / h;
    canvas.save();
    canvas.transform(
      Float64List.fromList([
        a.dx, a.dy, 0, 0, b.dx, b.dy, 0, 0, 0, 0, 1, 0, tl.dx, tl.dy, 0, 1, //
      ]),
    );
    canvas.clipRect(const Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, w, h),
      Paint()..color = const Color(0xFF070A10),
    );
    // Old-tube switch-on: a bright line that opens up.
    final on = _seg(p, .22, .34);
    if (on > 0) {
      final open = _ease(on);
      final band = h * open;
      canvas.drawRect(
        Rect.fromCenter(
          center: const Offset(w / 2, h / 2),
          width: w * (.2 + .8 * _ease(_seg(on, 0, .4))),
          height: math.max(2, band),
        ),
        Paint()
          ..color = Color.lerp(
            Colors.white,
            const Color(0xFF0B1420),
            _seg(on, .3, 1),
          )!,
      );
    }
    if (p > .34) {
      final total = _code.fold<int>(0, (n, l) => n + l.length + 1);
      final shown = (total * _seg(p, .36, .97)).floor();
      const lineH = 13.0, maxLines = 15;
      final lines = <String>[];
      var left = shown;
      for (final l in _code) {
        if (left <= 0) break;
        lines.add(l.substring(0, math.min(l.length, left)));
        left -= l.length + 1;
      }
      final scroll = math.max(0, lines.length - maxLines);
      for (var i = scroll; i < lines.length; i++) {
        final l = lines[i];
        final color = l.trimLeft().startsWith('//')
            ? const Color(0xFF6B7A90)
            : (l.contains('const') ||
                      l.contains('function') ||
                      l.contains('for')
                  ? vibe.accent
                  : const Color(0xFFD7E2F0));
        final tp = TextPainter(
          text: TextSpan(
            text: l,
            style: TextStyle(
              fontFamily: 'Menlo',
              fontFamilyFallback: const ['Courier', 'monospace'],
              fontSize: 9.5,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final ly = 10 + (i - scroll) * lineH;
        tp.paint(canvas, Offset(12, ly));
        if (i == lines.length - 1 && (t * 4).floor().isEven) {
          canvas.drawRect(
            Rect.fromLTWH(12 + tp.width + 1, ly + 1, 6, 11),
            Paint()..color = vibe.accent,
          );
        }
        tp.dispose();
      }
      // Scanlines.
      final scan = Paint()..color = Colors.black.withValues(alpha: .18);
      for (var sy = 0.0; sy < h; sy += 3) {
        canvas.drawRect(Rect.fromLTWH(0, sy, w, 1), scan);
      }
    }
    canvas.restore();
    if (on > 0) {
      _glow(
        canvas,
        sc.project(V3(0, y, -.1)),
        u * 1.3,
        vibe.accent,
        .12 * _seg(on, .3, 1),
      );
    }
  }

  // ---- VentureVerse: a bag of money ----------------------------------------

  void _moneyBag(Canvas canvas, Size size, Offset c, double u) {
    const burst = .55;
    final ground = c.dy + u * .78;
    final drop = _easeIn(_seg(p, 0, .15));
    final landT = _seg(p, .15, .26);
    final squash = landT > 0 ? math.sin(landT * math.pi) * .22 : 0.0;
    final swell = _seg(p, .26, burst);
    final rumble = swell * swell;
    final shake = Offset(
      math.sin(t * 70) * u * .03 * rumble,
      math.cos(t * 53) * u * .015 * rumble,
    );
    final sx = (1 + squash * .9) * (1 + .22 * swell);
    final sy = (1 - squash) * (1 + .26 * swell);
    final base = Offset(c.dx, ground - (1 - drop) * size.height * .7) + shake;

    // Shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx, ground + 4),
        width: u * 1.2 * (.4 + .6 * drop),
        height: u * .16,
      ),
      Paint()..color = Colors.black.withValues(alpha: .35 * drop),
    );

    if (p < burst) {
      canvas.save();
      canvas.translate(base.dx, base.dy);
      canvas.scale(sx, sy);
      _drawBag(canvas, u);
      canvas.restore();
    } else {
      final b = _seg(p, burst, 1);
      final origin = Offset(c.dx, ground - u * .55);
      // Flash.
      _glow(
        canvas,
        origin,
        u * (1 + 2.5 * b),
        const Color(0xFFFFF1B8),
        .9 * (1 - _seg(b, 0, .35)),
      );
      final g = u * 3.2; // gravity in px per second squared, roughly
      final secs = b * (1 - burst) * 2.0;
      // Burlap scraps.
      for (var i = 0; i < 14; i++) {
        final a = _r(i) * math.pi * 2;
        final v = u * (1.2 + _r(i + 20) * 1.6);
        final pos =
            origin +
            Offset(
              math.cos(a) * v * secs,
              math.sin(a) * v * secs - u * .3 * secs + .5 * g * secs * secs,
            );
        canvas.save();
        canvas.translate(pos.dx, math.min(pos.dy, ground));
        canvas.rotate(secs * (4 + _r(i + 40) * 8));
        final s = u * (.06 + _r(i + 60) * .07);
        canvas.drawPath(
          Path()
            ..moveTo(-s, -s * .6)
            ..lineTo(s, -s * .3)
            ..lineTo(s * .2, s * .8)
            ..close(),
          Paint()..color = const Color(0xFF9C7448),
        );
        canvas.restore();
      }
      // Bills flutter down.
      for (var i = 0; i < 12; i++) {
        final a = -math.pi / 2 + (_r(i + 80) - .5) * 2.4;
        final v = u * (2 + _r(i + 100) * 1.6);
        final fall = secs * secs * g * .18;
        final pos =
            origin +
            Offset(
              math.cos(a) * v * secs * .8 + math.sin(t * 3 + i) * u * .12,
              math.sin(a) * v * secs * .9 + fall,
            );
        canvas.save();
        canvas.translate(pos.dx, math.min(pos.dy, ground - 2));
        canvas.rotate(math.sin(t * 4 + i) * .9);
        final flip = math.cos(t * 6 + i * 1.3);
        canvas.scale(1, .35 + .65 * flip.abs());
        final r = Rect.fromCenter(
          center: Offset.zero,
          width: u * .34,
          height: u * .16,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(2)),
          Paint()..color = const Color(0xFF7DBE7A),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(r.deflate(3), const Radius.circular(2)),
          Paint()
            ..color = const Color(0xFF2E6B3A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        canvas.drawCircle(
          Offset.zero,
          u * .045,
          Paint()..color = const Color(0xFF2E6B3A).withValues(alpha: .8),
        );
        canvas.restore();
      }
      // Coins rain and settle.
      for (var i = 0; i < 22; i++) {
        final a = -math.pi / 2 + (_r(i + 140) - .5) * 2.8;
        final v = u * (2.4 + _r(i + 160) * 2.6);
        var x = origin.dx + math.cos(a) * v * secs * .7;
        var y = origin.dy + math.sin(a) * v * secs + .5 * g * secs * secs;
        final rest = ground - u * .02 - _r(i + 180) * u * .06;
        final landed = y >= rest;
        if (landed) y = rest;
        x = x.clamp(-20, size.width + 20);
        final spin = landed ? 1.0 : math.cos(t * 14 + i).abs();
        final r = u * .06;
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, y),
            width: r * 2 * (.15 + .85 * spin),
            height: r * 2 * (landed ? .45 : 1),
          ),
          Paint()..color = const Color(0xFFE2B43B),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, y),
            width: r * 1.3 * (.15 + .85 * spin),
            height: r * 1.3 * (landed ? .45 : 1),
          ),
          Paint()
            ..color = const Color(0xFFFFE08A)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }
  }

  void _drawBag(Canvas canvas, double u) {
    // Drawn with its base at (0, 0), growing upward.
    final body = Path()
      ..moveTo(-u * .12, -u * .78)
      ..cubicTo(-u * .55, -u * .62, -u * .62, -u * .12, -u * .42, -u * .02)
      ..quadraticBezierTo(0, u * .05, u * .42, -u * .02)
      ..cubicTo(u * .62, -u * .12, u * .55, -u * .62, u * .12, -u * .78)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.35, -.3),
          colors: [Color(0xFFD9B27C), Color(0xFFA57A47), Color(0xFF6E4E2B)],
          stops: [0, .55, 1],
        ).createShader(Rect.fromLTRB(-u * .62, -u * .8, u * .62, u * .05)),
    );
    // Burlap weave.
    final weave = Paint()
      ..color = const Color(0xFF5D4123).withValues(alpha: .18)
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipPath(body);
    for (var x = -u * .6; x < u * .6; x += 5) {
      canvas.drawLine(Offset(x, -u * .8), Offset(x + u * .1, u * .05), weave);
    }
    for (var y = -u * .8; y < u * .05; y += 5) {
      canvas.drawLine(Offset(-u * .6, y), Offset(u * .6, y - u * .05), weave);
    }
    canvas.restore();
    // Neck, rope and the top flare.
    canvas.drawPath(
      Path()
        ..moveTo(-u * .12, -u * .78)
        ..lineTo(-u * .2, -u * .95)
        ..quadraticBezierTo(0, -u * 1.02, u * .2, -u * .95)
        ..lineTo(u * .12, -u * .78)
        ..close(),
      Paint()..color = const Color(0xFFB68A55),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(0, -u * .78),
          width: u * .3,
          height: u * .06,
        ),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFF8A2E2E),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: r'$',
        style: TextStyle(
          fontSize: u * .42,
          fontWeight: FontWeight.w900,
          color: const Color(0xFF3B6E3A).withValues(alpha: .9),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(-tp.width / 2, -u * .42 - tp.height / 2));
    tp.dispose();
  }

  // ---- BioSphere: a brain taking shape -------------------------------------

  /// A point inside a side-view brain (front to the left), in units.
  Offset _brainPoint(int i) {
    // Rejection sample against a rounded cerebrum and a small cerebellum.
    for (var k = 0; k < 12; k++) {
      final x = _r(i * 7 + k * 3) * 2 - 1;
      final y = _r(i * 11 + k * 5 + 1) * 1.6 - .9;
      final cer = (x * x) / 1 + ((y + .08) * (y + .08)) / (.62 * .62);
      final flat = y < .38 || x.abs() < .7;
      if (cer <= 1 && flat) return Offset(x, y);
      final cb =
          ((x - .45) * (x - .45)) / (.32 * .32) +
          ((y - .5) * (y - .5)) / (.2 * .2);
      if (cb <= 1) return Offset(x, y);
    }
    return Offset.zero;
  }

  void _brain(Canvas canvas, Size size, Offset c, double u) {
    final gather = Curves.easeInOutCubic.transform(_seg(p, 0, .5));
    final fill = _seg(p, .42, .7);
    final light = _seg(p, .6, .85);
    final turn = t * .5;
    _glow(canvas, c, u * 1.6, vibe.accent, .12 + .18 * light);
    // The filled brain.
    if (fill > 0) {
      final outline = Path();
      for (var i = 0; i <= 72; i++) {
        final a = i / 72 * math.pi * 2;
        final bump = 1 + .045 * math.sin(a * 11) + .03 * math.sin(a * 5 + 1);
        var y = math.sin(a) * .62 * bump - .08;
        if (y > .3) y = .3 + (y - .3) * .35; // flatter underside
        final pt = c + Offset(math.cos(a) * bump * u, y * u);
        i == 0 ? outline.moveTo(pt.dx, pt.dy) : outline.lineTo(pt.dx, pt.dy);
      }
      outline.close();
      final cb = Path()
        ..addOval(
          Rect.fromCenter(
            center: c.translate(u * .45, u * .5),
            width: u * .64,
            height: u * .4,
          ),
        );
      canvas.drawPath(
        cb,
        Paint()
          ..color = Color.lerp(
            vibe.surface,
            vibe.accent2,
            .5,
          )!.withValues(alpha: fill),
      );
      canvas.drawPath(
        outline,
        Paint()
          ..shader =
              RadialGradient(
                center: const Alignment(-.3, -.4),
                colors: [
                  Color.lerp(
                    vibe.accent,
                    Colors.white,
                    .35,
                  )!.withValues(alpha: .9 * fill),
                  vibe.accent.withValues(alpha: .7 * fill),
                  Color.lerp(
                    vibe.accent2,
                    Colors.black,
                    .3,
                  )!.withValues(alpha: .8 * fill),
                ],
              ).createShader(
                Rect.fromCenter(center: c, width: u * 2, height: u * 1.3),
              ),
      );
      // Folds.
      final fold = Paint()
        ..color = Color.lerp(
          vibe.background,
          vibe.accent2,
          .3,
        )!.withValues(alpha: .55 * fill)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.save();
      canvas.clipPath(outline);
      for (var k = 0; k < 34; k++) {
        final o = _brainPoint(k + 700);
        final start = c + Offset(o.dx * u, o.dy * u);
        final a0 = _r(k + 800) * math.pi * 2;
        final len = u * (.18 + _r(k + 850) * .22);
        final path = Path()..moveTo(start.dx, start.dy);
        for (var j = 1; j <= 8; j++) {
          final f = j / 8;
          final a = a0 + math.sin(f * math.pi * 2 + k) * 1.4;
          final pt =
              start +
              Offset(math.cos(a0) * len * f, math.sin(a0) * len * f) +
              Offset(math.cos(a + 1.57), math.sin(a + 1.57)) * u * .035;
          path.lineTo(pt.dx, pt.dy);
        }
        canvas.drawPath(path, fold);
      }
      final fissure = Path()
        ..moveTo(c.dx - u * .55, c.dy + u * .12)
        ..quadraticBezierTo(
          c.dx - u * .05,
          c.dy - u * .02,
          c.dx + u * .55,
          c.dy + u * .22,
        );
      canvas.drawPath(fissure, fold..strokeWidth = 3.4);
      canvas.restore();
      // Neurons lighting up.
      for (var i = 0; i < 18; i++) {
        final q = _brainPoint(i + 500);
        final blink = .5 + .5 * math.sin(t * 9 + i * 1.9);
        final at = c + Offset(q.dx * u, q.dy * u);
        _glow(canvas, at, u * .12, Colors.white, .5 * light * blink);
      }
    }
    // Motes gathering.
    final motes = 240;
    final dot = Paint();
    for (var i = 0; i < motes; i++) {
      final target = _brainPoint(i);
      final a = _r(i + 300) * math.pi * 2;
      final e = _r(i + 600) * 2 - 1;
      final rad = 1.6 + _r(i + 900) * 1.2;
      final start = Offset(math.cos(a) * math.sqrt(1 - e * e) * rad, e * rad);
      final wobble = Offset(math.cos(turn + i), math.sin(turn * 1.3 + i)) * .05;
      final pos = Offset.lerp(start, target, gather)! + wobble * (1 - gather);
      final alpha = (.85 * (1 - fill * .7)).clamp(0.0, 1.0);
      canvas.drawCircle(
        c + pos * u,
        1.2 + _r(i + 1200) * 1.4,
        dot
          ..color = (i.isEven ? vibe.accent : Colors.white).withValues(
            alpha: alpha,
          ),
      );
    }
    // Ribbons drawing themselves around it.
    final ribbons = _seg(p, .58, 1);
    if (ribbons > 0) {
      for (var k = 0; k < 3; k++) {
        final tilt = -.5 + k * .5;
        final rect = Rect.fromCenter(
          center: c,
          width: u * (2.5 + k * .2),
          height: u * (.7 + k * .15),
        );
        final sweep = math.pi * 2 * _ease(_seg(ribbons, k * .12, .7 + k * .1));
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(tilt + t * .2 * (k.isEven ? 1 : -1));
        canvas.translate(-c.dx, -c.dy);
        canvas.drawArc(
          rect,
          -math.pi / 2,
          sweep,
          false,
          Paint()
            ..color = (k == 1 ? vibe.accent2 : vibe.accent).withValues(
              alpha: .7,
            )
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round,
        );
        canvas.restore();
      }
    }
  }

  // ---- CivicVerse: a gavel strike ------------------------------------------

  void _gavel(Canvas canvas, Size size, Offset c, double u) {
    const strike = .575;
    final hit = _seg(p, strike, strike + .25);
    final shakeAmt = hit > 0 ? (1 - hit) * (1 - hit) : 0.0;
    final shake = Offset(
      math.sin(t * 90) * u * .05 * shakeAmt,
      math.cos(t * 77) * u * .04 * shakeAmt,
    );
    canvas.save();
    canvas.translate(shake.dx, shake.dy);

    final benchTop = c.dy + u * .45;
    // Bench.
    final bench = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        c.dx - u * 1.5,
        benchTop,
        c.dx + u * 1.5,
        benchTop + u * .22,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      bench,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF7A4E2C), Color(0xFF4A2D17)],
        ).createShader(bench.outerRect),
    );
    canvas.drawRect(
      Rect.fromLTRB(
        c.dx - u * 1.5,
        benchTop - u * .14,
        c.dx + u * 1.5,
        benchTop + 1,
      ),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF5E3B21), Color(0xFF7A4E2C)],
        ).createShader(Rect.fromLTRB(0, benchTop - u * .14, 1, benchTop)),
    );
    // The ring thrown across the wood.
    if (hit > 0) {
      final ring = _ease(hit);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(c.dx, benchTop - u * .07),
          width: u * (.6 + 2.6 * ring),
          height: u * (.12 + .5 * ring),
        ),
        Paint()
          ..color = const Color(0xFFF5D79B).withValues(alpha: .7 * (1 - ring))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - ring) + .5,
      );
    }
    // Sound block.
    final blockTop = benchTop - u * .22;
    canvas.drawRect(
      Rect.fromLTRB(
        c.dx - u * .34,
        blockTop,
        c.dx + u * .34,
        benchTop - u * .07,
      ),
      Paint()..color = const Color(0xFF3E2614),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx, blockTop),
        width: u * .68,
        height: u * .16,
      ),
      Paint()..color = const Color(0xFF5B3A21),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx, benchTop - u * .07),
        width: u * .68,
        height: u * .16,
      ),
      Paint()
        ..color = const Color(0xFF3E2614)
        ..blendMode = BlendMode.srcOver,
    );

    // The gavel swings around a pivot at the end of its handle.
    double angle;
    if (p < .45) {
      angle = 1.05 * _ease(_seg(p, .05, .45));
    } else if (p < .52) {
      angle = 1.05 + .12 * _ease(_seg(p, .45, .52));
    } else if (p < strike) {
      angle = 1.17 * (1 - _easeIn(_seg(p, .52, strike)));
    } else {
      final b = _seg(p, strike, strike + .12);
      angle = .16 * math.sin(b * math.pi) * (1 - b);
    }
    final pivot = Offset(c.dx + u * 1.05, blockTop - u * .26);
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(angle);
    // Handle.
    final handle = RRect.fromRectAndRadius(
      Rect.fromLTRB(-u * 1.0, -u * .05, 0, u * .05),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      handle,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8A5A33), Color(0xFF4A2D17)],
        ).createShader(handle.outerRect),
    );
    // Head.
    final head = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(-u * 1.05, -u * .02),
        width: u * .3,
        height: u * .56,
      ),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      head,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF4A2D17), Color(0xFF7A4E2C), Color(0xFF3E2614)],
        ).createShader(head.outerRect),
    );
    for (final dy in [-.18, .14]) {
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(-u * 1.05, u * dy),
          width: u * .31,
          height: u * .05,
        ),
        Paint()..color = const Color(0xFFD4AF5A),
      );
    }
    canvas.restore();

    // Flash and dust at the strike.
    if (hit > 0) {
      final strikeAt = Offset(c.dx, blockTop);
      _glow(
        canvas,
        strikeAt,
        u * (.4 + 1.6 * hit),
        Colors.white,
        .8 * (1 - _seg(hit, 0, .4)),
      );
      for (var i = 0; i < 26; i++) {
        final a = math.pi + _r(i + 40) * math.pi;
        final v = u * (.4 + _r(i + 70) * 1.3);
        final d = _ease(hit);
        final pos =
            strikeAt +
            Offset(
              math.cos(a) * v * d,
              math.sin(a) * v * d * .6 + u * .5 * hit * hit,
            );
        canvas.drawCircle(
          pos,
          1 + _r(i + 90) * 2.2,
          Paint()
            ..color = const Color(0xFFE8D8B8).withValues(alpha: .7 * (1 - hit)),
        );
      }
    }
    canvas.restore();
  }

  // ---- ImagineX: a painting of Emerald High's entrance ---------------------

  static const _photoW = 1096.0, _photoH = 806.0;

  static final List<List<Offset>> _schoolLines = () {
    List<Offset> l(List<List<num>> pts) => [
      for (final q in pts) Offset(q[0].toDouble(), q[1].toDouble()),
    ];
    final lines = <List<Offset>>[
      l([
        [345, 350],
        [855, 35],
        [1050, 290],
      ]),
      l([
        [345, 350],
        [356, 372],
        [866, 62],
        [855, 35],
      ]),
      l([
        [866, 62],
        [1050, 305],
        [1050, 290],
      ]),
      l([
        [860, 185],
        [955, 300],
      ]),
      l([
        [430, 392],
        [870, 215],
      ]),
      l([
        [860, 185],
        [870, 215],
      ]),
      l([
        [430, 392],
        [440, 470],
        [900, 412],
        [870, 215],
      ]),
      l([
        [870, 215],
        [955, 300],
        [968, 450],
        [900, 412],
      ]),
    ];
    for (var i = 1; i < 6; i++) {
      final y0 = 440 + i * 6;
      lines.add(
        l([
          [445, y0],
          [895, y0 - 52 - i * 2],
        ]),
      );
    }
    lines.addAll([
      l([
        [436, 640],
        [598, 640],
        [598, 806],
      ]),
      l([
        [598, 562],
        [980, 460],
        [1030, 806],
      ]),
      l([
        [598, 562],
        [600, 806],
      ]),
      l([
        [668, 692],
        [830, 692],
        [830, 776],
        [668, 776],
        [668, 692],
      ]),
      l([
        [750, 692],
        [750, 776],
      ]),
      l([
        [968, 450],
        [1096, 470],
      ]),
      l([
        [955, 300],
        [1040, 330],
        [1096, 318],
      ]),
      l([
        [0, 600],
        [30, 585],
        [95, 575],
        [95, 806],
      ]),
      l([
        [30, 585],
        [30, 806],
      ]),
      l([
        [0, 800],
        [1096, 800],
      ]),
    ]);
    return lines;
  }();

  static final List<List<Offset>> _schoolFront = [
    for (final pts in const [
      [
        [0, 450],
        [228, 318],
        [680, 462],
        [680, 530],
        [228, 408],
        [0, 540],
      ],
      [
        [228, 318],
        [228, 408],
      ],
      [
        [0, 600],
        [200, 505],
        [610, 560],
        [680, 530],
      ],
      [
        [185, 512],
        [185, 806],
      ],
      [
        [222, 508],
        [222, 806],
      ],
      [
        [305, 519],
        [305, 806],
      ],
      [
        [340, 524],
        [340, 806],
      ],
      [
        [402, 532],
        [402, 806],
      ],
      [
        [436, 537],
        [436, 806],
      ],
    ])
      [for (final q in pts) Offset(q[0].toDouble(), q[1].toDouble())],
  ];

  static final List<(Color, List<Offset>, bool)> _washes = [
    for (final (color, pts, front) in const [
      (
        0xFF8FC3EE,
        [
          [0, 0],
          [1096, 0],
          [1096, 806],
          [0, 806],
        ],
        false,
      ),
      (
        0xFFE4E5E8,
        [
          [345, 350],
          [855, 35],
          [866, 62],
          [356, 372],
        ],
        false,
      ),
      (
        0xFFD2D3D7,
        [
          [855, 35],
          [1050, 290],
          [1050, 305],
          [866, 62],
        ],
        false,
      ),
      (
        0xFF55575E,
        [
          [866, 62],
          [1050, 305],
          [1040, 330],
          [955, 300],
          [860, 185],
        ],
        false,
      ),
      (
        0xFFF2F2F4,
        [
          [356, 372],
          [866, 62],
          [860, 185],
          [870, 215],
          [430, 392],
        ],
        false,
      ),
      (
        0xFFA9A9AE,
        [
          [430, 392],
          [870, 215],
          [900, 412],
          [440, 470],
        ],
        false,
      ),
      (
        0xFF84848C,
        [
          [860, 185],
          [955, 300],
          [968, 450],
          [900, 412],
          [870, 215],
        ],
        false,
      ),
      (
        0xFFECEBE7,
        [
          [0, 600],
          [200, 505],
          [610, 560],
          [598, 562],
          [600, 806],
          [0, 806],
        ],
        false,
      ),
      (
        0xFFF1F1F3,
        [
          [440, 470],
          [900, 412],
          [968, 450],
          [980, 460],
          [598, 562],
          [610, 560],
          [680, 530],
          [680, 462],
        ],
        false,
      ),
      (
        0xFFD9D9DC,
        [
          [955, 300],
          [1040, 330],
          [1050, 305],
          [1050, 290],
          [1096, 296],
          [1096, 806],
          [1030, 806],
          [980, 460],
          [968, 450],
        ],
        false,
      ),
      (
        0xFF3F9C4D,
        [
          [30, 585],
          [62, 580],
          [62, 806],
          [30, 806],
        ],
        false,
      ),
      (
        0xFF3E4A57,
        [
          [436, 640],
          [598, 640],
          [598, 806],
          [436, 806],
        ],
        false,
      ),
      (
        0xFFA6D75A,
        [
          [598, 562],
          [980, 460],
          [1030, 806],
          [600, 806],
        ],
        false,
      ),
      (
        0xFF3E4A57,
        [
          [668, 692],
          [830, 692],
          [830, 776],
          [668, 776],
        ],
        false,
      ),
      (
        0xFFC9CACD,
        [
          [0, 450],
          [228, 318],
          [228, 408],
          [0, 540],
        ],
        true,
      ),
      (
        0xFF7C7E84,
        [
          [0, 540],
          [228, 408],
          [680, 530],
          [610, 560],
          [200, 505],
          [0, 600],
        ],
        true,
      ),
      (
        0xFF5C5E64,
        [
          [228, 318],
          [680, 462],
          [680, 530],
          [228, 408],
        ],
        true,
      ),
      (
        0xFFD7D2C9,
        [
          [185, 512],
          [222, 508],
          [222, 806],
          [185, 806],
        ],
        true,
      ),
      (
        0xFFD7D2C9,
        [
          [305, 519],
          [340, 524],
          [340, 806],
          [305, 806],
        ],
        true,
      ),
      (
        0xFFD7D2C9,
        [
          [402, 532],
          [436, 537],
          [436, 806],
          [402, 806],
        ],
        true,
      ),
    ])
      (
        Color(color),
        [for (final q in pts) Offset(q[0].toDouble(), q[1].toDouble())],
        front,
      ),
  ];

  static double _length(List<Offset> pts) {
    var n = 0.0;
    for (var i = 1; i < pts.length; i++) {
      n += (pts[i] - pts[i - 1]).distance;
    }
    return n;
  }

  /// Draws the first [f] of a polyline; returns where the pencil is.
  static Offset? _partial(
    Canvas canvas,
    List<Offset> pts,
    double f,
    Paint paint,
  ) {
    if (f <= 0) return null;
    final total = _length(pts) * f;
    var left = total;
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    var tip = pts[0];
    for (var i = 1; i < pts.length; i++) {
      final d = (pts[i] - pts[i - 1]).distance;
      if (left >= d) {
        path.lineTo(pts[i].dx, pts[i].dy);
        tip = pts[i];
        left -= d;
      } else {
        tip = Offset.lerp(pts[i - 1], pts[i], left / d)!;
        path.lineTo(tip.dx, tip.dy);
        break;
      }
    }
    canvas.drawPath(path, paint);
    return tip;
  }

  void _studio(Canvas canvas, Size size, Offset c, double u) {
    // Easel.
    final legs = Paint()
      ..color = const Color(0xFF8A5A33)
      ..strokeWidth = u * .05
      ..strokeCap = StrokeCap.round;
    final cw = math.min(size.width * .86, u * 2.5);
    final ch = cw * _photoH / _photoW;
    final rect = Rect.fromCenter(center: c, width: cw, height: ch);
    canvas.drawLine(
      Offset(c.dx, rect.top - u * .2),
      Offset(c.dx - cw * .4, rect.bottom + u * .9),
      legs,
    );
    canvas.drawLine(
      Offset(c.dx, rect.top - u * .2),
      Offset(c.dx + cw * .4, rect.bottom + u * .9),
      legs,
    );
    canvas.drawLine(
      Offset(c.dx, rect.top - u * .2),
      Offset(c.dx, rect.bottom + u * .7),
      legs,
    );
    canvas.drawLine(
      Offset(rect.left - 6, rect.bottom + 6),
      Offset(rect.right + 6, rect.bottom + 6),
      legs..strokeWidth = u * .06,
    );
    // Canvas with a soft shadow.
    canvas.drawRect(
      rect.shift(const Offset(4, 6)),
      Paint()
        ..color = Colors.black.withValues(alpha: .35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawRect(rect, Paint()..color = const Color(0xFFFBF8F1));

    final pencil = _seg(p, .02, .42);
    final wash = _seg(p, .42, .78);
    final letters = _seg(p, .78, .9);

    canvas.save();
    canvas.clipRect(rect);
    canvas.translate(rect.left, rect.top);
    canvas.scale(cw / _photoW, ch / _photoH);
    Offset? brush;

    // Washes under the lines, one after another, soft at first.
    final back = _washes.where((w) => !w.$3).toList();
    final front = _washes.where((w) => w.$3).toList();
    void paintWashes(
      List<(Color, List<Offset>, bool)> list,
      double from,
      double to,
    ) {
      for (var i = 0; i < list.length; i++) {
        final a = _seg(
          wash,
          from + (to - from) * i / list.length,
          from + (to - from) * (i + 1) / list.length,
        );
        if (a <= 0) continue;
        final (color, pts, _) = list[i];
        canvas.drawPath(
          Path()..addPolygon(pts, true),
          Paint()..color = color.withValues(alpha: .9 * a),
        );
        if (a < 1) {
          var cx = 0.0, cy = 0.0;
          for (final q in pts) {
            cx += q.dx;
            cy += q.dy;
          }
          brush = Offset(cx / pts.length, cy / pts.length);
        }
      }
    }

    paintWashes(back, 0, .75);
    final line = Paint()
      ..color = const Color(0xFF3B3B42).withValues(alpha: .85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final all = [..._schoolLines, ..._schoolFront];
    final perLine = 1 / all.length;
    for (var i = 0; i < _schoolLines.length; i++) {
      final f = _seg(pencil, i * perLine, (i + 1) * perLine);
      final tip = _partial(canvas, _schoolLines[i], f, line);
      if (tip != null && f < 1) brush = tip;
    }
    paintWashes(front, .75, 1);
    for (var i = 0; i < _schoolFront.length; i++) {
      final k = _schoolLines.length + i;
      final f = _seg(pencil, k * perLine, (k + 1) * perLine);
      final tip = _partial(canvas, _schoolFront[i], f, line);
      if (tip != null && f < 1) brush = tip;
    }
    // Lettering.
    if (letters > 0) {
      // Letters [text] along the band from [from] to [to], shrunk to fit
      // inside it and centred, so it never runs off the band's end.
      void sign(String text, Offset from, Offset to, Color color) {
        final shown = (text.length * letters).ceil();
        TextPainter painter(String s) => TextPainter(
          text: TextSpan(
            text: s,
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: 2,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final full = painter(text);
        final length = (to - from).distance;
        final fit = math.min(1.0, length * .92 / full.width);
        final start = (length - full.width * fit) / 2;
        full.dispose();
        final tp = painter(text.substring(0, shown));
        canvas.save();
        canvas.translate(from.dx, from.dy);
        canvas.rotate((to - from).direction);
        canvas.translate(start, 0);
        canvas.scale(fit);
        tp.paint(canvas, Offset(0, -tp.height / 2));
        canvas.restore();
        if (letters < 1) {
          final along = (start + tp.width * fit) / length;
          brush = from + (to - from) * along;
        }
        tp.dispose();
      }

      sign(
        'EMERALD HIGH SCHOOL',
        const Offset(282, 362),
        const Offset(655, 486),
        const Color(0xFFE8EEF4),
      );
      sign(
        'ADMINISTRATION',
        const Offset(650, 612),
        const Offset(930, 612),
        Colors.white,
      );
    }
    canvas.restore();

    // The brush follows whatever is being drawn.
    final b = brush;
    if (b != null && p < .92) {
      final at = Offset(
        rect.left + b.dx * cw / _photoW,
        rect.top + b.dy * ch / _photoH,
      );
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(-.7 + math.sin(t * 9) * .08);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-u * .02, -u * .62, u * .04, u * .5),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFFB0412E),
      );
      canvas.drawRect(
        Rect.fromLTWH(-u * .025, -u * .14, u * .05, u * .06),
        Paint()..color = const Color(0xFFC9CED6),
      );
      canvas.drawPath(
        Path()
          ..moveTo(-u * .025, -u * .08)
          ..quadraticBezierTo(0, u * .02, u * .025, -u * .08)
          ..close(),
        Paint()
          ..color = wash > 0 && wash < 1
              ? vibe.accent
              : const Color(0xFF3B3B42),
      );
      canvas.restore();
    }
  }

  // ---- NovaSphere: a campfire ----------------------------------------------

  void _campfire(Canvas canvas, Size size, Offset c, double u) {
    final ground = c.dy + u * .55;
    final catchUp = _ease(_seg(p, .05, .35));
    final flicker = .85 + .15 * math.sin(t * 23) * math.sin(t * 7.3);
    // Firelight on the ground.
    _glow(
      canvas,
      Offset(c.dx, ground - u * .2),
      u * 2.2 * flicker,
      const Color(0xFFFF8A3D),
      .32 * catchUp,
    );
    // Smoke rising and drifting.
    for (var i = 0; i < 16; i++) {
      final life = (t * .45 + _r(i + 10)) % 1.0;
      final appear = _seg(p, .2, .5);
      final pos = Offset(
        c.dx + math.sin(life * 3 + i) * u * .2 + life * u * .7,
        ground - u * .7 - life * u * 2.2,
      );
      canvas.drawCircle(
        pos,
        u * (.12 + life * .35),
        Paint()
          ..color = const Color(0xFF8B8F99)
              .withValues(alpha: .16 * (1 - life) * appear)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * .08),
      );
    }
    // Stones.
    for (var i = 0; i < 11; i++) {
      final a = i / 11 * math.pi * 2;
      final pos = Offset(
        c.dx + math.cos(a) * u * .78,
        ground + math.sin(a) * u * .2,
      );
      final r = u * (.11 + _r(i + 30) * .05);
      final lit = math.sin(a) < 0 ? .6 : 1.0;
      canvas.drawOval(
        Rect.fromCenter(center: pos, width: r * 2.2, height: r * 1.5),
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, -.6),
            colors: [
              Color.lerp(
                const Color(0xFF6E6A66),
                const Color(0xFFFFB36B),
                .35 * catchUp * flicker * lit,
              )!,
              const Color(0xFF34302D),
            ],
          ).createShader(Rect.fromCircle(center: pos, radius: r * 1.2)),
      );
    }
    // Coals.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx, ground),
        width: u * 1.1,
        height: u * .26,
      ),
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Color.lerp(
                  const Color(0xFF3A1A0E),
                  const Color(0xFFFF6A1A),
                  catchUp * flicker,
                )!,
                const Color(0xFF1A0D08),
              ],
            ).createShader(
              Rect.fromCenter(
                center: Offset(c.dx, ground),
                width: u * 1.1,
                height: u * .26,
              ),
            ),
    );
    // Logs in a teepee.
    final log = Paint()
      ..color = const Color(0xFF5B3A21)
      ..strokeWidth = u * .1
      ..strokeCap = StrokeCap.round;
    final tip = Offset(c.dx, ground - u * .75);
    for (final dx in [-.5, -.18, .2, .48]) {
      canvas.drawLine(
        Offset(c.dx + dx * u, ground + u * .04),
        tip.translate(dx * u * .1, 0),
        log,
      );
    }
    // Flames: layered tongues that lick and flicker.
    if (catchUp > 0) {
      final layers = [
        (const Color(0xFFFF5A1F), 1.0, .5),
        (const Color(0xFFFF9A2E), .78, .38),
        (const Color(0xFFFFE07A), .5, .24),
      ];
      for (final (color, hScale, wScale) in layers) {
        for (var k = -1; k <= 1; k++) {
          final h =
              u *
              1.25 *
              hScale *
              catchUp *
              (.85 + .15 * math.sin(t * (11 + k * 3) + k * 2 + hScale * 5));
          final w = u * wScale * (k == 0 ? 1 : .7);
          final base = Offset(c.dx + k * u * .2 * hScale, ground - u * .05);
          final sway = math.sin(t * 6 + k + hScale * 3) * u * .08;
          final path = Path()
            ..moveTo(base.dx - w / 2, base.dy)
            ..cubicTo(
              base.dx - w / 2,
              base.dy - h * .45,
              base.dx - w * .1 + sway,
              base.dy - h * .6,
              base.dx + sway * 1.6,
              base.dy - h,
            )
            ..cubicTo(
              base.dx + w * .1 + sway,
              base.dy - h * .6,
              base.dx + w / 2,
              base.dy - h * .45,
              base.dx + w / 2,
              base.dy,
            )
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..color = color.withValues(alpha: .5)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * .06),
          );
          canvas.drawPath(path, Paint()..color = color.withValues(alpha: .85));
        }
      }
    }
    // Sparks spiralling off.
    for (var i = 0; i < 26; i++) {
      final life = (t * (.7 + _r(i + 50) * .6) + _r(i + 70)) % 1.0;
      final a = life * 9 + i;
      final pos = Offset(
        c.dx + math.sin(a) * u * .25 * life + (_r(i + 90) - .5) * u * .5,
        ground - u * .4 - life * u * 1.9,
      );
      canvas.drawCircle(
        pos,
        1.2 + _r(i + 110) * 1.4,
        Paint()
          ..color = const Color(0xFFFFC768)
              .withValues(alpha: (1 - life) * catchUp),
      );
    }
  }

  @override
  bool shouldRepaint(IntroPainter old) => old.p != p || old.t != t;
}
