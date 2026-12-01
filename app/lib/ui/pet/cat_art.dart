// The desk pet's drawing: a native port of the Liquid concept's PET_ART.cat (one 140x110 SVG
// with three bodies — standing, sitting, loafing — sharing one head) and the CSS that animates
// it (pet.css: poses, tail, legs, bob, crouch, knead, puff, stretch, eat, beg, groom, bop,
// breathe, ears, lids, pupils, mouths).
//
// Everything is painted from [CatLook] + a clock, so one CustomPainter covers every pose and
// mood. CSS rules are resolved the way the browser's cascade would (later / more specific rule
// wins, animations beat static transforms); `alternate` animations ping-pong with the same
// ease-in-out curve. The short CSS transitions (head .22s, ears .2s, lids .16s) are skipped.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:path_parsing/path_parsing.dart';

enum CatPose { stand, sit, loaf }

enum CatExpr { neutral, happy, wide, sad, angry, sleep, open }

/// What the cat looks like right now.
/// flags: walk run air vert climb held crouch knead puff stretch eat beg groom bop breathe away
@immutable
class CatLook {
  const CatLook({this.pose = CatPose.sit, this.expr = CatExpr.neutral, this.mood = 'content', this.flags = const {}});
  final CatPose pose;
  final CatExpr expr;
  final String mood;
  final Set<String> flags;

  bool has(String f) => flags.contains(f);

  @override
  bool operator ==(Object other) =>
      other is CatLook &&
      other.pose == pose &&
      other.expr == expr &&
      other.mood == mood &&
      other.flags.length == flags.length &&
      other.flags.containsAll(flags);

  @override
  int get hashCode => Object.hash(pose, expr, mood, Object.hashAllUnordered(flags));

  @override
  String toString() => 'CatLook(${pose.name}, ${expr.name}, $mood, ${flags.join(' ')})';
}

/// The overlay cat's `drop-shadow(0 3px 5px rgba(20,16,40,.28))`.
const catShadow = Shadow(color: Color(0x47141028), offset: Offset(0, 3), blurRadius: 5);

/// The Pet page portrait's `drop-shadow(0 8px 14px rgba(20,16,40,.3))`.
const catPortraitShadow = Shadow(color: Color(0x4D141028), offset: Offset(0, 8), blurRadius: 14);

/// Paints the concept's 140x110 cat scaled to the canvas size (SVG `meet`: centred, aspect
/// kept, drawing may overflow the box like the SVG's `overflow: visible`).
/// [t] = seconds on a monotonic clock (drives the looping animations), [since] = seconds since
/// this look began (one-shot animations: stretch 1.6 s), [eye] = pupil offset in viewBox px
/// (concept --ex/--ey), [tilt] degrees (concept --tilt, rotates about 70,104).
class CatPainter extends CustomPainter {
  CatPainter({
    required this.look,
    required this.t,
    this.since = 0,
    this.eye = Offset.zero,
    this.tilt = 0,
    this.shadow = true,
    this.shadowStyle = catShadow,
  });

  final CatLook look;
  final double t;
  final double since;
  final Offset eye;
  final double tilt;
  final bool shadow;
  final Shadow shadowStyle;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final k = math.min(size.width / 140, size.height / 110);
    final dx = (size.width - 140 * k) / 2, dy = (size.height - 110 * k) / 2;
    void draw(Canvas c) {
      c.save();
      c.translate(dx, dy);
      c.scale(k);
      _Cat(c, look, t, since, eye, tilt).draw();
      c.restore();
    }

    if (!shadow) return draw(canvas);
    final rec = ui.PictureRecorder();
    draw(Canvas(rec));
    final pic = rec.endRecording();
    final s = shadowStyle, sigma = s.blurRadius / 2; // CSS blur radius = 2 sigma
    final bounds = (Offset.zero & size).inflate(size.longestSide * .6 + s.blurRadius * 2);
    canvas.saveLayer(
      bounds,
      Paint()
        ..colorFilter = ColorFilter.mode(s.color, BlendMode.srcIn)
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    );
    canvas.translate(s.offset.dx, s.offset.dy);
    canvas.drawPicture(pic);
    canvas.restore();
    canvas.drawPicture(pic);
    pic.dispose();
  }

  @override
  bool shouldRepaint(CatPainter o) =>
      o.look != look || o.t != t || o.since != since || o.eye != eye || o.tilt != tilt || o.shadow != shadow;
}

