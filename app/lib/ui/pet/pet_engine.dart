// The desk pet's behaviour (concept 16 `PET`, part 2), ported from the design file.
//
// The cat lives in a layer above the whole Liquid shell, so it stays put when pages change.
// It treats the top edge of every glass card (and the tab bar) as a ledge it can walk along,
// jump between and climb. Needs (food, energy, fun), bond and annoyance live on the laptop
// (the `pet` topic) and drift in real time there, so the phone and the desk page show the
// same cat; this file only sends events (`pet.event`, `pet.ate`) and reads the result.
// Movement and animation keep the concept's pace.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/conn/controller.dart';
import '../../core/data/topics.dart';
import '../../core/proto/models.dart';
import '../../core/timer.dart';
import 'cat_art.dart';

const petMoods = {
  'happy': 'Happy', 'playful': 'Playful', 'content': 'Content', 'hungry': 'Hungry', 'sleepy': 'Sleepy',
  'sad': 'Sad', 'angry': 'Angry',
};
const petLines = {
  'happy': 'is purring', 'playful': 'wants to play', 'content': 'is doing fine', 'hungry': 'is asking for food',
  'sleepy': 'is sleepy', 'sad': 'feels ignored', 'angry': 'is not speaking to you',
};
const petBondNames = [
  'Stranger', 'Wary', 'Curious', 'Warming up', 'Friendly', 'Trusting', 'Attached', 'Lap cat', 'Shadow', 'Best friends',
];
const _expr = {
  'happy': CatExpr.happy, 'playful': CatExpr.wide, 'content': CatExpr.neutral, 'hungry': CatExpr.neutral,
  'sleepy': CatExpr.neutral, 'sad': CatExpr.sad, 'angry': CatExpr.angry,
};

/// The portrait's look for a mood (concept `needs()`, the `[data-portrait]` cat).
CatLook petPortraitLook(String mood, bool asleep) => CatLook(
      pose: asleep || mood == 'sad' ? CatPose.loaf : CatPose.sit,
      expr: asleep ? CatExpr.sleep : _expr[mood] ?? CatExpr.neutral,
      mood: mood,
      flags: {if (mood == 'angry') 'away', if (asleep) 'breathe'},
    );

double _clamp(double v, double a, double b) => v < a ? a : (v > b ? b : v);

/// A ledge: the walkable top edge of a card ([x1]..[x2] at [y]), with the card's sides.
class Plat {
  Plat({required this.x1, required this.x2, required this.y, required this.left, required this.right,
      required this.bottom, this.warm = false, this.bar = false, this.floor = false});
  final double x1, x2, y, left, right, bottom;
  final bool warm, bar, floor;
}

/// One queued thing to do (concept step objects).
class PetStep {
  PetStep(this.type,
      {this.x, this.y, this.run = false, this.pose = CatPose.stand, this.flags = '', this.expr, this.dur = 0,
      this.face, this.on, this.tick, this.until, this.cleanup, this.end, this.lock = false, this.plat,
      this.grab, this.hop = false, this.fn, this.startled = false, this.vx = 0, this.vy = 0, this.laser = false,
      this.endsAt = 0, this.cool = 0, this.pounce = false, this.item});
  final String type; // walk | pose | jump | climb | fall | chase | fn
  double? x, y;
  final bool run;
  final CatPose pose;
  final String flags;
  final CatExpr? expr;
  final double dur;
  final int? face;
  final VoidCallback? on;
  final void Function(double dt, PetStep c)? tick;
  final bool Function()? until;
  final VoidCallback? cleanup, end;
  final bool lock;
  Plat? plat;
  final int? grab;
  final bool hop;
  final VoidCallback? fn;
  final bool startled;
  double vx, vy;
  final bool laser;
  final double endsAt; // chase: until (ms, engine clock)
  double cool;
  final bool pounce;
  final PetFood? item; // fetchFood: what it's eating
  // runtime
  double t = 0, x0 = 0, y0 = 0, tT = 1, h = 0, z = 0;
}

/// A bowl or treat on screen, matched to the laptop's by id.
class PetFood {
  PetFood({required this.id, required this.bowl, required this.x, required this.y, this.rest = false, this.plat});
  final int id;
  final bool bowl;
  double x, y, vy = 0, fill = 1;
  bool rest;
  Plat? plat;
  double? goneAt; // eaten: fades out
}

class PetEmote {
  PetEmote(this.kind, this.x, this.y, this.dx, this.born);
  final String kind; // heart | anger | note | z | !
  final double x, y, dx, born;
}

class PetBubble {
  PetBubble(this.text, {this.icon, this.btn, this.act, required this.serial});
  final String text;
  final String? icon, btn, act;
  final int serial;
}

class PetEngine extends ChangeNotifier {
  PetEngine(this.ref);
  final Ref ref;

  /// Page-level changes (mood, sleep, laser): the Pet page listens to this, not to frames.
  final status = ValueNotifier<int>(0);

