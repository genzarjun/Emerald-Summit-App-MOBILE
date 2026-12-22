import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'discipline_vibe.dart';

// A small 3D painter for the discipline worlds (the website builds the same
// scenes in three.js: src/components/verse/worlds/worlds.ts). Shapes are
// projected with a perspective camera, lit by one light, and drawn back to
// front. Every scene keeps moving; nothing eases to a stop.

/// A point or direction in world space.
class V3 {
  const V3(this.x, this.y, this.z);
  final double x, y, z;

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double k) => V3(x * k, y * k, z * k);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(x * x + y * y + z * z);
  V3 get unit {
    final l = length;
    return l == 0 ? this : this * (1 / l);
  }

  static V3 lerp(V3 a, V3 b, double t) => a + (b - a) * t;
}

enum _PrimKind { poly, ball, line, dot, text, decal, leaf }

class _Prim {
  _Prim(this.kind, this.depth);
  final _PrimKind kind;
  final double depth;
  List<Offset> pts = const [];
  Color color = Colors.white;
  double size = 0;
  double glow = 0;
  double angle = 0;
  String text = '';
}

/// One frame of a scene: add shapes, then [paint].
class Scene3D {
  Scene3D({
    required this.center,
    required this.scale,
    this.yaw = 0,
    this.pitch = -.35,
    this.distance = 5,
    this.glow = 1,
  }) : _cy = math.cos(yaw),
       _sy = math.sin(yaw),
       _cp = math.cos(pitch),
       _sp = math.sin(pitch);

  final Offset center;
  final double scale;
  final double yaw, pitch, distance;

  /// How strong the glow around lights is. By day it is faint: a full one
  /// looks like a smudge on a pale background.
  final double glow;
  final double _cy, _sy, _cp, _sp;
  final List<_Prim> _prims = [];

  static final V3 _light = const V3(-.45, .75, -.55).unit;

  /// World to camera space (camera at the origin looking down +z).
  V3 _view(V3 p) {
    final x1 = p.x * _cy + p.z * _sy;
    final z1 = -p.x * _sy + p.z * _cy;
    final y2 = p.y * _cp - z1 * _sp;
    final z2 = p.y * _sp + z1 * _cp;
    return V3(x1, y2, z2 + distance);
  }

  Offset _project(V3 v) {
    final k = scale * distance / math.max(v.z, .05);
    return center + Offset(v.x * k, -v.y * k);
  }

  /// How much bigger things look at [v] than at the origin.
  double _perspective(V3 v) => distance / math.max(v.z, .05);

  Offset project(V3 p) => _project(_view(p));

  /// A flat face. [shade] lights it by its normal; back faces are skipped
  /// unless [twoSided].
  void poly(
    List<V3> pts,
    Color color, {
    bool shade = true,
    bool twoSided = false,
    double ambient = .38,
  }) {
    if (pts.length < 3) return;
    final view = [for (final p in pts) _view(p)];
    final n = (view[1] - view[0]).cross(view[2] - view[0]).unit;
    var facing = n.dot(view[0]) < 0;
    if (!facing && !twoSided) return;
    var c = color;
    if (shade) {
      final wn = (pts[1] - pts[0]).cross(pts[2] - pts[0]).unit;
      final lit = (facing ? wn : wn * -1).dot(_light).clamp(0.0, 1.0);
      final k = ambient + (1 - ambient) * lit;
      c = Color.from(
        alpha: color.a,
        red: color.r * k,
        green: color.g * k,
        blue: color.b * k,
      );
    }
    var depth = 0.0;
    for (final v in view) {
      depth += v.z;
    }
    _prims.add(
      _Prim(_PrimKind.poly, depth / view.length)
        ..pts = [for (final v in view) _project(v)]
        ..color = c,
    );
  }

  /// A box centred on [c] with half sizes [h], turned [turn] around y.
  void box(V3 c, V3 h, Color color, {double turn = 0}) {
    final ct = math.cos(turn), st = math.sin(turn);
    V3 at(double sx, double sy, double sz) {
      final x = sx * h.x, z = sz * h.z;
      return V3(c.x + x * ct + z * st, c.y + sy * h.y, c.z - x * st + z * ct);
    }

    final p = [
      at(-1, -1, -1), at(1, -1, -1), at(1, 1, -1), at(-1, 1, -1), //
      at(-1, -1, 1), at(1, -1, 1), at(1, 1, 1), at(-1, 1, 1),
    ];
    poly([p[0], p[3], p[2], p[1]], color); // front (-z)
    poly([p[5], p[6], p[7], p[4]], color); // back
    poly([p[4], p[7], p[3], p[0]], color); // left
    poly([p[1], p[2], p[6], p[5]], color); // right
    poly([p[3], p[7], p[6], p[2]], color); // top
    poly([p[4], p[0], p[1], p[5]], color); // bottom
  }