// ------------------------------------------------------------------ palette

const _fur = Color(0xFFFBF6EE), _fur2 = Color(0xFFEDE2D2), _wh = Color(0xFFFFFDF9), _cream = Color(0xFFF1CFA8);
const _cream2 = Color(0xFFF6DFC3), _flame = Color(0xFFE3AE80), _tail = Color(0xFFEBC49B), _tan = Color(0xFFC39A72);
const _pink = Color(0xFFEFA3A6), _inner = Color(0xFFF5CCC6), _paw = Color(0xFFF4E3CD), _line = Color(0xFF8A6F60);

// ------------------------------------------------------------------ paths

final _paths = <String, Path>{};

/// SVG path data -> Path (cached; every `d` here is a constant or built from constants).
Path _p(String d) => _paths.putIfAbsent(d, () {
      final out = _PathOut();
      writeSvgPathDataToPath(d, out);
      return out.path;
    });

class _PathOut extends PathProxy {
  final path = Path();
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) =>
      path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void close() => path.close();
}

String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

// ------------------------------------------------------------------ animation helpers

/// `alternate` animation progress 0..1..0 with the CSS ease-in-out curve.
double _alt(double t, double dur, {bool reverse = false, bool linear = false}) {
  var p = (t / dur) % 2;
  if (p > 1) p = 2 - p;
  if (reverse) p = 1 - p;
  return linear ? p : _ease(p);
}

/// Linear keyframes [(offset, value)], one iteration of [dur] seconds, repeating.
double _keys(double t, double dur, List<(double, double)> k) {
  final p = (t / dur) % 1;
  for (var i = 1; i < k.length; i++) {
    if (p <= k[i].$1) {
      final (a, va) = k[i - 1];
      final (b, vb) = k[i];
      return b == a ? vb : va + (vb - va) * (p - a) / (b - a);
    }
  }
  return k.last.$2;
}

double _lerp(double a, double b, double k) => a + (b - a) * k;

/// CSS ease-in-out, tolerant of float error at the ends.
double _ease(double p) => Curves.easeInOut.transform(p.clamp(0.0, 1.0));
const _deg = math.pi / 180;

// ------------------------------------------------------------------ the cat

class _Cat {
  _Cat(this.c, this.look, this.t, this.since, this.eye, this.tilt);
  final Canvas c;
  final CatLook look;
  final double t, since, tilt;
  final Offset eye;

  bool f(String flag) => look.flags.contains(flag);
  CatExpr get x => look.expr;
  String get mood => look.mood;