  final _clock = Stopwatch()..start();
  double now() => _clock.elapsedMicroseconds / 1000.0;
  final _r = math.Random();
  double get _rnd => _r.nextDouble();
  double rand(double a, double b) => a + _rnd * (b - a);
  T pick<T>(List<T> a) => a[_r.nextInt(a.length)];

  // ------------------------------------------------------------- inputs (from the app)

  PetData? data;
  TimerState timer = const TimerState();
  bool playing = false, online = true;

  /// Asks the layer to run something that needs a BuildContext (the bubble's Feed button).
  void Function(String act)? onBubbleAct;

  PetSettings get cfg => data?.settings ?? _defaultCfg;
  static final _defaultCfg = PetSettings(const {});
  bool get visible => data != null && cfg.show;
  double get hunger => data?.hunger ?? 26;
  double get energy => data?.energy ?? 82;
  int get level => data?.level ?? 1;
  bool get focusRunning => timer.running && timer.mode == TimerMode.focus;

  // ------------------------------------------------------------- state

  double W = 0, H = 0, cw = 78, ch = 62, u = .56;
  List<Plat> plats = [];
  Plat? floorP;
  bool started = false;

  double x = 300, y = 300, dir = 1, tilt = 0;
  Plat? plat;
  List<PetStep> steps = [];
  PetStep? cur;
  String mood = 'content';
  bool held = false, asleep = false;
  List<double> pets = [], picks = [];
  int wake = 0;
  double begSince = 0, zoomAt = 0;
  String? sticky;
  CatLook look = const CatLook();
  double lookAt = 0; // when [look] last changed (ms)

  // pointer (finger) in layer coordinates
  double px = -1, py = -1, pt = 0, pvx = 0, pvy = 0;
  bool pInside = false;

  PetFood? bowl;
  final treats = <PetFood>[];
  final _eaten = <int>{};
  bool laserOn = false;
  double laserUntil = 0;

  PetBubble? bubble;
  double _bubbleUntil = 0;
  int _bubbleSerial = 0;
  final emotes = <PetEmote>[];

  double _play = 0, _playSent = 0, _needsAt = 0;
  int? _sessions;
  bool? _online;

  // ------------------------------------------------------------- events to the laptop

  void _send(String kind, [Map<String, dynamic> extra = const {}]) =>
      ref.read(agentProvider.notifier).request('pet.event', {'kind': kind, ...extra});

  void _ate(PetFood f) {
    _eaten.add(f.id);
    ref.read(agentProvider.notifier).request('pet.ate', {f.bowl ? 'bowl' : 'treat': f.id});
  }

  void _addPlay(double fun) => _play += fun;

  void _flushPlay({bool force = false}) {
    final t = now();
    if (_play < .5 || (!force && t - _playSent < 5000)) return;
    _send('play', {'fun': double.parse(math.min(30.0, _play).toStringAsFixed(1))});
    _play = 0;
    _playSent = t;
  }

  // ------------------------------------------------------------- data in

  void onData(PetData d) {
    final was = data;
    data = d;
    if (was == null || was.settings.size != d.settings.size || was.settings.show != d.settings.show) _sig = '';
    _syncFood(d);
    status.value++;
  }

  bool _targets(PetFood f) => cur?.item == f || steps.any((s) => s.item == f);

  void _syncFood(PetData d) {
    // bowl
    final b = d.bowl;
    if (bowl != null && bowl!.goneAt == null && (b == null || b.id != bowl!.id) && !_targets(bowl!)) {
      bowl!.goneAt = now();
    }
    if (b != null && (bowl == null || bowl!.goneAt != null) && !_eaten.contains(b.id) && started) {
      final p = plat != null && !plat!.bar ? plat! : floorP!;
      final side = x < (p.x1 + p.x2) / 2 ? 1 : -1;
      final bx = _clamp(plat == p ? x + side * cw * 1.1 : (p.x1 + p.x2) / 2, p.x1 + 20, p.x2 - 20);
      bowl = PetFood(id: b.id, bowl: true, x: bx, y: p.y, rest: true, plat: p);
      hush();
      wakeUp();
      interrupt();
    }
    // treats
    final ids = {for (final t in d.treats) t.id};
    treats.removeWhere((t) => !ids.contains(t.id) && !_targets(t));
    for (final t in d.treats) {
      if (_eaten.contains(t.id) || treats.any((x) => x.id == t.id) || !started) continue;
      final fresh = pInside && now() - pt < 3000;
      final tx = _clamp(fresh && py < H * .8 ? px : x + rand(-1, 1) * cw * 2.5, 30, W - 30);
      treats.add(PetFood(id: t.id, bowl: false, x: tx, y: fresh ? math.max(20, py) : 30));
      wakeUp();
      interrupt();
    }
  }

  // ------------------------------------------------------------- helpers

  double speed(bool run) =>
      (run ? 2.1 : .55) * cw * (mood == 'sad' && !run ? .55 : 1) *
      (cfg.activity == 'zoomy' ? 1.15 : cfg.activity == 'calm' ? .85 : 1);

