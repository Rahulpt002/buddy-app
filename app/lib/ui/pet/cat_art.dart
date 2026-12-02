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

enum CatExpr { neutral, happy, wide, sad, angry, sleep, open, blink }

/// What the cat looks like right now.
/// flags: walk run air vert climb held crouch knead puff stretch eat beg groom bop breathe away
/// scratch spin paw highfive carry. [wear]: 'collar' | 'bowtie' | 'hat' (drawn in every pose).
@immutable
class CatLook {
  const CatLook(
      {this.pose = CatPose.sit, this.expr = CatExpr.neutral, this.mood = 'content', this.flags = const {}, this.wear});
  final CatPose pose;
  final CatExpr expr;
  final String mood;
  final Set<String> flags;
  final String? wear;

  bool has(String f) => flags.contains(f);

  @override
  bool operator ==(Object other) =>
      other is CatLook &&
      other.pose == pose &&
      other.expr == expr &&
      other.mood == mood &&
      other.wear == wear &&
      other.flags.length == flags.length &&
      other.flags.containsAll(flags);

  @override
  int get hashCode => Object.hash(pose, expr, mood, wear, Object.hashAllUnordered(flags));

  @override
  String toString() => 'CatLook(${pose.name}, ${expr.name}, $mood, ${flags.join(' ')}${wear == null ? '' : ', wear $wear'})';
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
    this.beat,
    this.groove = 1,
    this.rise = 1,
  });

  final CatLook look;
  final double t;
  final double since;
  final Offset eye;
  final double tilt;
  final bool shadow;
  final Shadow shadowStyle;

  /// Dancing (flag `dance`): the music's beat count (beat n is at n.0; the fraction is the phase).
  /// Bounce, sway, head bob, tail and a raised paw all land on the beats. Null = not dancing.
  final double? beat;

  /// How big the dance moves are, 0..1 (the music's loudness; a steady groove is smaller).
  final double groove;

  /// Dancing on two legs (flag `up`): 0 = on four legs .. 1 = fully upright (the hop between).
  final double rise;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final k = math.min(size.width / 140, size.height / 110);
    final dx = (size.width - 140 * k) / 2, dy = (size.height - 110 * k) / 2;
    void draw(Canvas c) {
      c.save();
      c.translate(dx, dy);
      c.scale(k);
      _Cat(c, look, t, since, eye, tilt, beat, groove, rise).draw();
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

/// Keyframes [(offset, value)] with CSS ease-in-out inside each segment, [dur] seconds, repeating.
double _easedKeys(double t, double dur, List<(double, double)> k) {
  final p = (t / dur) % 1;
  for (var i = 1; i < k.length; i++) {
    if (p <= k[i].$1) {
      final (a, va) = k[i - 1];
      final (b, vb) = k[i];
      return b == a ? vb : va + (vb - va) * _ease((p - a) / (b - a));
    }
  }
  return k.last.$2;
}

/// CSS ease-in-out, tolerant of float error at the ends.
double _ease(double p) => Curves.easeInOut.transform(p.clamp(0.0, 1.0));
const _deg = math.pi / 180;

// ------------------------------------------------------------------ the cat

class _Cat {
  _Cat(this.c, this.look, this.t, this.since, this.eye, this.tilt, [this.beat, this.groove = 1, this.rise = 1]);
  final Canvas c;
  final CatLook look;
  final double t, since, tilt;
  final double? beat;
  final double groove, rise;

  /// The dance move (flag `mv-<name>`), '' for the plain bounce / paw / spin.
  String get move {
    for (final fl in look.flags) {
      if (fl.startsWith('mv-')) return fl.substring(3);
    }
    return '';
  }

  /// Dancing on its hind legs (flag `up`), [rise] of the way up.
  bool get upright => dancing && f('up');
  double get _r => upright ? rise.clamp(0.0, 1.0) : 0.0;
  late final DanceFrame dm = danceFrame(move, beat ?? 0, groove.clamp(0.0, 1.0), t);

  /// Dancing to a beat (see [CatPainter.beat]).
  bool get dancing => beat != null && f('dance');

  /// -1..1, swinging from one side on a beat to the other on the next.
  double get swing => math.sin(math.pi * (beat! - .5));

  /// 1 right on a beat, fading to 0 by the next one (the accent).
  double get accent => math.exp(-(beat! - beat!.floorToDouble()) * 9);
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
    void body() => _bob(() {
          if (upright) return _upright();
          switch (look.pose) {
            case CatPose.stand:
              _stand();
            case CatPose.sit:
              _sit();
            case CatPose.loaf:
              _loaf();
          }
          _headPos();
        });
    if (dancing && move == 'breaking') {
      // a back spin: upside down on its back (feet in the air), turning round and round
      final turn = _turn(math.cos(math.pi * beat!)); // one full turn every two beats
      return around(70, 86, () {
        c.translate(0, -24); // its back on the ledge, feet in the air
        c.scale(turn, 1);
        rot(180);
      }, body);
    }
    if (f('spin')) {
      // pet_art.css catSpin 1.4s ease-in-out both: two turns about 72,74 (one-shot, from [since])
      return around(72, 74, () => rot(720 * _ease(since / 1.4)), body);
    }
    if (f('scratch')) {
      // reared up against the post: translateY(-3px) rotate(-50deg) about 50,86
      return around(50, 86, () {
        c.translate(0, -3);
        rot(-50);
      }, body);
    }
    around(70, 104, () => rot(inner), body);
  }

  /// .c-bob: stretch (one-shot) > crouch wiggle > run/walk bob > puff (static).
  void _bob(void Function() body) {
    if (dancing) {
      // a hop between beats and a squash right on each one, leaning to alternate sides
      final g = groove.clamp(0.0, 1.0);
      final ph = beat! - beat!.floorToDouble();
      final hop = -g * 5.5 * dm.hop * math.sin(math.pi * ph) - 6 * rise * (1 - rise) * 4 * (upright ? 1 : 0);
      final a = accent;
      return around(70, 104, () {
        c.translate(0, hop);
        rot(g * 7 * swing * dm.sway);
        c.scale((1 + g * .05 * a * dm.squash) * dm.flip, 1 - g * .09 * a * dm.squash);
      }, body);
    }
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
    } else if (f('scratch')) {
      deg = -20;
    } else if (f('spin')) {
      deg = -42;
    } else if (dancing && move == 'heli') {
      deg = -360 * (beat! - beat!.floorToDouble()); // one whirl per beat
    } else if (dancing) {
      deg = 4 + groove.clamp(0.0, 1.0) * 16 * swing + dm.tail; // in time with the music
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
    } else if (f('scratch')) {
      // hind legs stand straight against the body's lean; front paws take turns (alternate / -reverse)
      rotDeg = (name == 'nr' || name == 'lr') ? 50 : _lerp(-38, 6, _alt(t, .36, reverse: name == 'lf'));
    } else if (f('spin')) {
      final runA = name == 'nr' || name == 'lr';
      rotDeg = runA ? _keys(t, .26, const [(0, 44), (.5, -30), (1, 44)]) : _keys(t, .26, const [(0, -44), (.5, 30), (1, -44)]);
    } else if (dancing && move == 'breaking') {
      // on its back: legs kicking in the air, two kicks a beat
      rotDeg = (aGroup ? 1 : -1) * 40 * math.sin(2 * math.pi * beat! * 2);
    } else if (dancing && move == 'moon') {
      // moonwalk: the legs walk forwards in time while the cat slides backwards
      rotDeg = (aGroup ? 1 : -1) * 26 * swing;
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

  // ---------------------------------------------------------------- dancing on two legs

  /// How far the body leans back about the hip when upright (degrees, counter-clockwise).
  double get _upRot => -58 * _r;

  /// Upright: the hind legs stand straight down on the ledge, the body rotates up about the hip,
  /// the head stays level, and the front legs become arms on the body's two sides (so it reads
  /// as dancing facing you): `armNear` is the right arm, `armFar` the left.
  void _upright() {
    final r = _r, d = dm;
    c.save();
    c.translate(20 * r + d.hipX * r, 0);
    _hind(51, 77, 11, 25, 56, 80, d.legFar, far: true);
    final arms = r >= .5;
    around(46, 84, () => rot(_upRot + d.lean * r), () {
      _standTail();
      if (!arms) _leg('lf', 81, 86, 80, far: true);
      ellipse(64, 72, 31, 19, _fur);
      ellipse(62, 86, 24, 7, _fur2);
      for (final (x, y, rr) in const [(40.0, 66.0, 9.0), (36.0, 75.0, 8.0), (50.0, 87.5, 7.0), (62.0, 89.5, 7.0), (74.0, 88.5, 7.0), (52.0, 57.0, 7.0), (66.0, 55.0, 7.0)]) {
        circle(x, y, rr, _fur);
      }
      circle(45, 80, 9.5, _fur);
      circle(92, 80, 8.5, _fur);
      circle(88, 77, 11, _wh);
      circle(93, 68, 10, _wh);
      circle(85, 63, 8.5, _wh);
      if (!arms) _leg('nf', 88, 94, 84);
      _headPos();
    });
    _hind(40, 80, 12, 24, 46, 84, d.legNear);
    if (arms) {
      // shoulders on the torso's left and right edges, moving with the lean
      final l = d.lean * r * _deg;
      Offset sh(double dx, double dy) =>
          Offset(46 + dx * math.cos(l) - dy * math.sin(l), 84 + dx * math.sin(l) + dy * math.cos(l));
      _arm(sh(-14, -34), d.armFar, far: true);
      _arm(sh(26, -36), d.armNear);
    }
    c.restore();
  }

  /// A hind leg standing straight down (screen frame), knee bounce / twist by [deg].
  void _hind(double x, double y, double w, double h, double px, double py, double deg, {bool far = false}) {
    // a kick (raised well up) reaches out past the belly
    final stretch = deg < -70 ? 1 + (dm.kick - 1) * ((-deg - 70) / 30).clamp(0.0, 1.0) : 1.0;
    around(px, py, () {
      rot(deg);
      if (stretch != 1) c.scale(1, stretch);
    }, () {
      c.drawRRect(rrect(x, y, w, h, w / 2), Paint()..color = far ? const Color(0xFFE9DDCC) : _fur);
      if (!far) ellipse(x + 6.8, 101.6, 7.4, 3.7, _paw);
    });
  }

  /// An arm from [shoulder], at angle [a] on screen (degrees clockwise from hanging straight
  /// down: -90 points right, 90 left, 180 straight up), with a paw at the end.
  void _arm(Offset shoulder, double a, {bool far = false}) {
    const len = 29.0, w = 11.0;
    around(shoulder.dx, shoulder.dy, () => rot(a), () {
      final col = far ? const Color(0xFFF1E7D9) : _fur;
      c.drawRRect(rrect(shoulder.dx - w / 2, shoulder.dy - 3, w, len, w / 2), Paint()..color = col);
      c.drawRRect(
          rrect(shoulder.dx - w / 2, shoulder.dy - 3, w, len, w / 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = .8
            ..color = const Color(0xFFE4D8C6));
      ellipse(shoulder.dx, shoulder.dy + len - 4, 6.6, 5.2, far ? const Color(0xFFEAD7BF) : _paw);
    });
  }

  // ---------------------------------------------------------------- sitting body

  void _sit() {
    final flick = mood == 'angry' || f('away');
    final deg = flick
        ? _lerp(-9, 12, _alt(t, .28))
        : dancing
            ? 2 + groove.clamp(0.0, 1.0) * 12 * swing
            : _lerp(-4, 7, _alt(t, 2.2));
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
    final beg = f('beg'), groom = f('groom'), five = f('highfive'), paw = f('paw');
    around(76, 84, () {
      if (beg) {
        rot(_lerp(-138, -166, _alt(t, .5)));
      } else if (five) {
        c.translate(13, -13);
        rot(-138);
        c.scale(1.16);
      } else if (paw) {
        c.translate(9, -8);
        // dancing: the raised paw waves in time
        rot(dancing ? -120 + groove.clamp(0.0, 1.0) * 20 * swing : -120);
      } else if (groom) {
        rot(-172);
        c.translate(1, 3);
      }
    }, () {
      final r = rrect(71, 80, 9, 22, 4.5);
      c.drawRRect(r, Paint()..color = _fur);
      if (beg || groom || five || paw) {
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
      if (upright) {
        rot(-(_upRot + dm.lean * _r)); // stays level while the body leans back
      } else if (f('scratch')) {
        rot(22);
      } else if (f('eat')) {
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
    if (dancing) {
      // nods down on each beat and tilts against the body's lean (or the move's own head)
      final g = groove.clamp(0.0, 1.0);
      if (dm.head != null) {
        rot(dm.head!);
        c.translate(0, dm.headY);
      } else {
        rot(-g * 9 * swing);
        c.translate(0, g * 3 * accent);
      }
    } else if (f('bop')) {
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
    if (dancing && dm.ears != 0) {
      elR += dm.ears;
      erR -= dm.ears;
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
    _accessories();
  }

  // ---------------------------------------------------------------- accessories (pet_art.js ACC)

  void _accessories() {
    final w = look.wear;
    if (w == 'collar') {
      stroke(_p('M80.5 61 Q102 75 123.5 61'), const Color(0xFFD9474F), 4.2);
      stroke(_p('M82.5 59.8 Q102 72.6 121.5 59.8'), const Color(0xFFF07A80), 1, opacity: .8);
      circle(102, 70.6, 3, const Color(0xFFF2C14E));
      ellipseStroke(102, 70.6, 3, 3, const Color(0xFFC9921C), .8);
      stroke(_p('M100.4 71.4 h3.2'), const Color(0xFF9A6B12), .7);
      circle(101, 69.6, .8, const Color(0xD9FFFFFF));
    } else if (w == 'bowtie') {
      fill(_p('M102 69 L91 63.5 Q89 69 91 74.5 Z M102 69 L113 63.5 Q115 69 113 74.5 Z'), const Color(0xFF2E4A8F));
      stroke(_p('M93 65.5 Q92 69 93 72.5 M111 65.5 Q112 69 111 72.5'), const Color(0xFF5B7BC4), 1, opacity: .8);
      c.drawRRect(rrect(99.4, 66.4, 5.2, 5.2, 1.6), Paint()..color = const Color(0xFF22386E));
      circle(96, 67.6, .7, const Color(0xB3FFFFFF));
      circle(108, 70.4, .7, const Color(0xB3FFFFFF));
    } else if (w == 'hat') {
      fill(_p('M88.5 30 Q89 13 102 12 Q115 13 115.5 30 Z'), const Color(0xFFE86A7A));
      stroke(_p('M93.5 29 Q93.5 17 98 14.5 M102 29 V12.5 M110.5 29 Q110.5 17 106 14.5'), const Color(0xFFC9505F), 1,
          round: false, opacity: .7);
      c.drawRRect(rrect(86.5, 26.5, 31, 6, 3), Paint()..color = const Color(0xFFC9505F));
      // stroke-dasharray 1.6 1.6 along y 29.5 from 89 to 115
      for (var x0 = 89.0; x0 < 115; x0 += 3.2) {
        stroke(_p('M${_n(x0)} 29.5 H${_n(math.min(x0 + 1.6, 115))}'), const Color(0xFFE86A7A), .8, round: false, opacity: .9);
      }
      circle(102, 10.5, 4.6, const Color(0xFFFFF4E6));
      circle(100.6, 9.2, 1.4, const Color(0xFFFFFFFF));
      stroke(_p('M92 20 Q94 16 97.5 14.8'), const Color(0xFFFFFFFF), 1.2, opacity: .45);
    }
    _moreAccessories(w);
    if (f('carry')) {
      circle(102, 61.5, 4.6, const Color(0xFFF5C542));
      ellipseStroke(102, 61.5, 4.6, 4.6, const Color(0xFFC99A1E), .9);
      fill(_p('M99.3 61.5 C100.3 60.2 102 60.1 102.9 61.1 L104.2 60.1 V62.9 L102.9 61.9 C102 62.9 100.3 62.8 99.3 61.5 Z'),
          const Color(0xFFC9921C));
      circle(100.6, 59.9, .8, const Color(0xCCFFFFFF));
    }
  }

  // ---------------------------------------------------------------- the bigger wardrobe (head | neck | face)

  Path _star(double cx, double cy, double r) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5, rr = i.isEven ? r : r * .45;
      final o = Offset(cx + rr * math.cos(a), cy + rr * math.sin(a));
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  void _flower(double x, double y, Color col) {
    for (var k = 0; k < 5; k++) {
      final a = k * 2 * math.pi / 5 - math.pi / 2;
      circle(x + 2.2 * math.cos(a), y + 2.2 * math.sin(a), 1.8, col);
    }
    circle(x, y, 1.25, const Color(0xFFF2A541));
  }

  void _moreAccessories(String? w) {
    const white = Color(0xFFFFFFFF);
    switch (w) {
      case 'bandana':
        fill(_p('M81 60.5 Q102 71 123 60.5 L119 66 Q110 76 102 84 Q94 76 85 66 Z'), const Color(0xFF2F86C9));
        stroke(_p('M81.5 60.8 Q102 71.2 122.5 60.8'), const Color(0xFF1F6AA6), 2.4);
        for (final (x, y) in const [(94.0, 69.0), (102.0, 72.5), (110.0, 69.0), (98.0, 77.0), (106.0, 77.0), (102.0, 80.5)]) {
          circle(x, y, .95, const Color(0xE6FFFFFF));
        }
      case 'scarf':
        const m = Color(0xFFF2A541), r = Color(0xFFD9473F);
        fill(_p('M108 67 L118.5 68.5 L120.5 88.5 L111 89.5 Z'), m);
        stroke(_p('M109.4 74.5 L119.2 75.6 M110 81 L119.8 82.2'), r, 1.8, round: false);
        stroke(_p('M112 89.5 v3 M114.6 89.3 v3 M117.2 89 v3 M119.8 88.7 v3'), m, 1.1);
        stroke(_p('M80 61.5 Q102 77 124 61.5'), m, 7.5);
        stroke(_p('M86.5 63.6 l1.4 6.2 M95.5 66.6 l.7 6.6 M104.5 67.4 l-.2 6.6 M113.5 65.2 l-1 6.4'), r, 2, round: false);
        stroke(_p('M84 61 Q102 73 120 61'), white, 1, opacity: .45);
      case 'crown':
        const gold = Color(0xFFF5C542), dark = Color(0xFFC9921C);
        final cr = _p('M87.5 30 L86 15.5 L94.5 22 L102 10 L109.5 22 L118 15.5 L116.5 30 Z');
        fill(cr, gold);
        stroke(cr, dark, 1, roundJoin: true);
        c.drawRRect(rrect(87, 25.5, 30, 5.5, 1.5), Paint()..color = const Color(0xFFE5AE2B));
        circle(86, 15, 1.8, gold);
        circle(102, 9.4, 2, gold);
        circle(118, 15, 1.8, gold);
        circle(102, 28.2, 1.9, const Color(0xFFE5475A));
        circle(94, 28.2, 1.4, const Color(0xFF4F8FE8));
        circle(110, 28.2, 1.4, const Color(0xFF4FC28A));
        stroke(_p('M89.6 18 L90.6 25.4'), white, 1, opacity: .55);
      case 'flowers':
        stroke(_p('M84 31 Q102 18 120 31'), const Color(0xFF5BAE5A), 1.4);
        for (final (x, y, a) in const [(90.0, 26.6, -35.0), (98.0, 23.2, -12.0), (106.0, 23.2, 12.0), (114.0, 26.6, 35.0)]) {
          around(x, y, () => rot(a), () => ellipse(x, y, 3, 1.3, const Color(0xFF6DBF67)));
        }
        const cols = [Color(0xFFFF8FB1), Color(0xFFFFD45C), Color(0xFFB79CFF), Color(0xFFFFFFFF), Color(0xFFFF8FB1)];
        const pts = [(86.0, 29.5), (93.5, 24.8), (102.0, 23.0), (110.5, 24.8), (118.0, 29.5)];
        for (var i = 0; i < pts.length; i++) {
          _flower(pts[i].$1, pts[i].$2, cols[i]);
        }
      case 'partyhat':
        around(104, 28, () => rot(12), () {
          fill(_p('M93 28 L103 2.5 L114 28 Z'), const Color(0xFF6B8CFF));
          stroke(_p('M96.6 19.6 L110 21.4 M99.6 11.8 L106.9 12.9'), const Color(0xFFFFD45C), 2.4, round: false);
          circle(99.5, 24.5, .9, white);
          circle(106.4, 16.5, .9, white);
          c.drawRRect(rrect(92, 26.5, 23, 3.4, 1.7), Paint()..color = const Color(0xFFFF7AAE));
          circle(103, 2.5, 3.2, const Color(0xFFFF7AAE));
          circle(102, 1.6, 1, const Color(0xCCFFFFFF));
        });
      case 'hairbow':
        around(113, 26, () => rot(-15), () {
          fill(_p('M113 26 L104.5 20.5 Q102.5 26 104.5 31.5 Z M113 26 L121.5 20.5 Q123.5 26 121.5 31.5 Z'),
              const Color(0xFFFF7AAE));
          stroke(_p('M106.5 22.5 Q105.5 26 106.5 29.5 M119.5 22.5 Q120.5 26 119.5 29.5'), const Color(0xFFE0558F), .9,
              opacity: .8);
          c.drawRRect(rrect(110.8, 23.6, 4.4, 4.8, 1.6), Paint()..color = const Color(0xFFE0558F));
          circle(107.6, 23.4, .7, const Color(0xCCFFFFFF));
        });
      case 'wizard':
        ellipse(102, 29.5, 19, 4.2, const Color(0xFF5B3FA0));
        ellipseStroke(102, 29.5, 19, 4.2, const Color(0xFF8C70DE), .8);
        fill(_p('M90 29 Q95 14 101 4 Q104 -1 110 1.5 Q113 3 112.5 6 Q109 4.5 107 7 Q108.5 18 114 29 Z'),
            const Color(0xFF6E4FC2));
        fill(_p('M91.5 25 Q102 22.5 112.5 25 L113.5 28.5 Q102 26 90.5 28.5 Z'), const Color(0xFFF2C14E));
        for (final (x, y, r) in const [(98.0, 16.0, 2.4), (105.5, 12.0, 1.8), (104.0, 20.0, 1.5)]) {
          fill(_star(x, y, r), const Color(0xFFFFE08A));
        }
        stroke(_p('M95 20 Q97.5 12 101 6.5'), white, 1, opacity: .4);
      case 'headphones':
        const dark = Color(0xFF2E3038), mid = Color(0xFF474A55);
        stroke(_p('M79 46 C76 22 86 5 102 5 C118 5 128 22 125 46'), dark, 3.6);
        stroke(_p('M90 8.6 C96 6 108 6 114 8.6'), mid, 4.2);
        stroke(_p('M79.2 40 V46 M124.8 40 V46'), const Color(0xFF8B8F9C), 1.4, round: false);
        for (final x in const [78.5, 125.5]) {
          ellipse(x, 52, 5.4, 8.6, dark);
          ellipseStroke(x, 52, 3.4, 6.2, mid, 1.2);
        }
        stroke(_p('M76.6 46.5 Q75.8 52 76.8 56.5 M123.6 46.5 Q122.8 52 123.8 56.5'), white, .9, opacity: .35);
      case 'sunglasses':
        if (f('away')) return;
        const lens = Color(0xFF1E2230);
        stroke(_p('M79.5 45.5 L84.6 46.6 M119.4 46.6 L124.5 45.5'), lens, 1.4);
        c.drawRRect(rrect(84, 42.6, 14, 10.8, 4.6), Paint()..color = lens);
        c.drawRRect(rrect(106, 42.6, 14, 10.8, 4.6), Paint()..color = lens);
        c.drawRRect(rrect(85, 43.6, 12, 4.4, 2.2), Paint()..color = const Color(0x553E5A8C));
        c.drawRRect(rrect(107, 43.6, 12, 4.4, 2.2), Paint()..color = const Color(0x553E5A8C));
        stroke(_p('M98 46.2 Q102 44.2 106 46.2'), lens, 1.6);
        stroke(_p('M86.4 45.4 L89.8 44.6 M108.4 45.4 L111.8 44.6'), white, 1.1, opacity: .6);
    }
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
    if (x == CatExpr.happy || x == CatExpr.blink) {
      stroke(_p('M102 56.600 v1.300 M97.400 58.800 Q99.800 61.800 102 58 Q104.200 61.800 106.600 58.800'), _line, 1.25, roundJoin: true);
    } else if (!open) {
      stroke(_p('M102 56.600 v1.700 M97 61.600 Q99.400 58.200 102 58.400 Q104.600 58.200 107 61.600'), _line, 1.25, roundJoin: true);
    }
    stroke(_p('M92.500 57 L76 53.500 M92.500 59 L75 59 M93 61 L77 65 M111.500 57 L128 53.500 M111.500 59 L129 59 M111 61 L127 65'),
        const Color(0xFFD2C5B5), .7);
  }

  void _eye(double cx, {required bool left}) {
    final wink = f('wink') && !left;
    final closed = x == CatExpr.happy || x == CatExpr.sleep || wink;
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
        case CatExpr.blink:
          // pet_art.css catSlowBlink 2.4s ease-in-out: 0% 3.4, 45%-60% 10 (closed), 100% 3.4
          final p = (t / 2.4) % 1;
          ly = p < .45 ? _lerp(3.4, 10, _ease(p / .45)) : p <= .6 ? 10 : _lerp(10, 3.4, _ease((p - .6) / .4));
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
      if (x == CatExpr.blink) {
        // pet_art.css catBlinkLine: the closed-eye line fades in while the lids are shut
        final op = _easedKeys(t, 2.4, const [(0, 0), (.38, 0), (.45, 1), (.6, 1), (.67, 0), (1, 0)]);
        if (op > 0) {
          stroke(_p('M${_n(cx - 5)} 47.4 Q${_n(cx)} 51 ${_n(cx + 5)} 47.4'), const Color(0xFF5E4E44), 1.7, opacity: op);
        }
      }
    } else {
      final a = _n(cx - 5), b = _n(cx + 5), m = _n(cx);
      if (x == CatExpr.happy || wink) {
        stroke(_p('M$a 49.6 Q$m 43.6 $b 49.6'), const Color(0xFF5E4E44), 1.9);
      } else {
        stroke(_p('M$a 47.4 Q$m 51 $b 47.4'), const Color(0xFF5E4E44), 1.7);
      }
    }
  }
}

// ------------------------------------------------------------------ dance moves

/// A turn on the spot drawn as a horizontal flip: never thinner than 30% (edge-on it'd vanish).
double _turn(double c) => (c >= 0 ? 1 : -1) * math.max(.3, math.sqrt(c.abs()));

/// One dance frame: the angles a move calls for at a beat (degrees; arms on screen, clockwise
/// from hanging down: -90 points right, 90 left, 180 up; `armNear` is the right arm). Every key pose lands ON a beat; between beats
/// the limbs ease from one to the next.
class DanceFrame {
  DanceFrame({
    this.armNear = -20,
    this.armFar = 20,
    this.lean = 0,
    this.hipX = 0,
    this.legNear = 0,
    this.legFar = 0,
    this.head,
    this.headY = 0,
    this.ears = 0,
    this.tail = 0,
    this.hop = 1,
    this.sway = 1,
    this.squash = 1,
    this.flip = 1,
    this.kick = 1,
  });
  final double armNear, armFar, lean, hipX, legNear, legFar, headY, ears, tail, hop, sway, squash;

  /// Horizontal scale (1 = as drawn, -1 = turned round): a turn on the spot is a flip through 0.
  final double flip;

  /// How far a kicking leg reaches (cancan): a raised hind leg is stretched this much along itself.
  final double kick;

  /// Head rotation (null = the default nod and tilt).
  final double? head;
}

/// Moves danced upright (flag `up`); the rest are on four legs or sitting.
const uprightMoves = {'hop2', 'disco', 'air', 'clap', 'robot', 'floss', 'twist', 'shimmy', 'jazz', 'ymca', 'sprinkler',
  'chicken', 'guitar', 'cancan', 'wave', 'salsa', 'dab', 'bow', 'slip'};

/// What [move] looks like at [beat] (beat n at n.0) with moves [g] big (0..1); [t] = seconds.
DanceFrame danceFrame(String move, double beat, double g, double t) {
  final n = beat.floor(), ph = beat - n;
  final e = _ease(ph);
  // -1..1, at one side on a beat and the other on the next
  final sw = math.sin(math.pi * (beat - .5));
  // pattern values held ON each beat, eased between: beat k is at p[k % len]
  double keyed(List<double> p) {
    final a = p[n % p.length], b = p[(n + 1) % p.length];
    return a + (b - a) * e;
  }

  // snaps to the new value in the first 12% of the beat, then holds (robot)
  double snap(List<double> p) {
    final a = p[(n - 1) % p.length], b = p[n % p.length];
    return a + (b - a) * _ease((ph / .12).clamp(0.0, 1.0));
  }

  final k = .55 + .45 * g; // bigger music, bigger moves
  switch (move) {
    case 'hop2': // upright, bouncing, arms swinging opposite each other
      return DanceFrame(armNear: -30 + 50 * sw * k, armFar: 30 + 50 * sw * k, lean: 4 * sw, legNear: 7 * sw, legFar: -7 * sw,
          hop: 1.5, sway: .4);
    case 'disco': // one paw points up and forward, then down across the body; hips sway
      return DanceFrame(
          armNear: keyed(const [-145, 35]), armFar: 35, lean: keyed(const [-9, 7]) * k, hipX: keyed(const [-2.5, 2.5]),
          head: keyed(const [-10, 8]), sway: .3);
    case 'air': // both paws up, waving side to side
      return DanceFrame(armNear: -152 + 22 * sw * k, armFar: 152 + 22 * sw * k, lean: 5 * sw, sway: .4);
    case 'clap': // paws meet in front of the chest on every beat
      final together = (math.cos(2 * math.pi * ph) + 1) / 2;
      return DanceFrame(armNear: _lerp(-70, 38, together), armFar: _lerp(70, -38, together), lean: -3 * together,
          hop: .7, sway: .3);
    case 'robot': // stiff right angles, snapping on the beat; the head ticks
      const near = <double>[-90, 0, 180, -90, 0, -90, 180, -90];
      const far = <double>[90, 180, 0, 90, 180, 0, 90, 0];
      return DanceFrame(armNear: snap(near), armFar: snap(far), head: snap(const [-8, 6, 0, -5]), hop: .25, sway: 0,
          squash: .3);
    case 'floss': // both arms swing front and back while the hips go the other way
      return DanceFrame(armNear: 48 * sw * k, armFar: 48 * sw * k, hipX: -5 * sw, lean: 4 * sw, sway: .2);
    case 'twist': // hips and tail twist, paws at the sides
      return DanceFrame(armNear: -42, armFar: 42, hipX: 4 * sw * k, lean: -8 * sw * k, tail: 26 * sw, legNear: 10 * sw,
          legFar: -10 * sw, head: 6 * sw, hop: .5, sway: .2);
    case 'shimmy': // a quick shoulder shake between the beats
      final shake = math.sin(2 * math.pi * 4 * beat) * math.sin(math.pi * ph);
      return DanceFrame(armNear: -62 + 14 * shake, armFar: 62 + 14 * shake, lean: 5 * shake * k, head: -3 * shake,
          hop: .4, sway: .2);
    case 'jazz': // paws out wide, shaking fast
      final j = math.sin(2 * math.pi * t * 9);
      return DanceFrame(armNear: -118 + 9 * j, armFar: 118 - 9 * j, lean: 3 * sw, head: 4 * sw, hop: .6, sway: .3);
    case 'bang': // head banging on four legs: big nods on the beat, ears flopping
      final nod = (math.cos(2 * math.pi * ph) + 1) / 2;
      return DanceFrame(head: 4 + 24 * nod * k, headY: 3 * nod, ears: -24 * nod * k, hop: .5, sway: .4);
    case 'moon': // sliding backwards while the legs walk forwards
      return DanceFrame(hop: .15, sway: .1, squash: .3, head: -4 * sw);
    case 'ymca': // Y, M, C, A: one letter per beat, snapped into place
      return DanceFrame(
          armNear: snap(const [-150, -168, 62, -170]), armFar: snap(const [150, 168, 132, 170]),
          lean: snap(const [0, 0, -9, 0]), head: snap(const [0, 10, -8, -4]), hipX: snap(const [0, 0, -2, 0]),
          hop: .8, sway: .1);
    case 'sprinkler': // one paw behind the head, the other ratchets across in clicks, then sweeps back
      final tick = (beat * 2).floor() % 8; // eight clicks over four beats
      final steps = <double>[-150, -132, -114, -96, -78, -60, -42, -150];
      final a0 = steps[(tick + 7) % 8], a1 = steps[tick];
      final arm = a0 + (a1 - a0) * _ease((((beat * 2) % 1) / .2).clamp(0.0, 1.0));
      return DanceFrame(armNear: arm, armFar: 168, head: (arm + 96) * .12, lean: -3, hop: .3, sway: .1, squash: .5);
    case 'chicken': // beak paws, flapping elbows, then a wiggle down
      final part = n % 4;
      if (part < 2) {
        final beak = math.sin(2 * math.pi * beat * 2).abs(); // paws snap open and shut, twice a beat
        return DanceFrame(armNear: -70 - 14 * beak, armFar: -58 + 14 * beak, head: 6 * beak - 3, hop: .4, sway: .2);
      }
      if (part == 2) {
        final flap = math.sin(2 * math.pi * beat * 4);
        return DanceFrame(armNear: -38 - 26 * flap, armFar: 38 + 26 * flap, lean: 3 * flap, head: -4 * flap, hop: .6, sway: .2);
      }
      final wig = math.sin(2 * math.pi * beat * 3);
      return DanceFrame(armNear: -38, armFar: 38, hipX: 4 * wig, tail: 30 * wig, legNear: 12, legFar: -12, lean: 6 * e,
          hop: .2, sway: .3, squash: 1.6);
    case 'guitar': // air guitar: the neck held out, strumming on the beat, head down on the downbeat
      final strum = math.cos(2 * math.pi * beat * 2);
      final down = n % 4 == 0 ? math.exp(-ph * 4) : 0.0;
      return DanceFrame(armNear: -18 + 22 * strum, armFar: 108, lean: -6 + 10 * down, head: 6 + 18 * down, headY: 3 * down,
          legNear: 6 * sw, legFar: -4, hop: .5, sway: .3);
    case 'cancan': // paws on hips, high kicks: one leg, then the other
      final kickNear = keyed(const [-105, 0]), kickFar = keyed(const [0, -105]);
      return DanceFrame(armNear: -28, armFar: 28, legNear: kickNear * k, legFar: kickFar * k, lean: -6, head: 5 * sw,
          kick: 1.55, hop: .5, sway: .1, squash: .4);
    case 'wave': // arms out, a ripple from one paw through the shoulders to the other (every 2 beats)
      final w = (beat % 2) / 2;
      double bump(double c) => math.exp(-math.pow((w - c) / .11, 2).toDouble());
      return DanceFrame(armFar: 90 + 42 * bump(.12), armNear: -90 - 42 * bump(.88), lean: 9 * bump(.5) - 2,
          head: -10 * bump(.5), headY: -2 * bump(.5), hop: .2, sway: 0, squash: .3);
    case 'salsa': // step, step, turn
      final part = n % 4;
      final turn = part >= 2 ? ((beat % 4) - 2) / 2 : 0.0; // 0..1 over beats 2-4
      return DanceFrame(
          armNear: part >= 2 ? -158 : -60 + 20 * sw, armFar: part >= 2 ? 64 : 60 - 20 * sw,
          hipX: part == 0 ? -4 * e : part == 1 ? 4 * e - 4 : 0, legNear: part == 0 ? -14 * (1 - e) : 0,
          legFar: part == 1 ? -14 * (1 - e) : 0, flip: _turn(math.cos(2 * math.pi * turn)), lean: part >= 2 ? 0 : 4 * sw,
          hop: .4, sway: .2);
    case 'dab': // dab one way, then the other, held on the beat
      final left = n % 2 == 0;
      final hit = _ease((ph / .15).clamp(0.0, 1.0));
      final from = left ? -1.0 : 1.0;
      double mix(double a, double b) => a + (b - a) * hit;
      return left
          ? DanceFrame(armNear: mix(from * -60, 128), armFar: mix(60, 118), head: mix(0, 22), headY: 3 * hit, lean: mix(0, -6),
              hop: .5, sway: 0, squash: .4)
          : DanceFrame(armNear: mix(-60, -118), armFar: mix(from * 60, -128), head: mix(0, -22), headY: 3 * hit, lean: mix(0, 6),
              hop: .5, sway: 0, squash: .4);
    case 'bow': // a curtain call: one arm out, the other sweeps across, a deep bow, then back up
      final part = n % 4;
      final depth = part == 0 ? e : part == 3 ? 1 - e : 1.0;
      return DanceFrame(armFar: 100 - 10 * depth, armNear: -40 + 100 * depth, lean: 27 * depth, head: 32 * depth,
          headY: 5 * depth, hop: 0, sway: 0, squash: .2);
    case 'slip': // losing its footing: arms windmilling, wobbling
      final spin = t * 720;
      return DanceFrame(armNear: -90 + spin, armFar: 90 - spin * 1.3, lean: 14 * math.sin(t * 13), head: 9 * math.sin(t * 17),
          hipX: 3 * math.sin(t * 11), hop: 0, sway: 0, squash: .2);
    case 'breaking': // on its back, legs kicking, spinning round (see _Cat.draw)
      return DanceFrame(hop: 0, sway: 0, squash: .3);
    case 'heli': // the tail whirls round like a helicopter while it bobs (see _Cat._standTail)
      return DanceFrame(hop: 1.2, sway: .2, head: -5 * sw);
    default:
      return DanceFrame();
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

/// The food bowl (44x22 viewBox); [fill] 0..1 shrinks the food. Each food has its own look
/// (kibble pellets, tuna flakes, chicken chunks, cheese wedges, little sardines...); cat milk
/// comes in a saucer instead.
void paintBowl(Canvas c, Size s, double fill, {String food = 'kibble'}) => _fit(c, s, 44, 22, () {
      fill = fill.clamp(0.0, 1.0);
      if (food == 'milk') return _saucer(c, fill);
      final (base, bit) = switch (food) {
        'tuna' => (const Color(0xFFE98C99), const Color(0xFFF7BBC3)),
        'chicken' => (const Color(0xFFD99A3E), const Color(0xFFF3C66B)),
        'cheese' => (const Color(0xFFE9B93A), const Color(0xFFFFD866)),
        'sardines' => (const Color(0xFF7F93A8), const Color(0xFFC9D6E3)),
        'salmon' => (const Color(0xFFE8794F), const Color(0xFFFFA885)),
        'turkey' => (const Color(0xFFB9824F), const Color(0xFFDDAA74)),
        'shrimp' => (const Color(0xFFF08A6E), const Color(0xFFFFB59C)),
        'beef' => (const Color(0xFF8E3F33), const Color(0xFFB65A48)),
        'crab' => (const Color(0xFFD9483B), const Color(0xFFFF7A62)),
        'sushi' => (const Color(0xFFF3EEE4), const Color(0xFFFFFFFF)),
        _ => (const Color(0xFFB9793F), const Color(0xFFD99A58)),
      };
      c.drawOval(Rect.fromCenter(center: const Offset(22, 7), width: (15 * fill + 1) * 2, height: (4.2 * fill + .4) * 2),
          Paint()..color = base);
      final paint = Paint()..color = bit;
      var n = 0;
      void piece(double x, double y, double r) {
        final i = n++;
        switch (food) {
          case 'tuna':
            c.drawOval(Rect.fromCenter(center: Offset(x, y), width: r * 2.4, height: r * 1.44), paint);
          case 'chicken' || 'turkey':
            c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - r * .95, y - r * .8, r * 1.9, r * 1.6), Radius.circular(r * .55)), paint);
            if (food == 'turkey') _ps(c, 'M${x - r * .5} ${y - r * .2} h${r * .9}', const Color(0xFF9C6A3E), .5, op: .6);
          case 'cheese':
            c.drawPath(Path()..moveTo(x - r, y + r * .7)..lineTo(x + r, y + r * .7)..lineTo(x + r * .2, y - r)..close(), paint);
            c.drawCircle(Offset(x + r * .05, y + r * .1), r * .28, Paint()..color = base);
          case 'sardines':
            c.drawOval(Rect.fromCenter(center: Offset(x - r * .3, y), width: r * 2.4, height: r * 1.1), paint);
            c.drawPath(Path()..moveTo(x + r * .8, y)..lineTo(x + r * 1.5, y - r * .55)..lineTo(x + r * 1.5, y + r * .55)..close(), paint);
            c.drawCircle(Offset(x - r * 1.05, y - r * .1), r * .16, Paint()..color = const Color(0xFF3A4656));
          case 'salmon':
            c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - r, y - r * .75, r * 2, r * 1.5), Radius.circular(r * .4)), paint);
            _ps(c, 'M${x - r * .6} ${y - r * .3} l${r * 1.1} ${r * .5} M${x - r * .7} ${y + r * .25} l${r * 1.1} ${r * .45}',
                _white, .45, op: .75);
          case 'shrimp':
            c.drawArc(Rect.fromCircle(center: Offset(x, y), radius: r * .85), 3.6, 4.2, false, Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * .8
              ..strokeCap = StrokeCap.round
              ..color = bit);
            _ps(c, 'M${x - r * .5} ${y - r * .55} l${r * .25} ${r * .45}', _white, .4, op: .7);
          case 'beef':
            c.save();
            c.translate(x, y);
            c.rotate(i.isEven ? .35 : -.3);
            c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-r, -r * .7, r * 2, r * 1.4), Radius.circular(r * .35)), paint);
            c.restore();
          case 'crab':
            c.drawCircle(Offset(x, y), r * .9, paint);
            c.drawPath(Path()..moveTo(x - r * .35, y - r * .95)..lineTo(x + r * .35, y - r * .95)..lineTo(x, y - r * .1)..close(),
                Paint()..color = base);
            c.drawCircle(Offset(x - r * .35, y + r * .2), r * .16, Paint()..color = _white);
          case 'sushi':
            if (i.isEven) {
              c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - r * 1.2, y - r * .3, r * 2.4, r * 1.1), Radius.circular(r * .5)),
                  Paint()..color = _white);
              c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - r * 1.3, y - r * .8, r * 2.6, r * .75), Radius.circular(r * .35)),
                  Paint()..color = const Color(0xFFF08A5D));
            } else {
              c.drawCircle(Offset(x, y), r, Paint()..color = const Color(0xFF2F3B2F));
              c.drawCircle(Offset(x, y), r * .7, Paint()..color = _white);
              c.drawCircle(Offset(x, y), r * .32, Paint()..color = const Color(0xFFF07A8C));
            }
          default:
            c.drawCircle(Offset(x, y), r, paint);
        }
      }

      if (fill > .25) {
        piece(15, 5.5, 2.4);
        piece(21, 4.2, 2.6);
        piece(27.5, 5.3, 2.4);
      }
      if (fill > .6) {
        piece(18, 3, 2.2);
        piece(24.5, 2.8, 2.2);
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

/// Cat milk: a shallow saucer (same 44x22 box as the bowl).
void _saucer(Canvas c, double fill) {
  _pf(c, 'M9 16.5 Q22 22 35 16.5 L33.5 20 Q22 22.5 10.5 20 Z', _white, .55);
  c.drawOval(Rect.fromCenter(center: const Offset(22, 14), width: 42, height: 9), Paint()..color = const Color(0x8CFFFFFF));
  c.drawOval(Rect.fromCenter(center: const Offset(22, 14), width: 42, height: 9), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = const Color(0xE6FFFFFF));
  if (fill > .02) {
    c.drawOval(Rect.fromCenter(center: const Offset(22, 14), width: 32 * fill + 2, height: 6 * fill + .6),
        Paint()..color = const Color(0xFFFFFCF2));
    _ps(c, 'M14 13 Q18 12 22 12.3', const Color(0xFFE9E1CF), .8, op: .8);
  }
  _ps(c, 'M5 13 Q7.5 11 12 10.6', _white, 1.2, op: .8);
}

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

// ------------------------------------------------------------------ game props (pet_art.js)

/// Natural size (viewBox px, scale by the cat's u) of each prop. Every prop is drawn with its
/// bottom edge on the ledge.
const propSizes = <String, Size>{
  'bowl': Size(44, 22),
  'coin': Size(18, 18),
  'yarn': Size(22, 22),
  'mouse': Size(26, 16),
  'box': Size(110, 64),
  'bed': Size(120, 38),
  'post': Size(40, 118),
  'perch': Size(120, 84),
  // toys
  'spring': Size(20, 22),
  'crinkle': Size(18, 18),
  'bellball': Size(20, 20),
  'treatball': Size(22, 22),
  'wand': Size(34, 40),
  'fish': Size(30, 16),
  'catnip': Size(30, 20),
  'bag': Size(112, 64),
  'tunnel': Size(130, 46),
  // furniture
  'scratcher': Size(100, 16),
  'cushion': Size(90, 26),
  'grass': Size(46, 52),
  'tree': Size(74, 152),
  'shelf': Size(100, 56),
  'heatpad': Size(110, 24),
  'hammock': Size(120, 62),
  'igloo': Size(130, 90),
  'aquarium': Size(80, 64),
};

/// Where the cat sits relative to a prop's centre (viewBox px, when it faces right; mirror when it
/// faces left): its head peeks out of the tunnel's open end, and shows in the igloo's door.
const propCatDx = <String, double>{'tunnel': 30, 'igloo': -20};

/// Props with a front layer drawn over the cat (it sits inside them).
const propLayered = {'box', 'bed', 'bag', 'tunnel', 'hammock', 'igloo'};

/// Where the cat's feet go, in viewBox px above the ledge: inside the box / bed, on top of the
/// post's platform, on the perch's cushion.
const propSeats = <String, double>{
  'box': 4, 'bed': 8, 'post': 112, 'perch': 27, 'bag': 4, 'tunnel': 6, 'scratcher': 12, 'cushion': 14,
  'tree': 142, 'shelf': 46, 'heatpad': 8, 'hammock': 18, 'igloo': 8,
};

void _pf(Canvas c, String d, Color col, [double op = 1]) =>
    c.drawPath(_p(d), Paint()..color = col.withValues(alpha: col.a * op));
void _ps(Canvas c, String d, Color col, double w, {double op = 1, bool round = true}) => c.drawPath(
    _p(d),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = round ? StrokeCap.round : StrokeCap.butt
      ..color = col.withValues(alpha: col.a * op));
void _pc(Canvas c, double x, double y, double r, Color col, [double op = 1]) =>
    c.drawCircle(Offset(x, y), r, Paint()..color = col.withValues(alpha: col.a * op));
void _pr(Canvas c, double x, double y, double w, double h, double r, Color col, [double op = 1]) => c.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)), Paint()..color = col.withValues(alpha: col.a * op));
void _pring(Canvas c, double x, double y, double r, Color col, double w) => c.drawCircle(
    Offset(x, y),
    r,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = col);