  /// An upright cylinder from [y0] to [y1] with [sides] faces and a top.
  void cylinder(
    V3 base,
    double r,
    double y0,
    double y1,
    Color color, {
    int sides = 16,
    bool top = true,
  }) {
    final ring0 = <V3>[], ring1 = <V3>[];
    for (var i = 0; i < sides; i++) {
      final a = i / sides * math.pi * 2;
      final x = base.x + math.cos(a) * r, z = base.z + math.sin(a) * r;
      ring0.add(V3(x, y0, z));
      ring1.add(V3(x, y1, z));
    }
    for (var i = 0; i < sides; i++) {
      final j = (i + 1) % sides;
      poly([ring0[i], ring1[i], ring1[j], ring0[j]], color);
    }
    if (top) poly(ring1.reversed.toList(), color);
  }

  /// A lit sphere.
  void ball(V3 c, double r, Color color, {double glow = 0}) {
    final v = _view(c);
    _prims.add(
      _Prim(_PrimKind.ball, v.z)
        ..pts = [_project(v)]
        ..size = r * scale * _perspective(v)
        ..color = color
        ..glow = glow,
    );
  }

  void line(V3 a, V3 b, Color color, double width) {
    final va = _view(a), vb = _view(b);
    _prims.add(
      _Prim(_PrimKind.line, (va.z + vb.z) / 2)
        ..pts = [_project(va), _project(vb)]
        ..color = color
        ..size = width * _perspective(V3.lerp(va, vb, .5)),
    );
  }

  /// A glowing point; [r] is in pixels at the origin's depth.
  void dot(V3 p, double r, Color color, {double glow = 0, double bias = 0}) {
    final v = _view(p);
    _prims.add(
      _Prim(_PrimKind.dot, v.z - bias)
        ..pts = [_project(v)]
        ..size = r * _perspective(v)
        ..color = color
        ..glow = glow,
    );
  }

  void text(V3 p, String s, double px, Color color) {
    final v = _view(p);
    _prims.add(
      _Prim(_PrimKind.text, v.z)
        ..pts = [_project(v)]
        ..text = s
        ..size = px * _perspective(v)
        ..color = color,
    );
  }

  /// Text printed on a surface, like a flag's lettering: it fills the patch
  /// from [topLeft] across to [topRight] and down to [bottomLeft], and turns,
  /// tilts and waves with it. Seen from behind it still reads left to right,
  /// like a flag printed on both sides.
  void decal(V3 topLeft, V3 topRight, V3 bottomLeft, String s, Color color) {
    final a = _view(topLeft), b = _view(topRight), c = _view(bottomLeft);
    _prims.add(
      // Just in front of the surface it sits on.
      _Prim(_PrimKind.decal, (a.z + b.z + c.z) / 3 - .02)
        ..pts = [_project(a), _project(b), _project(c)]
        ..text = s
        ..color = color,
    );
  }

  /// A falling leaf: an ellipse turned [angle].
  void leaf(V3 p, double r, double angle, Color color) {
    final v = _view(p);
    _prims.add(
      _Prim(_PrimKind.leaf, v.z)
        ..pts = [_project(v)]
        ..size = r * scale * _perspective(v)
        ..angle = angle
        ..color = color,
    );
  }