  // --- drawing primitives (viewBox units)
  void fill(Path p, Color col, [double opacity = 1]) =>
      c.drawPath(p, Paint()..color = col.withValues(alpha: col.a * opacity)..isAntiAlias = true);
  void stroke(Path p, Color col, double w, {bool round = true, bool roundJoin = false, double opacity = 1}) =>
      c.drawPath(
          p,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..color = col.withValues(alpha: col.a * opacity)
            ..strokeCap = round ? StrokeCap.round : StrokeCap.butt
            ..strokeJoin = roundJoin ? StrokeJoin.round : StrokeJoin.miter
            ..isAntiAlias = true);
  void circle(double cx, double cy, double r, Color col) => c.drawCircle(Offset(cx, cy), r, Paint()..color = col);
  void ellipse(double cx, double cy, double rx, double ry, Color col) =>
      c.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2), Paint()..color = col);
  void ellipseStroke(double cx, double cy, double rx, double ry, Color col, double w) => c.drawOval(
      Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..color = col);
  RRect rrect(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(math.min(r, math.min(w, h) / 2)));

  /// Runs [body] with a CSS transform about (ox, oy): translate(o) · ops · translate(-o).
  void around(double ox, double oy, void Function() ops, void Function() body) {
    c.save();
    c.translate(ox, oy);
    ops();
    c.translate(-ox, -oy);
    body();
    c.restore();
  }

  void rot(double deg) => c.rotate(deg * _deg);

  // ---------------------------------------------------------------- root

  void draw() {
    // .c-inner: rotate(--tilt) about 70,104; .vert: rotate(-90deg)
    final inner = f('vert') ? -90.0 : tilt;
    around(70, 104, () => rot(inner), () => _bob(() {
          switch (look.pose) {
            case CatPose.stand:
              _stand();
            case CatPose.sit:
              _sit();
            case CatPose.loaf:
              _loaf();
          }
          _headPos();
        }));
  }

  /// .c-bob: stretch (one-shot) > crouch wiggle > run/walk bob > puff (static).
  void _bob(void Function() body) {
    if (f('stretch')) {
      // catStretch 1.6s ease-in-out both: 0%,100% none; 45%,70% scale(1.16,.86) skewX(-8deg)
      final p = (since / 1.6).clamp(0.0, 1.0);
      double k;
      if (p < .45) {
        k = _ease(p / .45);
      } else if (p <= .7) {
        k = 1;
      } else {
        k = 1 - _ease((p - .7) / .3);
      }
      final sx = _lerp(1, 1.16, k), sy = _lerp(1, .86, k), sk = _lerp(0, -8, k) * _deg;
      return around(70, 104, () {
        c.scale(sx, sy);
        c.transform(Float64List.fromList([1, 0, 0, 0, math.tan(sk), 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));
      }, body);
    }
    if (f('crouch')) {
      // catWiggle .16s linear alternate: scaleY(.84) translateX(-1.6 -> 1.6)
      final tx = _lerp(-1.6, 1.6, _alt(t, .16, linear: true));
      return around(70, 104, () {
        c.scale(1, .84);
        c.translate(tx, 0);
      }, body);
    }
    if (f('run') || f('walk')) {
      final y = _lerp(0, -2.2, _alt(t, f('run') ? .13 : .26));
      c.save();
      c.translate(0, y);
      body();
      c.restore();
      return;
    }
    if (f('puff')) return around(70, 104, () => c.scale(1.07, 1.16), body);
    body();
  }

  // ---------------------------------------------------------------- standing body

  void _stand() {
    _standTail();
    _leg('lr', 51, 56, 80, far: true);
    _leg('lf', 81, 86, 80, far: true);
    ellipse(64, 72, 31, 19, _fur);
    ellipse(62, 86, 24, 7, _fur2);
    for (final (x, y, r) in const [(40.0, 66.0, 9.0), (36.0, 75.0, 8.0), (50.0, 87.5, 7.0), (62.0, 89.5, 7.0), (74.0, 88.5, 7.0), (52.0, 57.0, 7.0), (66.0, 55.0, 7.0)]) {
      circle(x, y, r, _fur);
    }
    _leg('nr', 40, 46, 84);
    _leg('nf', 88, 94, 84);
    circle(45, 80, 9.5, _fur);
    circle(92, 80, 8.5, _fur);
    circle(88, 77, 11, _wh);
    circle(93, 68, 10, _wh);
    circle(85, 63, 8.5, _wh);
  }

  void _standTail() {
    // cascade: vert.held sway 1.4s > angry|puff flick > sad -58 > happy quiver > run|air -42 > sway 2.6s
    double deg;
    if (f('vert') && f('held')) {
      deg = _lerp(-6, 9, _alt(t, 1.4));
    } else if (mood == 'angry' || f('puff')) {
      deg = _lerp(-12, 12, _alt(t, .32));
    } else if (mood == 'sad') {
      deg = -58;
    } else if (mood == 'happy') {
      deg = _lerp(14, 22, _alt(t, .9));
    } else if (f('run') || f('air')) {
      deg = -42;
    } else {
      deg = _lerp(-6, 9, _alt(t, 2.6));
    }
    final thick = mood == 'angry' || f('puff');
    around(40, 74, () => rot(deg), () {
      stroke(_p('M41 75 C 23 75 11 63 14 43'), _tail, thick ? 25 : 18);
      circle(13.5, 40, 10.5, _tail);
      stroke(_p('M39 72 C 26 71 17 62 18 46'), _cream2, 8);
      circle(15, 38.5, 5.5, _cream2);
    });
  }

  /// One leg; [name] is nr / nf (near) or lr / lf (far). Pivot (px, py).
  void _leg(String name, double x, double px, double py, {bool far = false}) {
    // Resolve the leg's transform like the cascade: climb / held (0,4,0) > knead > run > walk > air.
    double rotDeg = 0, ty = 0;
    final aGroup = name == 'nr' || name == 'lf'; // catLegA in walk & climb
    if (f('vert') && f('held')) {
      rotDeg = _lerp(-9, 11, _alt(t, 1.1));
    } else if (f('vert') && f('climb')) {
      rotDeg = aGroup ? _keys(t, .3, const [(0, 22), (.5, -22), (1, 22)]) : _keys(t, .3, const [(0, -22), (.5, 22), (1, -22)]);
    } else if (f('knead') && (name == 'nf' || name == 'lf')) {
      ty = _lerp(0, -6, _alt(t, .46, reverse: name == 'lf'));
    } else if (f('run')) {
      final runA = name == 'nr' || name == 'lr';
      rotDeg = runA ? _keys(t, .26, const [(0, 44), (.5, -30), (1, 44)]) : _keys(t, .26, const [(0, -44), (.5, 30), (1, -44)]);
    } else if (f('walk')) {
      rotDeg = aGroup ? _keys(t, .52, const [(0, 22), (.5, -22), (1, 22)]) : _keys(t, .52, const [(0, -22), (.5, 22), (1, -22)]);
    } else if (f('air')) {
      rotDeg = (name == 'nf' || name == 'lf') ? -62 : 60;
    }
    around(px, py, () {
      if (ty != 0) c.translate(0, ty);
      if (rotDeg != 0) rot(rotDeg);
    }, () {
      c.drawRRect(far ? rrect(x, 77, 11, 25, 5.5) : rrect(x, 80, 12, 24, 6), Paint()..color = far ? const Color(0xFFE9DDCC) : _fur);
      if (!far) ellipse(x + 6.8, 101.6, 7.4, 3.7, _paw);
    });
  }

  // ---------------------------------------------------------------- sitting body

  void _sit() {
    final flick = mood == 'angry' || f('away');
    final deg = flick ? _lerp(-9, 12, _alt(t, .28)) : _lerp(-4, 7, _alt(t, 2.2));
    around(92, 98, () => rot(deg), () {
      stroke(_p('M89 99 C 110 103 121 90 110 77'), _tail, 15);
      stroke(_p('M91 97 C 107 100 115 90 108.500 80'), _cream2, 6.5);
    });
    fill(_p('M45 104 C 37 82 50 57 70 55 C 90 57 103 82 95 104 Z'), _fur);
    ellipse(50, 94, 10.5, 11, const Color(0xFFF3EADC));
    ellipse(90, 94, 10.5, 11, const Color(0xFFF3EADC));
    circle(44, 88, 6, _fur);
    circle(96, 88, 6, _fur);
    c.drawRRect(rrect(60, 80, 9, 22, 4.5), Paint()..color = _fur);
    ellipse(64.5, 101.6, 6.2, 3.6, _paw);
    for (final (x, y, r) in const [(59.0, 67.0, 10.5), (81.0, 67.0, 10.5), (70.0, 71.0, 11.5), (63.0, 79.0, 7.0), (77.0, 79.0, 7.0)]) {
      circle(x, y, r, _wh);
    }
    // .paw-r about 76,84: beg waves (catWave .5s), groom is lifted to the mouth
    final beg = f('beg'), groom = f('groom');
    around(76, 84, () {
      if (beg) {
        rot(_lerp(-138, -166, _alt(t, .5)));
      } else if (groom) {
        rot(-172);
        c.translate(1, 3);
      }
    }, () {
      final r = rrect(71, 80, 9, 22, 4.5);
      c.drawRRect(r, Paint()..color = _fur);
      if (beg || groom) {
        c.drawRRect(r, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7
          ..color = const Color(0xFFE4D8C6));
      }
      ellipse(75.5, 101.6, 6.2, 3.6, _paw);
    });
  }

  // ---------------------------------------------------------------- loaf

  void _loaf() {
    final s = f('breathe') ? _lerp(1, 1.07, _alt(t, 2.4)) : 1.0;
    around(66, 104, () => c.scale(1, s), () {
      ellipse(66, 90, 39, 15, _fur);
      for (final (x, y, r) in const [(40.0, 83.0, 10.0), (56.0, 78.5, 11.0), (74.0, 79.5, 10.5), (30.0, 92.0, 8.0)]) {
        circle(x, y, r, _fur);
      }
      ellipse(62, 99, 30, 5, _fur2);
    });
    stroke(_p('M30 93 C 22 107 62 108 88 101.500'), _tail, 12.5);
    stroke(_p('M32 95 C 30 104 62 104.500 86 100'), _cream2, 5);
  }

  // ---------------------------------------------------------------- head

  void _headPos() {
    // .head-pos about 102,52 — eat (latest) > vert > pose
    around(102, 52, () {
      if (f('eat')) {
        c.translate(5, 23);
        rot(16);
      } else if (f('vert')) {
        rot(90);
      } else if (look.pose == CatPose.sit) {
        c.translate(-32, -8);
      } else if (look.pose == CatPose.loaf) {
        c.translate(-4, 33);
        rot(5);
      }
    }, () => around(102, 52, _headAnim, _head));
  }

  /// .head: bop (later rule) > groom lick.
  void _headAnim() {
    if (f('bop')) {
      rot(_lerp(-5, 5, _alt(t, .5)));
    } else if (f('groom')) {
      final k = _alt(t, .42);
      rot(_lerp(8, 14, k));
      c.translate(0, _lerp(4, 7, k));
    }
  }

  void _head() {
    // ears
    double elR = 0, elY = 0, erR = 0, erY = 0;
    switch (x) {
      case CatExpr.angry:
        (elR, elY, erR, erY) = (-34, 3, 34, 3);
      case CatExpr.sad:
        (elR, elY, erR, erY) = (-20, 2, 20, 2);
      case CatExpr.wide:
        (elR, elY, erR, erY) = (4, -1, -4, -1);
      case CatExpr.neutral:
        erR = _keys(t, 7, const [(0, 0), (.91, 0), (.93, 14), (.95, -4), (.97, 10), (1, 0)]);
      default:
    }
    around(92, 30, () {
      rot(elR);
      c.translate(0, elY);
    }, () {
      fill(_p('M82 35 L85.500 12 Q87 8.500 90 11.500 L102 28 Z'), _flame);
      fill(_p('M86 30.500 L88 17 L96.500 28 Z'), _inner);
      stroke(_p('M86 31 l-4.500 -5.500 M88.500 29.500 l-2.500 -6.500'), const Color(0xFFFFFFFF), 1.2, opacity: .9);
    });
    around(112, 30, () {
      rot(erR);
      c.translate(0, erY);
    }, () {
      fill(_p('M122 35 L118.500 12 Q117 8.500 114 11.500 L102 28 Z'), _flame);
      fill(_p('M118 30.500 L116 17 L107.500 28 Z'), _inner);
      stroke(_p('M118 31 l4.500 -5.500 M115.500 29.500 l2.500 -6.500'), const Color(0xFFFFFFFF), 1.2, opacity: .9);
    });
    ellipse(102, 46, 24, 20.5, _fur);
    ellipse(102, 52.5, 27.5, 14.5, _fur);
    fill(_p('M77.500 47 l-8.500 2.500 l7 3.500 l-6.500 4.500 l9 1.500 l-3.500 5 l10.500 -2.500 z'), _fur);
    fill(_p('M126.500 47 l8.500 2.500 l-7 3.500 l6.500 4.500 l-9 1.500 l3.500 5 l-10.500 -2.500 z'), _fur);
    if (!f('away')) _face();
  }

  void _face() {
    fill(_p('M93.500 28.500 Q102 24.500 110.500 28.500 Q108.500 38 106 46 Q102 48.500 98 46 Q95.500 38 93.500 28.500 Z'), _cream, .9);
    stroke(_p('M99.200 29 Q100 37 100.600 44 M104.800 29 Q104 37 103.400 44'), _fur, 1.3, round: false, opacity: .75);
    fill(_p('M98 43.500 Q102 41 106 43.500 L106 51.500 Q102 54.500 98 51.500 Z'), _tan, .82);
    ellipse(102, 58.5, 8.8, 5.6, _wh);
    _eye(91, left: true);
    _eye(113, left: false);
    final nose = _p('M99.200 53.300 h5.600 l-2.800 3.300 z');
    fill(nose, _pink);
    stroke(nose, const Color(0xFFDE8C92), .7, round: false, roundJoin: true);
    // mouths: eat / open -> m-open, happy -> m-happy, else m-grump
    final open = x == CatExpr.open || f('eat');
    if (open) {
      final munch = f('eat') ? _lerp(.35, 1, _alt(t, .28)) : 1.0;
      around(102, 60, () => c.scale(1, munch), () {
        ellipse(102, 60.4, 3.1, 3.3, const Color(0xFF9A4A58));
        ellipse(102, 62, 1.9, 1.3, const Color(0xFFE98A96));
        fill(_p('M99.900 57.900 l.9 2 l.9 -2 z M102.300 57.900 l.9 2 l.9 -2 z'), const Color(0xFFFFFFFF));
      });
    }
    if (x == CatExpr.happy) {
      stroke(_p('M102 56.600 v1.300 M97.400 58.800 Q99.800 61.800 102 58 Q104.200 61.800 106.600 58.800'), _line, 1.25, roundJoin: true);
    } else if (!open) {
      stroke(_p('M102 56.600 v1.700 M97 61.600 Q99.400 58.200 102 58.400 Q104.600 58.200 107 61.600'), _line, 1.25, roundJoin: true);
    }
    stroke(_p('M92.500 57 L76 53.500 M92.500 59 L75 59 M93 61 L77 65 M111.500 57 L128 53.500 M111.500 59 L129 59 M111 61 L127 65'),
        const Color(0xFFD2C5B5), .7);
  }

  void _eye(double cx, {required bool left}) {
    final closed = x == CatExpr.happy || x == CatExpr.sleep;
    final ball = Rect.fromCenter(center: Offset(cx, 48), width: 11.2, height: 10.8);
    if (!closed) {
      c.save();
      c.clipPath(Path()..addOval(ball));
      ellipse(cx, 48, 5.6, 5.4, const Color(0xFFA8CDEE));
      ellipseStroke(cx, 48, 5.6, 5.4, const Color(0xFF86AEDA), 1.1);
      // .look: translate(--ex, --ey); sad looks down
      final look = x == CatExpr.sad ? const Offset(0, 1.2) : eye;
      c.save();
      c.translate(look.dx, look.dy);
      final (psx, psy) = switch (x) { CatExpr.angry => (.5, 1.0), CatExpr.wide => (1.5, 1.2), _ => (1.0, 1.0) };
      around(cx, 48, () => c.scale(psx, psy), () => ellipse(cx, 48, 2.3, 3.8, const Color(0xFF262B36)));
      circle(cx - 1.7, 46.2, 1.15, const Color(0xFFFFFFFF));
      c.restore();
      // lid
      double ly = 3.4, lr = 0;
      switch (x) {
        case CatExpr.neutral:
          ly = _keys(t, 5.2, const [(0, 3.4), (.94, 3.4), (.965, 10), (1, 3.4)]);
        case CatExpr.wide:
          ly = -2.5;
        case CatExpr.angry:
          (ly, lr) = (4, left ? 18 : -18);
        case CatExpr.sad:
          (ly, lr) = (3.6, left ? -16 : 16);
        default:
      }
      around(cx, 48, () {
        c.translate(0, ly);
        if (lr != 0) rot(lr);
      }, () {
        final a = _n(cx - 9), b = _n(cx + 9), m = _n(cx);
        fill(_p('M$a 30 H$b V43.2 Q$m 44.6 $a 43.2 Z'), _fur);
        stroke(_p('M$a 43.2 Q$m 44.6 $b 43.2'), const Color(0xFF7A685B), 1.2, round: false);
      });
      c.restore();
      ellipseStroke(cx, 48, 5.6, 5.4, const Color(0xFFB9A592), .45);
    } else {
      final a = _n(cx - 5), b = _n(cx + 5), m = _n(cx);
      if (x == CatExpr.happy) {
        stroke(_p('M$a 49.6 Q$m 43.6 $b 49.6'), const Color(0xFF5E4E44), 1.9);
      } else {
        stroke(_p('M$a 47.4 Q$m 51 $b 47.4'), const Color(0xFF5E4E44), 1.7);
      }
    }
  }
}