  void setLook(CatPose pose, CatExpr? expr, [String flags = '']) {
    final l = CatLook(
      pose: pose,
      expr: expr ?? _expr[mood] ?? CatExpr.neutral,
      mood: mood,
      flags: flags.isEmpty ? const {} : flags.split(' ').where((f) => f.isNotEmpty).toSet(),
    );
    if (l != look) {
      look = l;
      lookAt = now();
    }
  }

  void say(String text, {String? icon, String? btn, String? act, String? sticky, double dur = 2.4}) {
    bubble = PetBubble(text, icon: icon, btn: btn, act: act, serial: ++_bubbleSerial);
    this.sticky = sticky;
    _bubbleUntil = sticky != null ? double.infinity : now() + dur * 1000;
  }

  void hush() {
    bubble = null;
    sticky = null;
  }

  void emote(String kind, [int n = 1]) {
    final t = now();
    for (var i = 0; i < n; i++) {
      emotes.add(PetEmote(kind, rand(-.2, .3) * cw, rand(0, 14), rand(-14, 14), t + i * 180));
    }
  }

  // ------------------------------------------------------------- ledges

  /// The cards' rects in layer coordinates, from the layer, after a layout change.
  void layout(Size size, List<(Rect, bool warm, bool bar)> cards) {
    W = size.width;
    H = size.height;
    u = .56 * ({'s': .8, 'm': 1.0, 'l': 1.25}[cfg.size] ?? 1.0);
    cw = 140 * u;
    ch = 110 * u;
    final out = <Plat>[];
    for (final (r, warm, bar) in cards) {
      final inset = math.min(16.0, r.width * .1);
      if (r.width < cw * .95 || r.top < ch * .8 || r.top > H - 6) continue;
      out.add(Plat(x1: r.left + inset, x2: r.right - inset, y: r.top, left: r.left, right: r.right,
          bottom: r.bottom, warm: warm, bar: bar));
    }
    floorP = Plat(x1: cw * .4, x2: W - cw * .4, y: H - 3, left: 0, right: W, bottom: H, floor: true);
    out.add(floorP!);
    plats = out;
    _relayout();
  }

  bool _same(Plat p, double x, double y) => (p.y - y).abs() < 3 && x >= p.x1 - 14 && x <= p.x2 + 14;

  Plat platUnder(double x, double y) {
    Plat? best;
    for (final p in plats) {
      if (x >= p.x1 - 10 && x <= p.x2 + 10 && p.y >= y - ch * .3 && (best == null || p.y < best.y)) best = p;
    }
    if (best != null) return best;
    var d = 1e9;
    for (final p in plats) {
      if (p.y < y - ch * .3) continue;
      final dx = x < p.x1 ? p.x1 - x : (x > p.x2 ? x - p.x2 : 0.0);
      if (dx < d) {
        d = dx;
        best = p;
      }
    }
    return best ?? floorP!;
  }

  String _sig = '';

  void _relayout() {
    final s2 = '${plats.map((p) => '${p.x1.round()},${p.x2.round()},${p.y.round()}').join('|')}$cw';
    // Same layout (the periodic re-check): keep going, even mid-jump or mid-climb, where the
    // cat isn't standing on any ledge.
    if (s2 == _sig && (plat == null || plats.any((p) => _same(p, x, y)))) {
      return _remap(plat == null ? null : plats.where((p) => _same(p, x, y)).first);
    }
    _sig = s2;
    for (final it in [?bowl, ...treats]) {
      if (!it.rest) continue;
      final p = platUnder(it.x, it.y - 4);
      it
        ..y = p.y
        ..x = _clamp(it.x, p.x1, p.x2)
        ..plat = p;
    }
    if (!started) {
      _start();
      return;
    }
    if (held) return;
    final c = cur;
    if (c != null && (c.type == 'jump' || c.type == 'climb' || c.type == 'fall')) {
      steps = [];
      if (c.type != 'fall') {
        cur = null;
        plat = null;
        steps = [PetStep('fall')];
      }
      return;
    }
    final p = plats.where((q) => _same(q, x, y)).firstOrNull;
    steps = [];
    cur = null;
    if (p != null) {
      plat = p;
      x = _clamp(x, p.x1, p.x2);
      y = p.y;
    } else {
      plat = null;
      _endNap();
      steps = [PetStep('fall', startled: true)];
    }
  }

  /// Same layout, new objects: keep going, but point queued steps at the fresh ledges.
  void _remap(Plat? q) {
    plat = q;
    void fix(PetStep? c) {
      if (c?.plat == null) return;
      final o = c!.plat!;
      c.plat = plats.where((p) => (p.y - o.y).abs() < 3 && (p.x1 - o.x1).abs() < 3).firstOrNull ?? o;
    }

    fix(cur);
    steps.forEach(fix);
    for (final it in [?bowl, ...treats]) {
      final o = it.plat;
      if (o != null) it.plat = plats.where((p) => (p.y - o.y).abs() < 3 && (p.x1 - o.x1).abs() < 3).firstOrNull ?? o;
    }
  }