const _white = Color(0xFFFFFFFF);

void _coin18(Canvas c) {
  _pc(c, 9, 9, 8, const Color(0xFFF5C542));
  _pring(c, 9, 9, 8, const Color(0xFFC99A1E), 1.2);
  _pring(c, 9, 9, 5.6, const Color(0xFFFFE08A), .8);
  _pf(c, 'M4.6 9 C6.2 6.9 9.2 6.7 10.9 8.4 L13.2 6.8 V11.2 L10.9 9.6 C9.2 11.3 6.2 11.1 4.6 9 Z', const Color(0xFFC9921C));
  _pc(c, 6.6, 8.6, .6, const Color(0xFFFFF4D0));
  _ps(c, 'M4.2 5.6 A6 6 0 0 1 7.6 3.3', _white, 1.1, op: .7);
}

/// A fish coin (18x18). Also the top-bar pill icon (it reads well at 16 px).
void paintCoin(Canvas c, Size s) => _fit(c, s, 18, 18, () => _coin18(c));

/// The yarn ball (22x22); [angle] (radians) turns its strands as it rolls.
void paintYarn(Canvas c, Size s, {double angle = 0}) => _fit(c, s, 22, 22, () {
      _ps(c, 'M5 18.5 C2 19.5 1.5 21.5 4.5 21.6', const Color(0xFFE0738E), 1.2);
      _pc(c, 11, 11, 9.6, const Color(0xFFF08DAA));
      c.save();
      c.translate(11, 11);
      c.rotate(angle);
      c.translate(-11, -11);
      for (final d in const ['M3.5 8 Q11 4 18.5 9', 'M2.6 12.5 Q11 7.5 19.2 13.5', 'M4.5 16.8 Q11 11.5 17.2 17.4', 'M8 2.2 Q5.5 11 9.5 20.4']) {
        _ps(c, d, const Color(0xFFD9657F), 1.1);
      }
      c.restore();
      _ps(c, 'M5.6 6.4 A7.4 7.4 0 0 1 10 3.4', _white, 1.4, op: .55);
    });