// ------------------------------------------------------------------ props

void _fit(Canvas c, Size s, double w, double h, void Function() body) {
  final k = math.min(s.width / w, s.height / h);
  c.save();
  c.translate((s.width - w * k) / 2, (s.height - h * k) / 2);
  c.scale(k);
  body();
  c.restore();
}

/// The food bowl (44x22 viewBox); [fill] 0..1 shrinks the kibble.
void paintBowl(Canvas c, Size s, double fill) => _fit(c, s, 44, 22, () {
      fill = fill.clamp(0.0, 1.0);
      c.drawOval(Rect.fromCenter(center: const Offset(22, 7), width: (15 * fill + 1) * 2, height: (4.2 * fill + .4) * 2),
          Paint()..color = const Color(0xFFB9793F));
      final kib = Paint()..color = const Color(0xFFD99A58);
      if (fill > .25) {
        c.drawCircle(const Offset(15, 5.5), 2.4, kib);
        c.drawCircle(const Offset(21, 4.2), 2.6, kib);
        c.drawCircle(const Offset(27.5, 5.3), 2.4, kib);
      }
      if (fill > .6) {
        c.drawCircle(const Offset(18, 3), 2.2, kib);
        c.drawCircle(const Offset(24.5, 2.8), 2.2, kib);
      }
      final glass = _p('M3 7 H41 C41 16 35 21 29 21 H15 C9 21 3 16 3 7 Z');
      c.drawPath(glass, Paint()..color = const Color(0x57FFFFFF));
      c.drawPath(glass, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = const Color(0xE6FFFFFF));
      c.drawPath(
          _p('M7 10 C9 16 13 18.500 16 18.500'),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xCCFFFFFF));
    });