  void _start() {
    final start = plats.where((p) => !p.floor && !p.bar).toList();
    final p = start.isNotEmpty ? start.first : floorP!;
    plat = p;
    x = (p.x1 + p.x2) / 2;
    y = p.y;
    steps = [_sit(1.4), PetStep('pose', pose: CatPose.stand, flags: 'stretch', dur: 1.6)];
    started = true;
    if (data != null) _syncFood(data!);
  }

  // ------------------------------------------------------------- getting around

  List<PetStep> route(Plat tp, double tx, [bool run = false]) {
    final sp = plat ?? floorP!;
    const m = 4.0;
    final steps = <PetStep>[];
    tx = _clamp(tx, tp.x1 + m, tp.x2 - m);
    if (sp == tp) return [PetStep('walk', x: tx, run: run)];
    final ox = _clamp(tx, sp.x1 + m, sp.x2 - m), lx = _clamp(ox, tp.x1 + m, tp.x2 - m);
    final up = sp.y - tp.y, far = math.sqrt((lx - ox) * (lx - ox) + up * up);
    steps.add(PetStep('walk', x: ox, run: run));
    if (far > cw * 1.1) {
      final s = (lx - ox).sign.toInt();
      steps.add(PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .32,
          face: s != 0 ? s : dir.toInt()));
    }
    if (cfg.climb && !tp.floor && !tp.bar && up > ch * 1.3 && tp.bottom - tp.y > ch * 1.2 && _rnd < .65) {
      final leftSide = (ox - tp.left).abs() < (ox - tp.right).abs(), ex = leftSide ? tp.left - 1 : tp.right + 1;
      final ey = math.max(tp.y + ch * .55, math.min(sp.y - ch * .3, tp.bottom - 8));
      steps.addAll([
        PetStep('jump', x: ex, y: ey, grab: leftSide ? 1 : -1),
        PetStep('climb', y: tp.y + ch * .12, face: leftSide ? 1 : -1),
        PetStep('jump', x: leftSide ? tp.x1 + cw * .2 : tp.x2 - cw * .2, y: tp.y, plat: tp, hop: true),
      ]);
    } else {
      steps.add(PetStep('jump', x: lx, y: tp.y, plat: tp));
    }
    steps.add(PetStep('walk', x: tx, run: run));
    return steps;
  }

  void go(Plat tp, double tx, [bool run = false]) => steps.addAll(route(tp, tx, run));

  Plat choosePlat([bool far = false]) {
    final list = plats.where((p) => p != plat && (!p.floor || _rnd < .25)).toList();
    if (list.isEmpty) return plat ?? floorP!;
    if (far) {
      double dist(Plat p) => ((p.x1 + p.x2) / 2 - px).abs() + (p.y - py).abs();
      return list.reduce((a, p) => dist(p) > dist(a) ? p : a);
    }
    return pick(list);
  }

  // ------------------------------------------------------------- things it does

  PetStep _sit(double dur, {String flags = '', CatExpr? expr, VoidCallback? on}) =>
      PetStep('pose', pose: CatPose.sit, dur: dur, flags: flags, expr: expr, on: on);

  void idle() {
    final r = _rnd, music = cfg.music && playing && online;
    if (music && r < .3) return steps.add(_sit(rand(3, 5), flags: 'bop', on: () => emote('note', 2)));
    if (r < .34) return steps.add(_sit(rand(2.5, 5)));
    if (r < .5) return steps.add(_sit(rand(2.5, 4), flags: 'groom', expr: CatExpr.happy));
    if (r < .6) return steps.add(PetStep('pose', pose: CatPose.stand, flags: 'stretch', dur: 1.6));
    if (r < .7 && mood == 'happy') {
      return steps.add(PetStep('pose', pose: CatPose.stand, flags: 'knead', expr: CatExpr.happy, dur: 3,
          on: () => emote('heart', 2)));
    }
    final tp = choosePlat();
    go(tp, rand(tp.x1, tp.x2));
    steps.add(_sit(rand(1.5, 3.5)));
  }

  void zoomies() {
    final n = cfg.activity == 'zoomy' ? 6 : cfg.activity == 'calm' ? 2 : 4;
    final wasPlayful = mood == 'playful';
    for (var i = 0; i < n; i++) {
      steps.add(PetStep('fn', fn: () {
        final p = _rnd < .6 ? choosePlat() : plat ?? floorP!;
        steps.insertAll(0, route(p, _rnd < .5 ? p.x1 : p.x2, true));
      }));
    }
    steps.addAll([
      PetStep('pose', pose: CatPose.stand, expr: CatExpr.wide, dur: .5),
      PetStep('fn', fn: () => _send('play', {'fun': wasPlayful ? 26 : 8})),
    ]);
  }

  void nap() {
    final warm = plats.where((p) => p.warm).firstOrNull;
    final tp = warm != null && _rnd < .7 ? warm : choosePlat();
    go(tp, rand(tp.x1, tp.x2));
    steps.addAll([
      PetStep('pose', pose: CatPose.stand, flags: 'knead', dur: 1.6),
      PetStep('pose', pose: CatPose.loaf, expr: CatExpr.sleep, flags: 'breathe', dur: 999, lock: true,
          on: () {
            asleep = true;
            wake = 0;
            hush();
            _send('sleep', {'warm': tp.warm});
            status.value++;
          },
          tick: (dt, c) {
            c.z += dt;
            if (c.z > 1.7) {
              c.z = 0;
              emote('z');
            }
          },
          until: () => energy >= 94 && !(cfg.focusNap && focusRunning),
          end: () => _send('wake'),
          cleanup: () {
            asleep = false;
            status.value++;
          }),
      PetStep('pose', pose: CatPose.stand, flags: 'stretch', dur: 1.6),
    ]);
  }

  void beg() {
    final fresh = pInside && now() - pt < 9000;
    final tp = fresh ? platUnder(px, py) : plat ?? floorP!, tx = fresh ? px : x;
    if (begSince == 0) begSince = now();
    final long = now() - begSince > 24000;
    if (tp != plat || (tx - x).abs() > cw * 1.6) go(tp, tx + (tx > x ? -1 : 1) * cw * .5, long);
    steps.addAll([
      _sit(2.4, flags: 'beg', expr: CatExpr.open,
          on: () => say(long ? 'MEOW. Food. Now.' : 'Meow. I’m hungry', icon: 'bowl', btn: 'Feed', act: 'feed',
              sticky: 'hungry')),
      _sit(rand(1.6, 3)),
    ]);
  }

  void sulk() {
    final tp = choosePlat(true);
    go(tp, (tp.x1 - px).abs() > (tp.x2 - px).abs() ? tp.x1 : tp.x2);
    steps.add(_sit(rand(4, 6), flags: 'away', expr: CatExpr.angry, on: () {
      emote('anger');
      if (hunger > 88) say('Hmph.', icon: 'bowl', btn: 'Feed', act: 'feed', sticky: 'angry');
    }));
  }

  void mope() {
    final tp = floorP!;
    if (plat != tp || _rnd < .3) go(tp, _rnd < .5 ? tp.x1 + cw * .3 : tp.x2 - cw * .3);
    steps.add(PetStep('pose', pose: CatPose.loaf, expr: CatExpr.sad, dur: rand(5, 8), on: () => say('…', dur: 2.5)));
  }

  void chase(double sec, [bool isLaser = false]) =>
      steps.add(PetStep('chase', endsAt: now() + sec * 1000, laser: isLaser));

  void think() {
    if (laserOn && mood != 'angry') return chase(4, true);
    if (treats.any((t) => t.goneAt == null) || (bowl != null && bowl!.goneAt == null && bowl!.rest)) {
      return fetchFood();
    }
    switch (mood) {
      case 'angry':
        return sulk();
      case 'hungry':
        return beg();
      case 'sleepy':
        return nap();
      case 'sad':
        return mope();
      case 'playful':
        if (cfg.follow && pInside && now() - pt < 6000 && _rnd < .75) {
          steps.add(PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .6));
          return chase(rand(9, 15));
        }
        if (cfg.activity != 'calm' || _rnd < .4) return zoomies();
        return idle();
      case 'happy':
        if (_rnd < .35) {
          steps.add(_sit(2.2, expr: CatExpr.happy, on: () => emote('heart', 2)));
          return;
        }
        return idle();
      default:
        if (now() > zoomAt && cfg.activity == 'zoomy') {
          zoomAt = now() + 30000;
          return zoomies();
        }
        return idle();
    }
  }

  // ------------------------------------------------------------- food, treats, laser

  /// Before `pet.feed`: the cat drops what it's doing (the bowl itself comes from the laptop).
  void beforeFeed() {
    hush();
    wakeUp();
    interrupt();
  }

  void beforeTreat() {
    wakeUp();
    interrupt();
  }

  void fetchFood() {
    final t = treats.where((i) => i.rest && i.goneAt == null).firstOrNull;
    final it = t ?? (bowl?.goneAt == null ? bowl : null);
    if (it == null) return idle();
    final p = it.plat != null && plats.contains(it.plat) ? it.plat! : platUnder(it.x, it.y - 4);
    final side = x <= it.x ? -1 : 1;
    go(p, it.x + side * cw * .36, true);
    steps.add(PetStep('pose', pose: CatPose.stand, flags: 'eat', dur: t != null ? 1.3 : 4.2, lock: true,
        face: -side, item: it,
        tick: (dt, c) {
          if (t == null && bowl == it) {
            final f = math.max(0.0, 1 - c.t / 4);
            if ((f - it.fill).abs() > .2 || f == 0) it.fill = f;
          }
        },
        end: () {
          if (t != null) {
            treats.remove(t);
            _ate(t);
            emote('heart');
          } else if (bowl == it) {
            it.goneAt = now();
            _ate(it);
            begSince = 0;
            emote('heart', 3);
          }
        }));
    if (t == null) steps.add(_sit(3, flags: 'groom', expr: CatExpr.happy));
  }

  void toggleLaser() {
    laserOn = !laserOn;
    laserUntil = now() + 22000;
    if (laserOn) {
      if (mood == 'angry') {
        say('Not in the mood.', dur: 2);
      } else {
        wakeUp();
        interrupt();
        _send('laser');
      }
    } else {
      interrupt();
    }
    status.value++;
  }

  void call() {
    _send('touch');
    if (asleep) return emote('z');
    if (mood == 'angry' || ((data?.bond ?? 0) < 30 && _rnd < .5)) {
      interrupt();
      steps.add(_sit(2.5, flags: mood == 'angry' ? 'away' : '',
          on: () => say(mood == 'angry' ? 'Hmph.' : '…no.', dur: 2)));
      return;
    }
    final fresh = pInside && now() - pt < 9000;
    final tx = fresh ? px : W / 2, tp = fresh ? platUnder(px, py) : floorP!;
    interrupt();
    go(tp, tx, true);
    steps.add(_sit(3.5, expr: CatExpr.wide, on: () => say('Mrrp?', dur: 2)));
  }

  /// Woken by food, a laser or a fall: tells the laptop the nap is over.
  void wakeUp({bool quiet = false}) {
    if (asleep || (data?.asleep ?? false)) {
      final was = asleep;
      asleep = false;
      if (was && cur?.until != null) cur = null;
      if (!quiet) _send('wake');
      status.value++;
    }
  }

  void _endNap() {
    if (asleep) wakeUp();
  }

  /// Drop whatever it was doing; anything mid-air finishes its arc first.
  void interrupt() {
    if (held) return;
    final c = cur;
    if (c != null && (c.type == 'jump' || c.type == 'climb' || c.type == 'fall')) {
      // Mid-air finishes its arc first. Mid-climb (leaping at a card's side or going up it),
      // it also finishes getting on top: dropping the rest of the climb leaves it hanging off
      // the side with nothing to stand on, so it falls.
      final hanging = c.type == 'climb' || (c.type == 'jump' && c.grab != null);
      final top = hanging ? steps.indexWhere((s) => s.type == 'jump' && s.plat != null) : -1;
      steps = top < 0 ? [] : steps.sublist(0, top + 1);
      return;
    }
    steps = [];
    c?.cleanup?.call();
    cur = null;
  }

  // ------------------------------------------------------------- touching the cat

  void stroke() {
    final t = now();
    pets = pets.where((p) => t - p < 9000).toList()..add(t);
    if (mood == 'angry') {
      _send('hiss');
      emote('anger');
      say('Hss!', dur: 1.4);
      interrupt();
      steps.add(PetStep('pose', pose: CatPose.stand, flags: 'puff', expr: CatExpr.open, dur: .9));
      return;
    }
    if (asleep) {
      wake++;
      if (wake < 3) return emote(level >= 6 ? 'heart' : 'z');
      wakeUp(quiet: true);
      _send('woken', {'gentle': level >= 7});
      say('Mrrow?!', dur: 1.6);
      return;
    }
    if (pets.length > 9) {
      _send('overstim');
      pets = [];
      say('Enough.', dur: 1.6);
      emote('anger');
      return;
    }
    _send('stroke', {'first': pets.length == 1});
    emote('heart');
    final c = cur;
    if (c == null || (c.type == 'pose' && !c.lock) || (c.type == 'walk' && !c.run)) {
      interrupt();
      steps.add(_sit(2.2, expr: CatExpr.happy, on: () => say('Purr…', dur: 1.6)));
    }
  }

  void pickUp() {
    final t = now();
    picks = picks.where((p) => t - p < 20000).toList()..add(t);
    wakeUp();
    interrupt();
    held = true;
    plat = null;
    hush();
    if (picks.length >= 3) {
      _send('picked');
      picks = [];
      emote('anger');
    }
    setLook(CatPose.stand, mood == 'angry' ? CatExpr.angry : CatExpr.wide, 'vert held');
  }

  void drop() {
    held = false;
    cur = null;
    steps = [PetStep('fall', vx: _clamp(pvx, -900, 900), vy: _clamp(pvy, -900, 600))];
  }

  // ------------------------------------------------------------- pointer (finger)

  void pointer(Offset p, {bool down = false}) {
    final t = now(), dt = math.max(1.0, t - pt) / 1000;
    if (down || t - pt > 300) {
      pvx = 0;
      pvy = 0;
    } else {
      pvx = (p.dx - px) / dt * .5 + pvx * .5;
      pvy = (p.dy - py) / dt * .5 + pvy * .5;
    }
    px = p.dx;
    py = p.dy;
    pt = t;
    pInside = true;
    if (held) {
      x = _clamp(p.dx + 44 * u * dir, cw * .3, W - cw * .3);
      y = p.dy + 18 * u;
      if (pvx.abs() > 60) dir = pvx > 0 ? -1 : 1;
    }
  }

  void pointerGone() => pInside = false;

  // ------------------------------------------------------------- step runner

  void _begin(PetStep c) {
    c.t = 0;
    switch (c.type) {
      case 'jump':
        c.x0 = x;
        c.y0 = y;
        final d = math.sqrt(math.pow(c.x! - c.x0, 2) + math.pow(c.y! - c.y0, 2));
        c.tT = _clamp(.3 + d / (cw * 9), .3, .95);
        c.h = math.max(ch * .5, d * .22);
        if (c.x != c.x0) dir = (c.x! - c.x0).sign;
        plat = null;
      case 'fall':
        plat = null;
      case 'climb':
        dir = c.face!.toDouble();
      case 'pose':
        if (c.face != null) dir = c.face!.toDouble();
        c.on?.call();
      case 'fn':
        c.fn!();
        if (cur == c) cur = null;
    }
  }

  bool get inAir {
    final c = cur;
    return held || (c != null && (c.type == 'jump' || c.type == 'fall' || c.type == 'climb'));
  }

  void _land(Plat p, [PetStep? c]) {
    plat = p;
    y = p.y;
    x = _clamp(x, p.x1, p.x2);
    tilt = 0;
    if (c != null && c.type == 'fall') {
      final hard = c.vy > ch * 14;
      if (hard && !c.startled) _send('landed');
      steps.insert(0, PetStep('pose', pose: CatPose.stand, expr: CatExpr.wide, flags: hard ? 'puff' : '',
          dur: hard ? .7 : .3, on: () {
        if (c.startled) emote('!');
      }));
    }
  }

  void _step(double dt) {
    if (held) return;
    if (cur == null) {
      cur = steps.isEmpty ? null : steps.removeAt(0);
      if (cur == null) {
        think();
        cur = steps.isEmpty ? null : steps.removeAt(0);
      }
      if (cur == null) return;
      _begin(cur!);
      if (cur == null) return;
    }
    final c = cur!;
    c.t += dt;
    switch (c.type) {
      case 'walk':
        final p = plat;
        if (p == null) {
          cur = PetStep('fall');
          _begin(cur!);
          return;
        }
        final tx = _clamp(c.x!, p.x1, p.x2), dx = tx - x, v = speed(c.run) * dt;
        if (dx.abs() <= math.max(v, 1.5)) {
          x = tx;
          cur = null;
          setLook(CatPose.stand, null);
          return;
        }
        dir = dx.sign;
        x += dir * v;
        setLook(CatPose.stand, c.run ? CatExpr.wide : null, c.run ? 'run' : 'walk');
      case 'jump':
        final e = math.min(1.0, c.t / c.tT);
        x = c.x0 + (c.x! - c.x0) * e;
        y = c.y0 + (c.y! - c.y0) * e - 4 * c.h * e * (1 - e);
        final vy = (c.y! - c.y0) - 4 * c.h * (1 - 2 * e), vx = (c.x! - c.x0).abs() + 1;
        tilt = _clamp(math.atan2(vy, vx) * 57.3, -38, 38);
        setLook(CatPose.stand, CatExpr.wide, 'air');
        if (e >= 1) {
          tilt = 0;
          cur = null;
          if (c.grab != null) {
            dir = c.grab!.toDouble();
            setLook(CatPose.stand, CatExpr.wide, 'vert climb');
          } else if (c.plat != null && plats.contains(c.plat)) {
            _land(c.plat!);
          } else {
            steps.insert(0, PetStep('fall'));
          }
        }
      case 'climb':
        y -= cw * .85 * dt;
        setLook(CatPose.stand, CatExpr.wide, 'vert climb');
        if (y <= c.y!) {
          y = c.y!;
          cur = null;
        }
      case 'fall':
        final y0 = y;
        c.vy += ch * 26 * dt;
        x += c.vx * dt;
        y += c.vy * dt;
        c.vx *= (1 - 1.2 * dt);
        if (x < cw * .3) {
          x = cw * .3;
          c.vx = c.vx.abs() * .4;
        }
        if (x > W - cw * .3) {
          x = W - cw * .3;
          c.vx = -c.vx.abs() * .4;
        }
        if (y < ch * .7 && c.vy < 0) {
          y = ch * .7;
          c.vy = 0;
        }
        if (c.vx.abs() > 20) dir = c.vx.sign;
        tilt = _clamp(c.vy / (ch * 12) * 30, -30, 30);
        setLook(CatPose.stand, CatExpr.wide, 'air');
        if (c.vy > 0) {
          for (final p in plats) {
            if (y0 <= p.y + 1 && y >= p.y && x >= p.x1 - 12 && x <= p.x2 + 12) {
              cur = null;
              _land(p, c);
              return;
            }
          }
        }
        if (y > H + 40) {
          cur = null;
          y = floorP!.y;
          _land(floorP!, c);
        }
      case 'pose':
        setLook(c.pose, c.expr, c.flags);
        c.tick?.call(dt, c);
        if (c.t >= c.dur || (c.until?.call() ?? false)) {
          c.end?.call();
          c.cleanup?.call();
          if (cur == c) cur = null;
        }
      case 'chase':
        final t = now(), p = plat;
        if (p == null) {
          cur = PetStep('fall');
          _begin(cur!);
          return;
        }
        if (t > c.endsAt || (c.laser && !laserOn) || (!c.laser && (!pInside || t - pt > 4500 || !cfg.follow))) {
          cur = null;
          if (!c.laser) steps.add(_sit(1.6));
          return;
        }
        final tp = platUnder(px, py);
        if (tp != p) {
          steps = [...route(tp, px, true), PetStep('chase', endsAt: c.endsAt, laser: c.laser)];
          cur = null;
          return;
        }
        final tx = _clamp(px, p.x1, p.x2), dx = tx - x;
        _addPlay((c.laser ? 1.5 : .8) * dt);
        if (dx.abs() > cw * .2) {
          dir = dx.sign;
          x += dir * math.min(dx.abs(), speed(true) * dt);
          setLook(CatPose.stand, CatExpr.wide, 'run');
          return;
        }
        final above = y - py;
        c.cool -= dt;
        if (above > ch * .7 && above < ch * 2.6 && c.cool <= 0 && (px - x).abs() < cw * .5) {
          steps = [
            PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .28),
            PetStep('jump', x: px, y: py + ch * .45, pounce: true),
            PetStep('chase', endsAt: c.endsAt, laser: c.laser, cool: 1.2),
          ];
          cur = null;
          return;
        }
        setLook(above > ch * .7 ? CatPose.sit : CatPose.stand, CatExpr.wide, above > ch * .7 ? 'beg' : 'crouch');
    }
  }

  // ------------------------------------------------------------- mood (every 0.5 s)

  String _mood() {
    if (asleep || (cfg.focusNap && focusRunning)) return 'sleepy';
    return data?.mood ?? 'content';
  }

  void _needs() {
    if (!visible) return;
    if (laserOn && now() > laserUntil) {
      laserOn = false;
      status.value++;
    }
    final m = _mood();
    if (m != mood) {
      final was = mood;
      mood = m;
      if (was == 'hungry' || (sticky == 'hungry' && m != 'hungry')) hush();
      if (m == 'angry') emote('anger');
      if (m == 'hungry') begSince = now();
      if (!(cur?.lock ?? false)) interrupt();
      status.value++;
    }
    // reactions to the dashboard itself
    final s = timer.sessions;
    if (_sessions != null && s > _sessions!) {
      wakeUp();
      interrupt();
      steps.add(PetStep('pose', pose: CatPose.stand, flags: 'puff', expr: CatExpr.wide, dur: .8, on: () => emote('!')));
    }
    if (_online == true && !online && !asleep) {
      interrupt();
      steps.add(_sit(3, expr: CatExpr.wide, on: () => say('Where did the laptop go?', dur: 2.6)));
    }
    _sessions = s;
    _online = online;
    _flushPlay();
  }

  // ------------------------------------------------------------- frame

  /// One animation frame ([dt] seconds, already capped by the layer).
  void frame(double dt) {
    if (!visible || !started || W == 0) return;
    final t = now();
    if (t - _needsAt >= 500) {
      _needsAt = t;
      _needs();
    }
    _step(dt);
    for (final it in treats) {
      if (it.rest) continue;
      it.vy += 900 * dt;
      it.y += it.vy * dt;
      final p = platUnder(it.x, it.y - 20);
      if (it.y >= p.y) {
        it
          ..y = p.y
          ..rest = true
          ..plat = p;
        if (!held && !(cur?.lock ?? false) && mood != 'angry') {
          interrupt();
          emote('!');
        }
      }
    }
    if (bowl?.goneAt != null && t - bowl!.goneAt! > 900) bowl = null;
    emotes.removeWhere((e) => t - e.born > 1500);
    if (bubble != null && t > _bubbleUntil) {
      bubble = null;
      sticky = null;
    }
    notifyListeners();
  }

  /// Eye offset (viewBox px) so the pupils follow the finger.
  Offset get eye {
    if (!pInside || asleep) return Offset.zero;
    final hx = x + dir * 20 * u, hy = y - 60 * u, dx = px - hx, dy = py - hy;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d == 0) return Offset.zero;
    return Offset(dx / d * 2 * dir, dy / d * 1.6);
  }

  bool get vertical => held || cur?.type == 'climb';

  @override
  void dispose() {
    status.dispose();
    super.dispose();
  }
}

final petEngineProvider = Provider<PetEngine>((ref) {
  final e = PetEngine(ref);
  ref.listen(topicProvider('pet'), (_, n) {
    final d = n?.data;
    if (d is PetData) e.onData(d);
  }, fireImmediately: true);
  ref.listen(timerProvider, (_, t) => e.timer = t, fireImmediately: true);
  ref.listen(topicProvider('media'), (_, n) {
    final d = n?.data;
    e.playing = d is MediaData && d.playing;
  }, fireImmediately: true);
  ref.listen(agentProvider, (_, c) => e.online = c.live, fireImmediately: true);
  ref.onDispose(e.dispose);
  return e;
});