/// The toy mouse (26x16), facing left.
void paintToyMouse(Canvas c, Size s) => _fit(c, s, 26, 16, () {
      _ps(c, 'M20.5 11.5 C24.5 11 25.8 13.6 23.5 15 C22 15.8 20.5 15 19.5 14.2', const Color(0xFFE7A3AE), 1.2);
      _pf(c, 'M3 11.2 C3.5 7 7.5 4.6 12.5 4.8 C17.5 5 21.5 8 21.5 12 C21.5 14.6 19 15.4 13 15.4 C7 15.4 3.2 14.6 3 11.2 Z',
          const Color(0xFFA9ABB6));
      _ps(c, 'M5 13.8 C9 15 16 15 20.6 13.6', const Color(0xFF8D8F9B), .9, op: .7, round: false);
      _pc(c, 9.6, 5.4, 3.2, const Color(0xFFA9ABB6));
      _pc(c, 9.6, 5.4, 1.9, const Color(0xFFF2B8C0));
      _pc(c, 2.8, 11.2, 1.3, const Color(0xFFEE8E9C));
      _pc(c, 6.8, 9.2, .9, const Color(0xFF2B2D36));
      _ps(c, 'M11 6.8 Q14.5 5.6 18 7.4', _white, 1, op: .5);
    });