/// A fish-shaped treat (18x12 viewBox).
void paintTreat(Canvas c, Size s) => _fit(c, s, 18, 12, () {
      final p = _p('M1 6 C4 1.500 10 1 13 4 L17 1.500 V10.500 L13 8 C10 11 4 10.500 1 6 Z');
      c.drawPath(p, Paint()..color = const Color(0xFFF2B56B));
      c.drawPath(p, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFFC98636));
      c.drawCircle(const Offset(5, 5), 1, Paint()..color = const Color(0xFF7A4B16));
    });

/// A filled heart (24x24 viewBox).
void paintHeart(Canvas c, Size s, Color color) => _fit(c, s, 24, 24, () {
      c.drawPath(_p('M12 20.500s-8-4.900-8-10.700A4.300 4.300 0 0 1 12 7.600a4.300 4.300 0 0 1 8 2.200c0 5.800-8 10.700-8 10.700z'),
          Paint()..color = color);
    });

/// The red anger mark (24x24 viewBox).
void paintAnger(Canvas c, Size s) => _fit(c, s, 24, 24, () {
      c.drawPath(
          _p('M5 9c3 0 4-1 4-4M19 9c-3 0-4-1-4-4M5 15c3 0 4 1 4 4M19 15c-3 0-4 1-4 4'),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.8
            ..strokeCap = StrokeCap.round
            ..color = const Color(0xFFFF5A5F));
    });

/// A white music note (24x24 viewBox).
void paintNote(Canvas c, Size s) => _fit(c, s, 24, 24, () {
      const w = Color(0xFFFFFFFF);
      c.drawPath(
          _p('M9 18V5.500l10-2V15'),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = w);
      c.drawCircle(const Offset(6.5, 18), 3, Paint()..color = w);
      c.drawCircle(const Offset(16.5, 15.5), 3, Paint()..color = w);
    });