  void paint(Canvas canvas) {
    _prims.sort((a, b) => b.depth.compareTo(a.depth));
    final fill = Paint()..isAntiAlias = true;
    for (final p in _prims) {
      switch (p.kind) {
        case _PrimKind.poly:
          final path = Path()..addPolygon(p.pts, true);
          canvas.drawPath(path, fill..color = p.color);
        case _PrimKind.ball:
          final c = p.pts.first;
          final r = p.size;
          if (r <= .2) continue;
          if (p.glow > 0) {
            canvas.drawCircle(
              c,
              r * (2 + p.glow),
              Paint()
                ..shader = RadialGradient(
                  colors: [
                    p.color.withValues(alpha: .35 * glow * p.color.a),
                    p.color.withValues(alpha: 0),
                  ],
                ).createShader(Rect.fromCircle(center: c, radius: r * 3)),
            );
          }
          canvas.drawCircle(
            c,
            r,
            Paint()
              ..shader = RadialGradient(
                center: const Alignment(-.35, -.45),
                colors: [
                  Color.lerp(p.color, Colors.white, .55)!,
                  p.color,
                  Color.lerp(p.color, Colors.black, .55)!,
                ],
                stops: const [0, .45, 1],
              ).createShader(Rect.fromCircle(center: c, radius: r)),
          );
        case _PrimKind.line:
          canvas.drawLine(
            p.pts[0],
            p.pts[1],
            Paint()
              ..color = p.color
              ..strokeWidth = math.max(.6, p.size)
              ..strokeCap = StrokeCap.round,
          );
        case _PrimKind.dot:
          final c = p.pts.first;
          if (p.glow > 0) {
            canvas.drawCircle(
              c,
              p.size * (2.5 + p.glow),
              Paint()
                ..color = p.color.withValues(alpha: .22 * glow * p.color.a)
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, p.size * 1.5),
            );
          }
          canvas.drawCircle(c, math.max(.5, p.size), fill..color = p.color);
        case _PrimKind.text:
          final tp = TextPainter(
            text: TextSpan(
              text: p.text,
              style: TextStyle(
                color: p.color,
                fontSize: p.size,
                fontWeight: FontWeight.w700,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, p.pts.first - Offset(tp.width / 2, tp.height / 2));
          tp.dispose();
        case _PrimKind.decal:
          var [o, u, v] = p.pts;
          final across = u - o, down = v - o;
          // From behind, run the text the other way so it isn't mirrored.
          final flipped = across.dx * down.dy - across.dy * down.dx < 0;
          if (flipped) {
            final w = across;
            o = u;
            u = o - w;
            v = v + w;
          }
          final tp = TextPainter(
            text: TextSpan(
              text: p.text,
              style: TextStyle(
                color: p.color,
                fontSize: 20,
                height: 1,
                fontWeight: FontWeight.w800,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          final ax = (u - o) / tp.width, ay = (v - o) / tp.height;
          canvas.save();
          canvas.transform(
            Float64List.fromList([
              ax.dx, ax.dy, 0, 0, //
              ay.dx, ay.dy, 0, 0, //
              0, 0, 1, 0, //
              o.dx, o.dy, 0, 1,
            ]),
          );
          tp.paint(canvas, Offset.zero);
          canvas.restore();
          tp.dispose();
        case _PrimKind.leaf:
          canvas.save();
          canvas.translate(p.pts.first.dx, p.pts.first.dy);
          canvas.rotate(p.angle);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.size * 2,
              height: p.size,
            ),
            fill..color = p.color,
          );
          canvas.drawLine(
            Offset(-p.size, 0),
            Offset(p.size, 0),
            Paint()
              ..color = Colors.black.withValues(alpha: .25)
              ..strokeWidth = .7,
          );
          canvas.restore();
      }
    }
  }
}

/// Seeded random numbers that stay the same frame to frame.
class _Seeds {
  _Seeds(int seed, int n) {
    final r = math.Random(seed);
    values = [for (var i = 0; i < n; i++) r.nextDouble()];
  }
  late final List<double> values;
  double operator [](int i) => values[i % values.length];
}

final _seeds = _Seeds(2027, 512);

double _fract(double v) => v - v.floorToDouble();

/// Which world a discipline gets.
enum WorldKind { rack, city, helix, atom, temple, piano, emerald }

WorldKind worldFor(DisciplineVibe vibe) {
  if (identical(vibe, DisciplineVibe.emerald)) return WorldKind.emerald;
  return switch (vibe.motif) {
    VibeMotif.circuit => WorldKind.rack,
    VibeMotif.ticker => WorldKind.city,
    VibeMotif.cells => WorldKind.helix,
    VibeMotif.stars => WorldKind.atom,
    VibeMotif.ripples => WorldKind.temple,
    VibeMotif.paint => WorldKind.piano,
  };
}

/// Paints one discipline's world at time [t] seconds. [focus] places the
/// scene in the canvas; [compact] uses fewer particles for cards.
class WorldPainter extends CustomPainter {
  WorldPainter(this.vibe, this.clock, {this.compact = false, this.focus})
    : super(repaint: clock);

  final DisciplineVibe vibe;
  final ValueNotifier<double> clock;
  final bool compact;
  final Alignment? focus;

  double get _glow => vibe.brightness == Brightness.light ? .25 : 1;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = clock.value;
    final kind = worldFor(vibe);
    final at =
        (focus ??
                (compact
                    ? const Alignment(.62, .05)
                    : const Alignment(.3, .12)))
            .alongSize(size);
    final s = compact
        ? math.min(size.height * .36, size.width * .26)
        : math.min(size.width * .36, size.height * .42);
    _backdrop(canvas, size, at, s, t, kind);
    switch (kind) {
      case WorldKind.rack:
        _rack(canvas, at, s, t);
      case WorldKind.city:
        _city(canvas, at, s, t);
      case WorldKind.helix:
        _helix(canvas, at, s, t);
      case WorldKind.atom:
        _atom(canvas, size, at, s, t);
      case WorldKind.temple:
        _temple(canvas, at, s, t);
      case WorldKind.piano:
        _piano(canvas, at, s, t);
      case WorldKind.emerald:
        _emerald(canvas, at, s, t);
    }
  }

  /// A soft glow behind the scene in the palette, slowly breathing.
  void _backdrop(
    Canvas canvas,
    Size size,
    Offset at,
    double s,
    double t,
    WorldKind kind,
  ) {
    final breathe = .85 + .15 * math.sin(t * .7);
    canvas.drawCircle(
      at,
      s * 2.6 * breathe,
      Paint()
        ..shader = RadialGradient(
          colors: [
            vibe.accent.withValues(alpha: .16),
            vibe.accent2.withValues(alpha: .06),
            vibe.accent2.withValues(alpha: 0),
          ],
          stops: const [0, .5, 1],
        ).createShader(Rect.fromCircle(center: at, radius: s * 2.6)),
    );
  }

  // ---- TechVerse: a server rack with blinking blades -----------------------
  void _rack(Canvas canvas, Offset at, double s, double t) {
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .55,
      yaw: -.55 + .35 * math.sin(t * .35),
      pitch: -.28,
    );
    final frame = Color.lerp(vibe.surface, vibe.accent2, .18)!;
    final blade = Color.lerp(vibe.surface, vibe.accent2, .45)!;
    // Floor grid.
    for (var i = -3; i <= 3; i++) {
      final g = vibe.accent.withValues(alpha: .12);
      sc.line(V3(i * .4, -1.05, -1.2), V3(i * .4, -1.05, 1.2), g, .8);
      sc.line(V3(-1.2, -1.05, i * .4), V3(1.2, -1.05, i * .4), g, .8);
    }
    sc.box(const V3(0, 0, 0), const V3(.55, 1, .45), frame);
    for (var i = 0; i < 8; i++) {
      final y = .78 - i * .22;
      sc.box(V3(0, y, -.47), const V3(.48, .08, .03), blade);
      for (var k = 0; k < 4; k++) {
        final seed = _seeds[i * 4 + k];
        final on = math.sin(t * (2 + seed * 6) + seed * 40) > -.1;
        final c = k == 3
            ? (on ? const Color(0xFFFFB86B) : vibe.surface)
            : (on ? vibe.accent : vibe.surface);
        sc.dot(
          V3(.22 + k * .07, y, -.505),
          2.6,
          c,
          glow: on ? 1 : 0,
          bias: .01,
        );
      }
      sc.line(
        V3(-.42, y + .03, -.505),
        V3(-.05, y + .03, -.505),
        vibe.accent2.withValues(alpha: .5),
        1,
      );
      sc.line(
        V3(-.42, y - .03, -.505),
        V3(-.12, y - .03, -.505),
        vibe.accent2.withValues(alpha: .35),
        1,
      );
    }
    sc.paint(canvas);
  }