/// The cardboard box (110x64): the back layer goes under the cat, the [front] layer over it.
void paintBox(Canvas c, Size s, {required bool front}) => _fit(c, s, 110, 64, () {
      if (front) {
        _pf(c, 'M6 31 H104 L102 64 H8 Z', const Color(0xFFD9A766));
        _pf(c, 'M6 31 H104 L97 38 H13 Z', const Color(0xFFE6BB80));
        _pf(c, 'M50 38 H60 V64 H50 Z', const Color(0xFFEBCB98), .7);
        _ps(c, 'M8 40 L9 62', const Color(0xFFC08A4E), 2, op: .5, round: false);
        c.drawOval(Rect.fromCenter(center: const Offset(55, 48), width: 18, height: 5.6), Paint()..color = const Color(0xFFA87439));
        _ps(c, 'M14 33 H96', const Color(0xFFF6D7A6), 1.2, op: .8);
      } else {
        _pf(c, 'M9 30 L3 9 L31 5 L35 27 Z', const Color(0xFFC48E52));
        _pf(c, 'M101 30 L107 10 L80 5 L75 27 Z', const Color(0xFFBD884C));
        _pf(c, 'M9 22 H101 V34 H9 Z', const Color(0xFF9C6A36));
        _ps(c, 'M12 24 H98', const Color(0xFF7E5326), 1, op: .6, round: false);
      }
    });

/// The round bed (120x38): back layer (rim and cushion) under the cat, [front] rim over it.
void paintBed(Canvas c, Size s, {required bool front}) => _fit(c, s, 120, 38, () {
      if (front) {
        _pf(c, 'M2 19 C2 31 28 37.5 60 37.5 C92 37.5 118 31 118 19 C113 25 92 28 60 28 C28 28 7 25 2 19 Z', const Color(0xFF7FB4E6));
        _ps(c, 'M10 27 C26 33 94 33 110 27', _white, 1.3, op: .45);
        for (final (x, y) in const [(40.0, 34.0), (60.0, 35.2), (80.0, 34.0)]) {
          _pc(c, x, y, 1.2, const Color(0xFF5F93CC), .55);
        }
      } else {
        c.drawOval(Rect.fromCenter(center: const Offset(60, 19), width: 116, height: 30), Paint()..color = const Color(0xFF6A9AD2));
        c.drawOval(Rect.fromCenter(center: const Offset(60, 23), width: 92, height: 19), Paint()..color = const Color(0xFFA9CCF0));
        _ps(c, 'M26 21 Q60 14 94 21', _white, 1.2, op: .35, round: false);
      }
    });

/// The scratching post (40x118): sisal pole, base, and a top platform the cat can sit on.
void paintPost(Canvas c, Size s) => _fit(c, s, 40, 118, () {
      _pr(c, 2, 108, 36, 10, 3, const Color(0xFFB98A5E));
      _ps(c, 'M5 110.5 H35', _white, 1, op: .35);
      _pr(c, 13, 14, 14, 95, 0, const Color(0xFFD8B98A));
      _pr(c, 23, 14, 4, 95, 0, const Color(0xFFC7A576), .6);
      final rope = StringBuffer();
      for (var y = 22; y <= 106; y += 8) {
        rope.write('M13 $y L27 ${y - 5} ');
      }
      _ps(c, rope.toString().trim(), const Color(0xFFBF9B66), 1.3, round: false);
      _pr(c, 0, 6, 40, 10, 4, const Color(0xFF8FB8E8));
      _ps(c, 'M4 8.5 H36', _white, 1.2, op: .5);
      _ps(c, 'M34 16 V37', const Color(0xFFE7A3AE), 1, round: false);
      _pc(c, 34, 40, 3.2, const Color(0xFFF08DAA));
    });