  // ---- VentureVerse: a business district -----------------------------------
  void _city(Canvas canvas, Offset at, double s, double t) {
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .52,
      yaw: t * .16,
      pitch: -.5,
    );
    final ground = Color.lerp(vibe.background, vibe.surface, .7)!;
    sc.poly(
      const [
        V3(-1.5, 0, -1.5),
        V3(-1.5, 0, 1.5),
        V3(1.5, 0, 1.5),
        V3(1.5, 0, -1.5),
      ],
      ground,
      twoSided: true,
    );
    final tower = Color.lerp(vibe.surface, vibe.accent2, .12)!;
    const warm = Color(0xFFFFE3A3);
    var tallest = (const V3(0, 0, 0), 0.0);
    var bill = (const V3(0, 0, 0), 0.0);
    var idx = 0;
    for (var gx = -2; gx <= 2; gx++) {
      for (var gz = -2; gz <= 2; gz++) {
        idx++;
        if ((gx.abs() == 2 && gz.abs() == 2) || _seeds[idx + 200] < .12) {
          continue;
        }
        final h = gx == 0 && gz == 0
            ? 1.35
            : .3 + _seeds[idx + 220] * (1.0 - (gx.abs() + gz.abs()) * .15);
        final c = V3(gx * .52, h / 2, gz * .52);
        sc.box(c, V3(.17, h / 2, .17), tower);
        if (h > tallest.$2) tallest = (c, h);
        if (gx == 1 && gz == -1) bill = (c, h);
        // Lit windows on each side.
        final rows = (h / .14).floor();
        for (var r = 0; r < rows; r++) {
          for (var side = 0; side < 4; side++) {
            for (var col = 0; col < 2; col++) {
              final k = idx * 31 + r * 7 + side * 3 + col;
              final lit =
                  _seeds[k] > .45 &&
                  math.sin(t * .4 + _seeds[k + 1] * 30) > -.6;
              if (!lit) continue;
              final y = .1 + r * .14;
              final off = (col - .5) * .14;
              final p = switch (side) {
                0 => V3(c.x + off, y, c.z - .175),
                1 => V3(c.x + off, y, c.z + .175),
                2 => V3(c.x - .175, y, c.z + off),
                _ => V3(c.x + .175, y, c.z + off),
              };
              sc.dot(
                p,
                1.2,
                _seeds[k + 2] > .7 ? vibe.accent : warm,
                bias: .02,
              );
            }
          }
        }
      }
    }
    // Rooftop billboard with a climbing chart.
    final b = bill.$1;
    final top = bill.$2 + .05;
    final board = [
      V3(b.x - .2, top, b.z - .05),
      V3(b.x - .2, top + .25, b.z - .05),
      V3(b.x + .2, top + .25, b.z - .05),
      V3(b.x + .2, top, b.z - .05),
    ];
    sc.poly(
      board,
      Color.lerp(vibe.surface, vibe.accent, .35)!,
      twoSided: true,
      shade: false,
    );
    for (var i = 0; i < 6; i++) {
      final x0 = b.x - .17 + i * .068, x1 = x0 + .068;
      double y(int k) =>
          top + .04 + (.04 * k + .03 * math.sin(t * 1.5 + k)).clamp(0, .2);
      sc.line(
        V3(x0, y(i), b.z - .06),
        V3(x1, y(i + 1), b.z - .06),
        vibe.accent,
        1.4,
      );
    }
    // EHS flag on the tallest tower.
    final f = tallest.$1;
    final pole = tallest.$2;
    sc.line(
      V3(f.x, pole, f.z),
      V3(f.x, pole + .45, f.z),
      Colors.white.withValues(alpha: .8),
      1,
    );
    final wave = [
      for (var i = 0; i <= 4; i++)
        V3(f.x + i * .07, pole + .45, f.z + .04 * math.sin(t * 4 - i)),
    ];
    final flag = [
      ...wave,
      for (final w in wave.reversed) V3(w.x, w.y - .16, w.z),
    ];
    sc.poly(flag, const Color(0xFF10B981), twoSided: true);
    // Printed on the cloth, between the second and fourth wave points, so
    // it moves with the flag.
    sc.decal(
      V3(wave[1].x, wave[1].y - .035, wave[1].z),
      V3(wave[3].x, wave[3].y - .035, wave[3].z),
      V3(wave[1].x, wave[1].y - .125, wave[1].z),
      'EHS',
      Colors.white.withValues(alpha: .92),
    );
    // Traffic along the streets.
    final cars = compact ? 8 : 16;
    for (var i = 0; i < cars; i++) {
      final lane = (_seeds[i + 300] * 4).floor() - 2 + .5;
      final along = _fract(t * (.06 + _seeds[i + 320] * .06) + _seeds[i + 340]);
      final pos = along * 3 - 1.5;
      final p = i.isEven ? V3(pos, .02, lane * .52) : V3(lane * .52, .02, pos);
      sc.dot(p, 1.5, i % 3 == 0 ? const Color(0xFFFF6B6B) : warm, glow: .6);
    }
    sc.paint(canvas);
  }

  // ---- BioSphere: a DNA double helix with falling leaves -------------------
  void _helix(Canvas canvas, Offset at, double s, double t) {
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .62,
      yaw: .3,
      pitch: -.12,
    );
    const pairs = 20;
    V3? lastA, lastB;
    for (var i = 0; i < pairs; i++) {
      final y = -1.1 + i * (2.2 / (pairs - 1));
      final a = i * .52 + t * .9;
      final pa = V3(math.cos(a) * .42, y, math.sin(a) * .42);
      final pb = V3(-math.cos(a) * .42, y, -math.sin(a) * .42);
      final mid = V3.lerp(pa, pb, .5);
      sc.line(pa, mid, vibe.accent.withValues(alpha: .55), 2.2);
      sc.line(mid, pb, vibe.accent2.withValues(alpha: .55), 2.2);
      if (lastA != null) {
        sc.line(lastA, pa, vibe.accent.withValues(alpha: .85), 2.6);
        sc.line(lastB!, pb, vibe.accent2.withValues(alpha: .85), 2.6);
      }
      sc.ball(pa, .065, vibe.accent, glow: .4);
      sc.ball(pb, .065, vibe.accent2, glow: .4);
      lastA = pa;
      lastB = pb;
    }
    final leaves = compact ? 7 : 14;
    for (var i = 0; i < leaves; i++) {
      final x =
          (_seeds[i + 400] - .5) * 2.6 +
          .18 * math.sin(t * .8 + _seeds[i + 410] * 9);
      final z = (_seeds[i + 420] - .5) * 2;
      final y =
          1.4 -
          _fract(t * (.07 + _seeds[i + 430] * .06) + _seeds[i + 440]) * 2.9;
      final green = Color.lerp(
        const Color(0xFF7BC67B),
        const Color(0xFFE0C35A),
        _seeds[i + 450],
      )!;
      sc.leaf(V3(x, y, z), .06, t * (1 + _seeds[i + 460]) + i, green);
    }
    sc.paint(canvas);
  }

  // ---- NovaSphere: the Earth as an atom's nucleus, with shooting stars -----
  void _atom(Canvas canvas, Size size, Offset at, double s, double t) {
    // Stars and shooting stars in screen space.
    final stars = compact ? 24 : 60;
    for (var i = 0; i < stars; i++) {
      final p = Offset(
        _seeds[i + 10] * size.width,
        _seeds[i + 70] * size.height,
      );
      final tw =
          .35 + .65 * (.5 + .5 * math.sin(t * (1 + _seeds[i + 130] * 3) + i));
      canvas.drawCircle(
        p,
        .6 + _seeds[i + 190] * 1.1,
        Paint()..color = vibe.highlight.withValues(alpha: .55 * tw),
      );
    }
    for (var k = 0; k < 2; k++) {
      final cycle = 3.2 + k * 1.7;
      final phase = _fract(t / cycle + k * .37);
      if (phase < .28) {
        final p = phase / .28;
        final seed = (t / cycle).floor() + k * 13;
        final start = Offset(
          size.width * (.2 + _seeds[seed + 500] * .7),
          size.height * .05,
        );
        final dir = const Offset(-.75, .55);
        final head = start + dir * (p * size.width * .5);
        final tail = head - dir * (size.width * .12);
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..shader = LinearGradient(
              colors: [
                vibe.highlight.withValues(alpha: 0),
                vibe.highlight.withValues(alpha: .9 * (1 - p)),
              ],
            ).createShader(Rect.fromPoints(tail, head))
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .6,
      yaw: t * .1,
      pitch: -.3,
    );
    // The Earth: ocean, land turning with it, and a thin atmosphere.
    const earthR = .42;
    sc.ball(const V3(0, 0, 0), earthR, const Color(0xFF2F6FD6), glow: .6);
    for (var i = 0; i < 90; i++) {
      final lat = (_seeds[i + 600] - .5) * 2.4;
      final lon = _seeds[i + 650] * math.pi * 2 + t * .5;
      if (_seeds[i + 700] < .35) continue;
      final p =
          V3(
            math.cos(lat) * math.cos(lon),
            math.sin(lat),
            math.cos(lat) * math.sin(lon),
          ) *
          (earthR * .98);
      final v = sc._view(p) - sc._view(const V3(0, 0, 0));
      if (v.z > 0) continue; // the far side
      final facing = (-v.z / earthR).clamp(0.0, 1.0);
      sc.dot(
        p,
        (2.2 + _seeds[i + 750] * 2.6) * math.sqrt(facing),
        const Color(0xFF4FB477).withValues(alpha: .9),
        bias: .5,
      );
    }
    // Three orbits with electrons.
    for (var o = 0; o < 3; o++) {
      final tilt = o * math.pi / 3;
      V3 onRing(double a) {
        final x = math.cos(a) * 1.0, y = math.sin(a) * .36;
        return V3(x * math.cos(tilt), y, x * math.sin(tilt));
      }

      const segs = 40;
      for (var i = 0; i < segs; i++) {
        final a0 = i / segs * math.pi * 2, a1 = (i + 1) / segs * math.pi * 2;
        sc.line(
          onRing(a0),
          onRing(a1),
          (o == 1 ? vibe.accent2 : vibe.accent).withValues(alpha: .45),
          1.2,
        );
      }
      final e = onRing(t * (1.2 + o * .35) + o * 2);
      sc.ball(e, .055, o == 1 ? vibe.accent2 : vibe.accent, glow: 1.2);
    }
    sc.paint(canvas);
  }

  // ---- CivicVerse: a round temple with a dome -------------------------------
  void _temple(Canvas canvas, Offset at, double s, double t) {
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .62,
      yaw: t * .14,
      pitch: -.32,
    );
    final stone = Color.lerp(const Color(0xFFE8E2D4), vibe.accent, .15)!;
    final shade = Color.lerp(stone, vibe.surface, .25)!;
    sc.cylinder(const V3(0, 0, 0), 1.0, -.9, -.82, shade, sides: 28);
    sc.cylinder(const V3(0, 0, 0), .9, -.82, -.74, stone, sides: 28);
    sc.cylinder(const V3(0, 0, 0), .8, -.74, -.66, stone, sides: 28);
    sc.cylinder(const V3(0, 0, 0), .5, -.66, .14, shade, sides: 20, top: false);
    for (var i = 0; i < 12; i++) {
      final a = i / 12 * math.pi * 2;
      sc.cylinder(
        V3(math.cos(a) * .68, 0, math.sin(a) * .68),
        .055,
        -.66,
        .14,
        stone,
        sides: 8,
        top: false,
      );
    }
    sc.cylinder(const V3(0, 0, 0), .78, .14, .26, stone, sides: 28);
    // The dome, in latitude bands.
    const bands = 6, segs = 24;
    for (var b = 0; b < bands; b++) {
      final p0 = b / bands * math.pi / 2, p1 = (b + 1) / bands * math.pi / 2;
      final r0 = math.cos(p0) * .66, r1 = math.cos(p1) * .66;
      final y0 = .26 + math.sin(p0) * .55, y1 = .26 + math.sin(p1) * .55;
      for (var i = 0; i < segs; i++) {
        final a0 = i / segs * math.pi * 2, a1 = (i + 1) / segs * math.pi * 2;
        sc.poly([
          V3(math.cos(a0) * r0, y0, math.sin(a0) * r0),
          V3(math.cos(a0) * r1, y1, math.sin(a0) * r1),
          V3(math.cos(a1) * r1, y1, math.sin(a1) * r1),
          V3(math.cos(a1) * r0, y0, math.sin(a1) * r0),
        ], Color.lerp(stone, vibe.accent, .12 + b * .03)!);
      }
    }
    sc.ball(
      const V3(0, .86, 0),
      .05,
      vibe.accent,
      glow: 1 + .5 * math.sin(t * 2),
    );
    sc.paint(canvas);
  }

  // ---- ImagineX: a grand piano playing itself --------------------------------
  void _piano(Canvas canvas, Offset at, double s, double t) {
    // Soft light patches behind.
    for (var i = 0; i < 3; i++) {
      final c =
          at +
          Offset(
            math.cos(t * .2 + i * 2.1) * s * 1.2,
            math.sin(t * .17 + i * 1.7) * s * .7,
          );
      final col = [vibe.accent, vibe.accent2, vibe.flowColors.first][i];
      canvas.drawCircle(
        c,
        s * 1.1,
        Paint()
          ..shader = RadialGradient(
            colors: [col.withValues(alpha: .14), col.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: s * 1.1)),
      );
    }
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .62,
      yaw: .7 + .3 * math.sin(t * .22),
      pitch: -.42,
    );
    const lacquer = Color(0xFF2B2634);
    // Body outline (top view): straight left side, curved bentside.
    final outline = <(double, double)>[
      (-.6, -.7),
      (.6, -.7),
      (.62, -.35),
      (.5, .05),
      (.3, .4),
      (.05, .75),
      (-.3, .95),
      (-.6, 1.0),
    ];
    const yTop = .2, yBot = -.08;
    final top = [for (final (x, z) in outline) V3(x, yTop, z)];
    final bottom = [for (final (x, z) in outline) V3(x, yBot, z)];
    for (var i = 0; i < outline.length; i++) {
      final j = (i + 1) % outline.length;
      sc.poly([bottom[i], top[i], top[j], bottom[j]], lacquer, ambient: .5);
    }
    sc.poly(top.reversed.toList(), const Color(0xFF2A2433), twoSided: true);
    // Lid raised on the long straight side.
    const lift = .62;
    final lid = [
      for (final (x, z) in outline)
        V3(
          -.6 + (x + .6) * math.cos(lift),
          yTop + (x + .6) * math.sin(lift),
          z,
        ),
    ];
    sc.poly(lid, const Color(0xFF4A4158), twoSided: true, ambient: .6);
    sc.line(
      const V3(.2, yTop, .3),
      lid[4],
      Colors.white.withValues(alpha: .4),
      1,
    );
    // Legs.
    for (final (x, z) in [(-.5, -.55), (.5, -.55), (-.45, .8)]) {
      sc.box(V3(x, -.45, z), const V3(.04, .37, .04), lacquer);
    }
    // Keys, pressed one after another.
    const keys = 14;
    final playing = (t * 5).floor();
    for (var k = 0; k < keys; k++) {
      final x = -.56 + k * (1.12 / keys) + .04;
      final pressed =
          (playing + k * 5) % 11 == 0 || (playing * 3 + k) % 13 == 0;
      sc.box(
        V3(x, yTop - .03 - (pressed ? .025 : 0), -.8),
        const V3(.034, .02, .1),
        pressed ? vibe.accent : Colors.white,
      );
      if (k % 7 != 2 && k % 7 != 6 && k < keys - 1) {
        sc.box(
          V3(x + .04, yTop + .005, -.76),
          const V3(.02, .02, .06),
          const Color(0xFF0B0A0E),
        );
      }
    }
    // Notes floating up.
    final notes = compact ? 4 : 8;
    for (var i = 0; i < notes; i++) {
      final life = _fract(t * .22 + _seeds[i + 800]);
      final x = -.3 + _seeds[i + 810] * .9 + .12 * math.sin(t + i);
      final y = .5 + life * 1.5;
      final col = (i.isEven ? vibe.accent : vibe.accent2).withValues(
        alpha: (1 - life) * .95,
      );
      sc.text(
        V3(x, y, -.2 + _seeds[i + 820] * .6),
        i % 3 == 0 ? '♫' : '♪',
        compact ? 10 : 14,
        col,
      );
    }
    sc.paint(canvas);
  }

  // ---- Later disciplines: a cut emerald --------------------------------------
  void _emerald(Canvas canvas, Offset at, double s, double t) {
    final sc = Scene3D(
      glow: _glow,
      center: at,
      scale: s * .7,
      yaw: t * .4,
      pitch: -.4,
    );
    List<V3> octagon(double w, double d, double y) {
      final c = w * .3, e = d * .3;
      return [
        V3(-w + c, y, -d),
        V3(w - c, y, -d),
        V3(w, y, -d + e),
        V3(w, y, d - e),
        V3(w - c, y, d),
        V3(-w + c, y, d),
        V3(-w, y, d - e),
        V3(-w, y, -d + e),
      ];
    }

    final table = octagon(.36, .26, .32);
    final girdle = octagon(.62, .46, .05);
    final low = octagon(.62, .46, -.02);
    final keel = octagon(.2, .1, -.55);
    final gem = Color.lerp(const Color(0xFF0E9F6E), vibe.accent, .2)!;
    sc.poly(table.reversed.toList(), Color.lerp(gem, Colors.white, .25)!);
    for (var i = 0; i < 8; i++) {
      final j = (i + 1) % 8;
      sc.poly([girdle[i], table[i], table[j], girdle[j]], gem, ambient: .45);
      sc.poly([
        low[i],
        girdle[i],
        girdle[j],
        low[j],
      ], Color.lerp(gem, Colors.black, .15)!);
      sc.poly(
        [keel[i], low[i], low[j], keel[j]],
        Color.lerp(gem, Colors.black, .3)!,
        ambient: .3,
      );
    }
    sc.poly(keel, Color.lerp(gem, Colors.black, .4)!);
    for (var i = 0; i < 5; i++) {
      final ph = _fract(t * .5 + _seeds[i + 900]);
      if (ph > .3) continue;
      final p = table[(i * 3) % 8];
      sc.dot(p, 2.5 * (1 - ph / .3), Colors.white, glow: 2, bias: 1);
    }
    sc.paint(canvas);
  }

  @override
  bool shouldRepaint(WorldPainter old) =>
      old.vibe != vibe || old.compact != compact || old.focus != focus;
}