/// The window perch (120x84): a window behind a cushioned shelf on brackets.
void paintPerch(Canvas c, Size s) => _fit(c, s, 120, 84, () {
      _pr(c, 16, 2, 88, 58, 6, _white, .92);
      _pr(c, 21, 7, 78, 48, 3, const Color(0xFFBFE3FF));
      _pc(c, 38, 22, 6, const Color(0xFFFFE08A));
      _pf(c, 'M21 46 Q45 34 66 44 T99 40 V55 H21 Z', const Color(0xFF9ED6A0));
      _pf(c, 'M70 23 C70 19 76 17.5 78.5 20.5 C80.5 18 86 19.5 85.5 23 Z', _white);
      _ps(c, 'M60 7 V55 M21 31 H99', _white, 3, round: false);
      _ps(c, 'M27 50 L41 10', _white, 3, op: .35);
      _pf(c, 'M20 76 V84 L32 76 Z M100 76 V84 L88 76 Z', const Color(0xFFA9794D));
      _pr(c, 0, 66, 120, 10, 4, const Color(0xFFC89A68));
      _ps(c, 'M4 68.5 H116', _white, 1, op: .4);
      _pr(c, 8, 57, 104, 11, 5.5, const Color(0xFFF08DAA));
      _ps(c, 'M16 60 H104', _white, 1.2, op: .45);
    });


// ------------------------------------------------------------------ the bigger shop

/// Paints any shop item (toy, furniture, prop) by id into [s]. [front]: the layer drawn over the
/// cat for [propLayered] items (nothing for the others). [angle] turns rolling toys and swings
/// the feather wand; [t] (seconds) animates the heated pad's glow and the aquarium's fish.
void paintProp(Canvas c, Size s, String id, {bool front = false, double angle = 0, double t = 0}) {
  if (front && !propLayered.contains(id)) return;
  switch (id) {
    case 'yarn':
      return paintYarn(c, s, angle: angle);
    case 'mouse':
      return paintToyMouse(c, s);
    case 'box':
      return paintBox(c, s, front: front);
    case 'bed':
      return paintBed(c, s, front: front);
    case 'post':
      return paintPost(c, s);
    case 'perch':
      return paintPerch(c, s);
    case 'coin':
      return paintCoin(c, s);
  }
  final sz = propSizes[id];
  if (sz == null) return;
  _fit(c, s, sz.width, sz.height, () => switch (id) {
        'spring' => _spring(c),
        'crinkle' => _crinkle(c, angle),
        'bellball' => _bellball(c, angle),
        'treatball' => _treatball(c, angle),
        'wand' => _wand(c, angle),
        'fish' => _fishPlush(c),
        'catnip' => _catnip(c),
        'bag' => _bag(c, front),
        'tunnel' => _tunnel(c, front),
        'scratcher' => _scratcher(c),
        'cushion' => _cushion(c),
        'grass' => _grass(c, t),
        'tree' => _tree(c),
        'shelf' => _shelf(c),
        'heatpad' => _heatpad(c, t),
        'hammock' => _hammock(c, front),
        'igloo' => _igloo(c, front),
        'aquarium' => _aquarium(c, t),
        _ => null,
      });
}

void _spin(Canvas c, double cx, double cy, double angle, void Function() body) {
  c.save();
  c.translate(cx, cy);
  c.rotate(angle);
  c.translate(-cx, -cy);
  body();
  c.restore();
}

void _spring(Canvas c) {
  const cols = [Color(0xFFFF6B6B), Color(0xFFFFA94D), Color(0xFFFFD45C), Color(0xFF6DCF8E), Color(0xFF5BA8F2), Color(0xFFB79CFF)];
  for (var i = 0; i < cols.length; i++) {
    final y = 19.5 - i * 3.2;
    c.drawOval(Rect.fromCenter(center: Offset(10, y), width: 15, height: 4.4), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = cols[i]);
  }
  _ps(c, 'M4.5 3.2 Q6 2.2 8 2.1', _white, .9, op: .6);
}

void _crinkle(Canvas c, double a) {
  _pc(c, 9, 9, 8, const Color(0xFFB9A6E8));
  _spin(c, 9, 9, a, () {
    _ps(c, 'M3 7 L6 9 L4.5 12 M8 3 L10 6 L13 4.5 M10 11 L13 13 L11.5 15.5 M5.5 15 L8 13', const Color(0xFF8E78CF), .9);
    _ps(c, 'M6 5 L8 7.5 M12 9 L14.5 10', _white, .9, op: .7);
  });
  _ps(c, 'M4.2 5.4 A6 6 0 0 1 8 2.8', _white, 1.3, op: .7);
}

void _bellball(Canvas c, double a) {
  _pc(c, 10, 10, 9, const Color(0xFF6FCF8E));
  _pc(c, 10, 10, 3, const Color(0xFFF5C542));
  _pc(c, 10, 11.4, .9, const Color(0xFF9A6B12));
  _spin(c, 10, 10, a, () {
    for (final (x, y) in const [(10.0, 3.6), (16.0, 8.0), (14.0, 15.6), (6.0, 15.6), (4.0, 8.0)]) {
      _pc(c, x, y, 1.9, const Color(0xFF4AA36A));
    }
  });
  _pring(c, 10, 10, 9, const Color(0xFF4AA36A), .8);
  _ps(c, 'M4.6 6 A7 7 0 0 1 9 2.4', _white, 1.4, op: .6);
}

void _treatball(Canvas c, double a) {
  _pc(c, 11, 11, 10, const Color(0x8C7FB4E6));
  _spin(c, 11, 11, a, () {
    for (final (x, y) in const [(8.0, 13.0), (12.5, 14.5), (14.0, 10.0), (9.5, 9.0)]) {
      _pc(c, x, y, 1.7, const Color(0xFFB9793F));
    }
    _pc(c, 11, 3.2, 1.8, const Color(0xFF5B8FCC));
  });
  _pring(c, 11, 11, 10, const Color(0xFF5B8FCC), 1.1);
  _ps(c, 'M4.6 7 A8 8 0 0 1 9.4 2.6', _white, 1.5, op: .75);
}

void _wand(Canvas c, double a) {
  _ps(c, 'M2 39 L20 8', const Color(0xFF9C6A3E), 2.2);
  _spin(c, 20, 8, a * .5, () {
    _ps(c, 'M20 8 Q30 10 28 24', const Color(0xFFDDDDDD), .7);
    for (final (dx, ang, col) in const [(-2.0, -.5, Color(0xFF3BB4A8)), (0.0, 0.0, Color(0xFFFF7AAE)), (2.0, .5, Color(0xFFFFD45C))]) {
      c.save();
      c.translate(28 + dx, 27);
      c.rotate(ang);
      c.drawOval(const Rect.fromLTWH(-1.8, 0, 3.6, 11), Paint()..color = col);
      c.drawLine(const Offset(0, 0), const Offset(0, 10), Paint()
        ..strokeWidth = .5
        ..color = const Color(0x66FFFFFF));
      c.restore();
    }
  });
}

void _fishPlush(Canvas c) {
  _pf(c, 'M24 8 L30 2.5 Q28 8 30 13.5 Z', const Color(0xFF5B8FCC));
  c.drawOval(const Rect.fromLTWH(1, 2, 25, 12), Paint()..color = const Color(0xFF7FB4E6));
  _pf(c, 'M11 3 Q14 -1 17 3 Z', const Color(0xFF5B8FCC));
  for (var x = 7.0; x < 23; x += 2.6) {
    _ps(c, 'M$x 12.6 h1.2', const Color(0xFF5B8FCC), .7, op: .8, round: false);
  }
  _pc(c, 6.5, 7, 1.3, const Color(0xFF2B2D36));
  _pc(c, 6.1, 6.6, .4, _white);
  _ps(c, 'M3.5 9.5 Q5 10.6 6.6 10', const Color(0xFF2B2D36), .6);
  _ps(c, 'M9 4.6 Q14 3.4 19 4.8', _white, 1, op: .5);
}

void _catnip(Canvas c) {
  _pr(c, 1, 3, 28, 16, 6, const Color(0xFF8FD18A));
  for (final (x, y, r) in const [(8.0, 8.5, .6), (16.5, 13.0, -.5), (23.0, 7.5, .3)]) {
    c.save();
    c.translate(x, y);
    c.rotate(r);
    c.drawOval(const Rect.fromLTWH(-3, -1.4, 6, 2.8), Paint()..color = const Color(0xFF5BAE5A));
    c.drawLine(const Offset(-2.6, 0), const Offset(2.6, 0), Paint()
      ..strokeWidth = .5
      ..color = const Color(0xFFBEE8B8));
    c.restore();
  }
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(2.4, 4.4, 25.2, 13.2), const Radius.circular(5)), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = .6
    ..color = const Color(0xFF5BAE5A));
  _ps(c, 'M5 5.6 H14', _white, 1.1, op: .5);
}

void _bag(Canvas c, bool front) {
  if (front) {
    _pf(c, 'M8 24 H104 L101 64 H11 Z', const Color(0xFFD8B27A));
    _pf(c, 'M8 24 H104 L103 30 H9 Z', const Color(0xFFE7C894));
    _ps(c, 'M30 31 L29 62 M82 31 L83 62', const Color(0xFFBF9662), 1, op: .6, round: false);
    _ps(c, 'M12 28 H100', _white, 1, op: .45);
  } else {
    _pf(c, 'M10 24 L14 3 H98 L102 24 Z', const Color(0xFFC79E66));
    _pf(c, 'M10 20 H102 V28 H10 Z', const Color(0xFF8E6A3C));
    _ps(c, 'M22 5 L21 22 M90 5 L91 22', const Color(0xFFB08550), .9, op: .6, round: false);
  }
}

void _tunnel(Canvas c, bool front) {
  const body = Color(0xFF6FA8DC), dark = Color(0xFF3F6E9E);
  if (front) {
    // the tube over the cat's body; its right end is open, so its head can peek out
    _pf(c, 'M10 6 H96 Q102 23 96 44 H10 Q4 23 10 6 Z', body);
    for (var x = 18.0; x < 96; x += 10) {
      _ps(c, 'M$x 7 Q${x + 4} 25 $x 43', dark, 1.1, op: .55);
    }
    c.drawOval(const Rect.fromLTWH(92, 4, 16, 41), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = const Color(0xFF8FC0EA));
    _ps(c, 'M14 10 H90', _white, 1.2, op: .4);
  } else {
    c.drawOval(const Rect.fromLTWH(2, 4, 16, 41), Paint()..color = dark);
    _pf(c, 'M10 6 H118 V44 H10 Z', const Color(0xFF2F557D));
    c.drawOval(const Rect.fromLTWH(110, 4, 16, 41), Paint()..color = const Color(0xFF24456A));
  }
}

void _scratcher(Canvas c) {
  _pr(c, 0, 4, 100, 12, 3, const Color(0xFFC79E66));
  _pr(c, 0, 4, 100, 4, 2, const Color(0xFFE2C08A));
  for (var x = 4.0; x < 98; x += 3) {
    _ps(c, 'M$x 8 V15', const Color(0xFFA98350), .7, op: .7, round: false);
  }
  _pf(c, 'M36 5.2 C38 4.2 41 4.2 43 5.2 C41 6 38 6 36 5.2 Z', const Color(0xFF5BAE5A));
}

void _cushion(Canvas c) {
  _pf(c, 'M4 12 Q4 4 18 4 H72 Q86 4 86 12 V18 Q86 25 72 25 H18 Q4 25 4 18 Z', const Color(0xFFB79CFF));
  _pf(c, 'M4 12 Q4 4 18 4 H72 Q86 4 86 12 Q72 16 45 16 Q18 16 4 12 Z', const Color(0xFFCDB9FF));
  for (final x in const [26.0, 45.0, 64.0]) {
    _pc(c, x, 11, 1.4, const Color(0xFF8E72D9));
  }
  _ps(c, 'M14 7 H70', _white, 1.2, op: .45);
  _pc(c, 3.5, 6, 2, const Color(0xFFF2C14E));
  _pc(c, 86.5, 6, 2, const Color(0xFFF2C14E));
}

void _grass(Canvas c, double t) {
  for (var i = 0; i < 13; i++) {
    final x = 9.0 + i * 2.2, h = 18 + (i * 37 % 11), sway = math.sin(t * 1.6 + i) * 1.6;
    _ps(c, 'M$x 30 Q${x + sway} ${30 - h / 2} ${x + sway * 2 + (i.isEven ? 1.5 : -1.5)} ${30 - h}',
        i.isEven ? const Color(0xFF5BAE5A) : const Color(0xFF7CCB6B), 1.6);
  }
  _pf(c, 'M5 28 H41 L37 52 H9 Z', const Color(0xFFD9784F));
  _pr(c, 3, 26, 40, 6, 2, const Color(0xFFE88A5E));
  _ps(c, 'M8 34 L10 49', _white, 1.2, op: .35);
}

void _tree(Canvas c) {
  _pr(c, 4, 142, 66, 10, 3, const Color(0xFFB98A5E));
  _pr(c, 30, 14, 14, 130, 0, const Color(0xFFD8B98A));
  final rope = StringBuffer();
  for (var y = 20; y <= 140; y += 8) {
    rope.write('M30 $y L44 ${y - 5} ');
  }
  _ps(c, rope.toString().trim(), const Color(0xFFBF9B66), 1.3, round: false);
  _pr(c, 4, 78, 66, 9, 4, const Color(0xFF8FB8E8));
  _pr(c, 2, 6, 70, 10, 4, const Color(0xFF8FB8E8));
  _pr(c, 8, 2, 58, 6, 3, const Color(0xFFB7D3F2));
  _ps(c, 'M8 80.5 H66 M6 8.5 H68', _white, 1.1, op: .5);
  _ps(c, 'M64 87 V104', const Color(0xFFE7A3AE), 1, round: false);
  _pc(c, 64, 107, 3.2, const Color(0xFFF08DAA));
}

void _shelf(Canvas c) {
  _pr(c, 0, 8, 100, 9, 3, const Color(0xFFC89A68));
  _ps(c, 'M4 10.5 H96', _white, 1.1, op: .45);
  for (final x in const [14.0, 86.0]) {
    _pr(c, x - 2, 17, 4, 39, 1.5, const Color(0xFFA9794D));
    _pf(c, 'M${x - 2} 17 L${x - 10} 17 L${x - 2} 27 Z', const Color(0xFFA9794D));
    _pf(c, 'M${x + 2} 17 L${x + 10} 17 L${x + 2} 27 Z', const Color(0xFFA9794D));
  }
  _pr(c, 6, 53, 88, 3, 1.5, const Color(0xFF8E6440));
}

void _heatpad(Canvas c, double t) {
  final glow = .45 + .2 * math.sin(t * 1.4);
  c.drawOval(const Rect.fromLTWH(4, 0, 102, 22), Paint()
    ..shader = ui.Gradient.radial(const Offset(55, 14), 52,
        [const Color(0xFFFFA94D).withValues(alpha: glow), const Color(0x00FFA94D)]));
  _pr(c, 2, 13, 106, 10, 5, const Color(0xFFF08A5D));
  for (var x = 14.0; x < 100; x += 14) {
    _ps(c, 'M$x 14.5 V21.5', const Color(0xFFD9684A), .8, op: .7, round: false);
  }
  _ps(c, 'M8 15.5 H102', _white, 1, op: .45);
  _pc(c, 102, 18, 1.2, const Color(0xFFFFE08A));
}

void _hammock(Canvas c, bool front) {
  const wood = Color(0xFFA9794D), cloth = Color(0xFF3BB4A8), clothDark = Color(0xFF2A8C83);
  if (front) {
    _pf(c, 'M14 22 Q60 50 106 22 L106 27 Q60 62 14 27 Z', cloth);
    _ps(c, 'M18 26 Q60 54 102 26', _white, 1, op: .45);
    for (final x in const [40.0, 60.0, 80.0]) {
      _pc(c, x, x == 60 ? 51 : 46, 1, const Color(0xFFFFD45C));
    }
  } else {
    _ps(c, 'M4 62 L14 10 L24 62 M96 62 L106 10 L116 62', wood, 3);
    _ps(c, 'M2 61 H26 M94 61 H118', wood, 2.4);
    _pf(c, 'M14 14 Q60 34 106 14 L106 22 Q60 50 14 22 Z', clothDark);
    _ps(c, 'M14 12 L14 22 M106 12 L106 22', const Color(0xFFE2D3B8), 1.2);
  }
}

void _igloo(Canvas c, bool front) {
  const shell = Color(0xFFC9D4E6);
  if (front) {
    final dome = Path()..addArc(const Rect.fromLTWH(2, 2, 126, 176), math.pi, math.pi)..close();
    final door = Path()..addRRect(RRect.fromRectAndCorners(const Rect.fromLTWH(34, 38, 62, 52),
        topLeft: const Radius.circular(31), topRight: const Radius.circular(31)));
    c.drawPath(Path.combine(PathOperation.difference, dome, door), Paint()..color = shell);
    _ps(c, 'M18 42 Q65 18 112 42', _white, 1.2, op: .5);
    _ps(c, 'M10 66 Q24 60 32 64 M98 64 Q106 60 120 66', const Color(0xFFAAB8CF), 1, op: .8);
    c.drawPath(door, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..color = const Color(0xFFE6ECF5));
  } else {
    c.drawPath(Path()..addArc(const Rect.fromLTWH(6, 6, 118, 168), math.pi, math.pi)..close(),
        Paint()..color = const Color(0xFF6E7B93));
    c.drawOval(const Rect.fromLTWH(16, 74, 98, 14), Paint()..color = const Color(0xFFF08DAA));
  }
}

void _aquarium(Canvas c, double t) {
  _pr(c, 2, 6, 76, 56, 4, const Color(0xFFBFE3FF), .85);
  _pf(c, 'M4 50 Q20 46 40 49 T76 48 V60 H4 Z', const Color(0xFFF2DDA4));
  _ps(c, 'M14 52 Q12 40 16 30 M18 52 Q20 42 17 34 M62 52 Q66 44 63 36', const Color(0xFF5BAE5A), 1.8);
  final fx = 40 + 24 * math.sin(t * .7), fy = 26 + 4 * math.sin(t * 1.3);
  final d = math.cos(t * .7) >= 0 ? 1.0 : -1.0;
  void fish(double x, double y, double dir, Color col) {
    c.save();
    c.translate(x, y);
    c.scale(dir, 1);
    c.drawOval(const Rect.fromLTWH(-5, -2.6, 10, 5.2), Paint()..color = col);
    c.drawPath(Path()..moveTo(-4, 0)..lineTo(-8, -3)..lineTo(-8, 3)..close(), Paint()..color = col);
    c.drawCircle(const Offset(2.6, -.6), .7, Paint()..color = const Color(0xFF2B2D36));
    c.restore();
  }

  fish(fx, fy, d, const Color(0xFFFFA94D));
  fish(80 - fx, 38 - 3 * math.sin(t), -d, const Color(0xFFFF7AAE));
  for (var i = 0; i < 3; i++) {
    final by = 44 - ((t * 10 + i * 13) % 34);
    _pring(c, 56 + i * 3.0, by, 1.2, const Color(0xCCFFFFFF), .6);
  }
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(2, 6, 76, 56), const Radius.circular(4)), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..color = const Color(0xE6FFFFFF));
  _pr(c, 0, 2, 80, 6, 3, const Color(0xFF5B6B80));
  _ps(c, 'M8 12 L8 40', _white, 2, op: .5);
}
