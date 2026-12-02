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
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/conn/controller.dart';
import '../../core/data/topics.dart';
import '../../core/proto/models.dart';
import '../../core/settings.dart';
import '../../core/timer.dart';
import 'cat_art.dart';
import 'laser_score.dart';
import 'pet_ledges.dart' show readingOrder;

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
/// What each bond unlock does, for the level-up toast.
const petUnlockText = {
  'blink': 'Slow-blinks when you pet it',
  'come': 'Always comes when called',
  'gift': 'Brings you a gift every day',
  'music_nap': 'Naps on the Music widget',
  'highfive': 'High five: tap its raised paw',
  'greet': 'Greets you when the app opens',
  'follow': 'Follows your finger between widgets',
  'golden': 'Brings a golden gift every week',
  'best_friends': 'Best friends!',
};

const _expr = {
  'happy': CatExpr.happy, 'playful': CatExpr.wide, 'content': CatExpr.neutral, 'hungry': CatExpr.neutral,
  'sleepy': CatExpr.neutral, 'sad': CatExpr.sad, 'angry': CatExpr.angry,
};

/// The portrait's look for a mood (concept `needs()`, the `[data-portrait]` cat).
CatLook petPortraitLook(String mood, bool asleep, {String? wear}) => CatLook(
      pose: asleep || mood == 'sad' ? CatPose.loaf : CatPose.sit,
      expr: asleep ? CatExpr.sleep : _expr[mood] ?? CatExpr.neutral,
      mood: mood,
      flags: {if (mood == 'angry') 'away', if (asleep) 'breathe'},
      wear: wear,
    );

double _clamp(double v, double a, double b) => v < a ? a : (v > b ? b : v);

/// A ledge: the walkable top edge of a card ([x1]..[x2] at [y]), with the card's sides.
class Plat {
  Plat({required this.x1, required this.x2, required this.y, required this.left, required this.right,
      required this.bottom, this.warm = false, this.bar = false, this.floor = false, this.music = false,
      this.card = -1, this.furn, this.stage, this.marker});
  final double x1, x2, y, left, right, bottom;
  final bool warm, bar, floor, music;

  /// A Music page control it dances on: button | track | volume (null for cards etc.).
  final String? stage;

  /// track / volume: where the playhead / knob is, 0..1 across the bar.
  final double? marker;

  /// A small stage: a round button top (it can slip off).
  bool get small => stage == 'button';

  /// The card's reading-order index on this page (-1: the tab bar, the floor, furniture).
  final int card;

  /// A ledge made by furniture (the scratching post's top platform).
  final String? furn;
}

/// A toy out on a ledge: rolling toys get batted along, pounce toys stalked and pounced on,
/// hiding toys (box, bag, tunnel) sat in. [use] comes from the shop catalog.
/// Small toys (balls, the mouse, the spring...) are drawn bigger than the shop art's size, or
/// at the cat's scale they're a few pixels wide and the cat seems to chase nothing.
const toyScale = 1.9;

class PetToy {
  PetToy(this.kind, {required this.x, required this.y, required this.plat, this.use = 'roll'});
  final String kind; // the item id (yarn, mouse, box, tunnel...)
  final String use; // roll | pounce | hide
  double x, y, vx = 0, angle = 0;
  Plat plat;
}

/// A furniture item placed on a card of the current page (this screen's placements).
class PetFurniture {
  PetFurniture(this.item, {required this.x, required this.y, required this.card, this.plat, this.use = 'sit'});
  final String item; // the item id (bed, post, perch, hammock...)
  final String use; // nap | scratch | sit | climb
  final double x, y;
  final int card;
  final Plat? plat;
}

/// A glass toast under the coin pill ("+10 · Focus session", a level-up).
class PetToast {
  PetToast(this.text, {this.coins = 0, this.icon = 'coin', required this.born, required this.id});
  final String text, icon; // icon: coin | heart
  final int coins, id;
  final double born;
}

/// One queued thing to do (concept step objects).
class PetStep {
  PetStep(this.type,
      {this.x, this.y, this.run = false, this.pose = CatPose.stand, this.flags = '', this.expr, this.dur = 0,
      this.face, this.on, this.tick, this.until, this.cleanup, this.end, this.lock = false, this.plat,
      this.grab, this.hop = false, this.fn, this.startled = false, this.vx = 0, this.vy = 0, this.laser = false,
      this.endsAt = 0, this.cool = 0, this.pounce = false, this.item, this.follow = false, this.slip = false});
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
  final bool follow; // chase: just following the finger (bond level 8), no pouncing
  final bool slip; // fall: slipped off a stage while dancing (comedy: no annoyance)
  // runtime
  double t = 0, x0 = 0, y0 = 0, tT = 1, h = 0, z = 0;
}

/// A bowl or treat on screen, matched to the laptop's by id.
class PetFood {
  PetFood({required this.id, required this.bowl, required this.x, required this.y, this.rest = false, this.plat,
      this.food = 'kibble'});
  final int id;
  final bool bowl;
  final String food; // kibble | tuna | chicken
  double x, y, vy = 0, fill = 1;
  bool rest;
  Plat? plat;
  double? goneAt; // eaten: fades out
}

/// One stretch of a dance: a move held for [bars] bars of 4 beats.
typedef DanceSeg = ({String move, int bars});

/// Plans the cat's dancing an 8-bar phrase at a time, from a shuffle bag: every move comes up
/// once before any comes up again (the bag is refilled and reshuffled when it's empty, and a
/// refill never starts with the move that just ended). Moves last 2 bars, sometimes 4. Loud music
/// only nudges a big move to the front of a fresh bag (quiet music a small one); it never leaves a
/// move out. Without the song's real beat it uses the calm moves only, rotating through all of
/// them. Every 4th phrase ends with a curtain-call bow, and [cue] slots one in (a new song).
class DanceChoreo {
  DanceChoreo([int? seed]) : _r = math.Random(seed ?? DateTime.now().microsecondsSinceEpoch);
  final math.Random _r;

  static const phraseBars = 8;

  /// Every move the bag deals (the bow and the slip are added by the engine).
  static const moves = ['bounce', 'paw', 'sidestep', 'spin', 'hop2', 'disco', 'air', 'clap', 'robot', 'floss', 'twist',
    'shimmy', 'moon', 'bang', 'jazz', 'ymca', 'sprinkler', 'chicken', 'guitar', 'cancan', 'breaking', 'heli', 'wave',
    'salsa', 'dab'];
  static const big = {'bang', 'spin', 'hop2', 'air', 'jazz', 'breaking', 'cancan', 'guitar', 'ymca'};
  static const small = {'shimmy', 'twist', 'paw', 'bounce', 'wave', 'sidestep', 'heli'};

  /// The steady groove (no live beat): only these.
  static const calm = {'bounce', 'paw', 'sidestep', 'twist', 'shimmy', 'clap', 'wave', 'heli', 'salsa', 'sprinkler', 'dab'};

  /// Loudness thresholds for the nudge (the Mac's tap mostly reports 0.5 - 0.9).
  static const loud = .78, quiet = .58;

  final _bags = <bool, List<String>>{true: [], false: []};
  String? _last;

  /// The next move from the bag ([live] picks the full bag or the calm one).
  String draw({required double level, required bool live}) {
    final bag = _bags[live]!;
    if (bag.isEmpty) {
      bag.addAll(live ? moves : moves.where(calm.contains));
      bag.shuffle(_r);
      // a light nudge by loudness: one fitting move to the front, nothing left out
      final want = level >= loud ? big : level <= quiet ? small : null;
      if (want != null) {
        final i = bag.indexWhere((m) => want.contains(m) && m != _last);
        if (i > 0) bag.insert(0, bag.removeAt(i));
      }
      // never the same move twice across a refill
      if (bag.first == _last && bag.length > 1) bag.add(bag.removeAt(0));
    }
    return _last = bag.removeAt(0);
  }

  int _phrases = 0;

  /// One phrase: moves of 2 bars (sometimes 4) filling 8 bars; every 4th ends with a 1-bar bow.
  List<DanceSeg> phrase({required double level, required bool live}) {
    final out = <DanceSeg>[];
    final bow = ++_phrases % 4 == 0;
    final fill = phraseBars - (bow ? 1 : 0);
    var bars = 0;
    while (bars < fill) {
      final left = fill - bars;
      final len = left >= 4 && _r.nextDouble() < .25 ? 4 : math.min(2, left);
      out.add((move: draw(level: level, live: live), bars: len));
      bars += len;
    }
    if (bow) out.add((move: 'bow', bars: 1));
    return out;
  }

  final _plans = <int, List<DanceSeg>>{};

  /// Tests: dance only this move.
  @visibleForTesting
  String? only;

  /// A bow cued (a new song) from beat [cueFrom] for a bar.
  int? _cueFrom;
  void cue(int beat) => _cueFrom = beat;

  /// The move at beat [beat] and the beat within it (0..), planning each phrase as it starts.
  /// [beat] must count steadily up (the engine's continuous dance beat).
  (String, int) at(int beat, {required double level, required bool live}) {
    if (only != null) return (only!, beat % 8);
    final cf = _cueFrom;
    if (cf != null && beat >= cf && beat < cf + 4) return ('bow', beat - cf);
    final pi = (beat / (phraseBars * 4)).floor();
    final plan = _plans[pi] ??= phrase(level: level, live: live);
    _plans.removeWhere((k, _) => k < pi - 1 || k > pi + 1);
    var b = beat - pi * phraseBars * 4;
    for (final seg in plan) {
      if (b < seg.bars * 4) return (seg.move, b);
      b -= seg.bars * 4;
    }
    return (plan.last.move, 0);
  }

  /// The segment index within its phrase at [beat] changes here: a new move starts.
  bool segmentStart(int beat) {
    final pi = (beat / (phraseBars * 4)).floor();
    final plan = _plans[pi];
    if (plan == null) return false;
    var b = beat - pi * phraseBars * 4;
    for (final seg in plan) {
      if (b == 0) return true;
      if (b < seg.bars * 4) return false;
      b -= seg.bars * 4;
    }
    return false;
  }

  /// What [move] looks like at beat [beatIn] of it: (pose, flags).
  static (CatPose, String) look(String move, int beatIn) => switch (move) {
        'paw' => (CatPose.sit, beatIn % 4 < 2 ? 'dance paw' : 'dance'),
        'spin' => (CatPose.stand, beatIn < 2 ? 'dance spin' : 'dance'),
        'bang' || 'moon' || 'breaking' || 'heli' => (CatPose.stand, 'dance mv-$move'),
        _ when uprightMoves.contains(move) => (CatPose.stand, 'dance up mv-$move'),
        _ => (CatPose.stand, 'dance'),
      };
}

class PetEmote {
  PetEmote(this.kind, this.x, this.y, this.dx, this.born);
  final String kind; // heart | anger | note | spark | sparkle | z | !
  final double x, y, dx, born;
}

class PetBubble {
  PetBubble(this.text, {this.icon, this.btn, this.act, required this.serial});
  final String text;
  final String? icon, btn, act;
  final int serial;
}

/// A laser chase round in progress (Pet tab mini-game).
class LaserRound {
  LaserRound(this.id, this.endsAt, this.score);
  final String id;

  /// ms on the engine clock.
  final double endsAt;
  final LaserScore score;

  /// When the last pounce landed and what it won (0 = a miss), for the bar's flash.
  double lastAt = -1e9;
  int lastPts = 0;

  /// The widget the dot was over when the pounce in flight launched (null = none in flight).
  Object? aimedAt;
}

/// What the laptop said when a round ended.
class LaserResult {
  const LaserResult({required this.score, this.coins = 0, this.best = 0, this.newBest = false,
      this.paidRound = true, this.failed = false});
  final int score, coins, best;
  final bool newBest, paidRound, failed;
}

class PetEngine extends ChangeNotifier {
  PetEngine(this.ref);
  final Ref ref;

  /// Page-level changes (mood, sleep, laser): the Pet page listens to this, not to frames.
  final status = ValueNotifier<int>(0);

  final _clock = Stopwatch()..start();
  double now() => _clock.elapsedMicroseconds / 1000.0 + clockShiftMs;

  /// Tests: moves the engine's clock (and its idea of the wall clock) on, so a long dance can be
  /// simulated frame by frame.
  @visibleForTesting
  double clockShiftMs = 0;
  final _r = math.Random();
  double get _rnd => _r.nextDouble();
  double rand(double a, double b) => a + _rnd * (b - a);
  T pick<T>(List<T> a) => a[_r.nextInt(a.length)];

  // ------------------------------------------------------------- inputs (from the app)

  PetData? data;
  TimerState timer = const TimerState();
  bool playing = false, online = true;

  // ------------------------------------------------------------- dancing (Music page)

  /// The music's beat from the laptop (`media.beat`), and when it arrived (engine clock).
  MediaBeat? beatData;
  double beatGot = -1e9;

  /// Agent clock - phone clock (ms): beats are timed on the laptop's clock.
  int Function() skewMs = () => 0;

  /// Without live beats (playing on another device, no permission) it grooves at this tempo.
  static const grooveBpm = 100.0;
  final int _grooveT0 = DateTime.now().millisecondsSinceEpoch;

  /// The beat right now (beat n at n.0) and whether it's the song's real beat.
  (double, bool) beatNow([int? wallMs]) {
    final wall = wallMs ?? DateTime.now().millisecondsSinceEpoch + clockShiftMs.round();
    final b = beatData;
    if (b != null && b.usable && now() - beatGot < 4000) return (b.beatAt(wall + skewMs()), true);
    return ((wall - _grooveT0) * grooveBpm / 60000, false);
  }

  /// Dancing: the beat count the painter dances to, and how big the moves are (0..1).
  double? danceBeat;
  double danceAmp = 1;
  int _danceN = -1;

  /// How far up on its hind legs it is (0..1, the hop between four legs and two).
  double danceRise = 0;

  /// The current dance move (see [DanceChoreo]).
  String danceMoveNow = 'bounce';
  final choreo = DanceChoreo();
  bool _begNext = false;

  /// On the Music page while something plays, a cat that's up for it dances.
  bool get danceTime =>
      page == 'music' && playing && cfg.music && !asleep && mood != 'sleepy' && mood != 'angry' && round == null &&
      !laserOn && !held;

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

  // ------------------------------------------------------------- laser chase (mini-game)

  LaserRound? round;
  LaserResult? result;
  double resultUntil = 0;
  bool _starting = false;

  /// Seconds left in the round (0 when none).
  double get roundLeft => round == null ? 0 : math.max(0, (round!.endsAt - now()) / 1000);

  /// Starts a round on the laptop (it takes some energy). Returns why it couldn't, or null.
  Future<String?> startRound() async {
    if (round != null || _starting) return null;
    _starting = true;
    final r = await ref.read(agentProvider.notifier).request('pet.game.start', {'game': 'laser'});
    _starting = false;
    if (!r.ok) return r.message ?? 'The laptop couldn’t start a round';
    final rules = data?.laserRules;
    final secs = ((r.result['seconds'] as num?) ?? rules?.seconds ?? 30).toDouble();
    round = LaserRound('${r.result['round']}', now() + secs * 1000,
        LaserScore(comboCards: rules?.comboCards ?? 3, mult: rules?.comboMult ?? 2, hitRadius: rules?.hitRadius ?? .45));
    result = null;
    laserOn = true;
    laserUntil = round!.endsAt + 1000;
    if (px < 0 || py < 0) {
      // no finger yet: start the dot in the middle of the screen
      px = W / 2;
      py = H * .45;
      pt = now();
    }
    hush();
    wakeUp();
    interrupt();
    chase(secs, true);
    status.value++;
    notifyListeners();
    return null;
  }

  /// Ends the round (time up or Stop) and asks the laptop for the coins.
  Future<void> finishRound() async {
    final r = round;
    if (r == null) return;
    round = null;
    laserOn = false;
    interrupt();
    status.value++;
    final score = r.score.score;
    final res = await ref.read(agentProvider.notifier).request('pet.game.finish', {'game': 'laser', 'round': r.id, 'score': score});
    int n(String k) => ((res.result[k] as num?) ?? 0).toInt();
    result = res.ok
        ? LaserResult(score: n('score'), coins: n('coins'), best: n('best'), newBest: res.result['new_best'] == true,
            paidRound: res.result['paid_round'] != false)
        : LaserResult(score: score, failed: true);
    resultUntil = now() + 4000;
    if (res.ok && result!.newBest) emote('heart', 3);
    status.value++;
    notifyListeners();
  }

  void closeResult() {
    result = null;
    status.value++;
    notifyListeners();
  }

  /// The widget a hit happened over (combo needs different ones): the card under the dot, else
  /// the ledge below it (tab bar, floor).
  Object _hitLedge(Offset dot) {
    for (var i = 0; i < cardRects.length; i++) {
      if (cardRects[i].inflate(8).contains(dot)) return 'card$i';
    }
    final p = platUnder(dot.dx, dot.dy);
    return p.floor ? 'floor' : (p.bar ? 'bar' : '${p.y.round()}:${p.x1.round()}');
  }

  /// Tests: score a pounce landing where the cat is now.
  /// [aimedAt]: the widget the dot was over at launch (null = not tracked). Afterwards a pounce
  /// already in flight can't score against the positions the test set up.
  @visibleForTesting
  void debugScorePounce({Object? aimedAt}) {
    final r = round;
    if (r == null) return;
    r.aimedAt = aimedAt;
    _scorePounce();
    r.aimedAt = const Object();
  }

  /// The widget a pounce would be scored over ([_hitLedge]), for tests.
  @visibleForTesting
  Object debugHitLedge(Offset dot) => _hitLedge(dot);

  /// A pounce just landed during a round: did the paws come down on the dot?
  void _scorePounce() {
    final r = round;
    if (r == null) return;
    final strike = Offset(x + dir * cw * .3, y - ch * .3), dot = Offset(px, py);
    final ledge = _hitLedge(dot), aimed = r.aimedAt;
    r.aimedAt = null;
    // The dot jumped to another widget while the cat was in the air: that pounce doesn't count
    // either way (moving it along the same widget mid-pounce is still a miss).
    if (aimed != null && aimed != ledge) return;
    final hit = r.score.isHit(strike, dot, cw);
    final pts = r.score.pounce(hit: hit, ledge: ledge);
    r
      ..lastAt = now()
      ..lastPts = pts;
    emote(hit ? '+$pts' : 'miss');
    status.value++;
  }

  PetBubble? bubble;
  double _bubbleUntil = 0;
  int _bubbleSerial = 0;
  final emotes = <PetEmote>[];

  // ------------------------------------------------------------- the game (coins, toys, furniture)

  /// The page the shell shows (furniture is placed per page).
  String page = 'home';
  final toasts = <PetToast>[];
  int _toastSerial = 0;

  /// The top bar's coin pill, in layer coordinates (coin toasts sit under it).
  Rect? coinRect;

  /// Top-bar controls in layer coordinates: the cat doesn't settle over them, and while it
  /// covers one, taps go to the control.
  List<Rect> avoid = const [];

  /// Would the cat, standing at (x, y), cover a control?
  bool blocks(double x, double y) {
    final body = Rect.fromLTRB(x - cw * .45, y - ch * .95, x + cw * .45, y);
    return avoid.any((r) => r.overlaps(body));
  }

  /// The spot on [p] nearest the cat that's clear of the controls (null if there's none).
  double? _clearNear(Plat p) {
    final step = cw / 4;
    for (var k = 1; k <= 60; k++) {
      for (final dx in [k * step, -k * step]) {
        final nx = x + dx;
        if (nx >= p.x1 && nx <= p.x2 && !blocks(nx, p.y)) return nx;
      }
    }
    return null;
  }

  /// A random spot on [p] clear of the controls (any spot if there's none).
  double spot(Plat p) {
    for (var i = 0; i < 12; i++) {
      final x = rand(p.x1, p.x2);
      if (!blocks(x, p.y)) return x;
    }
    return rand(p.x1, p.x2);
  }

  /// This page's cards (tab bar excluded) in reading order: furniture's card keys.
  List<Rect> cardRects = [];
  List<PetFurniture> furniture = [];
  PetToy? toy;
  bool inBox = false, carrying = false, _greeted = false;

  /// The furniture the cat is in or on right now (sleeping in the bed, sitting on the shelf...).
  PetFurniture? seat;

  /// In a bed-like piece whose front layer goes over the cat.
  bool get inBed => seat != null && propLayered.contains(seat!.item);

  /// How far above the ledge the cat is drawn: sitting in a box, lying on a cushion, on a shelf.
  double get lift {
    final t = toy;
    if (inBox && t != null) return t.kind == 'tunnel' ? (propSeats['tunnel'] ?? 6) * u : (propSizes[t.kind]?.height ?? 64) * u * .3;
    final f = seat;
    return f == null ? 0 : (propSeats[f.item] ?? 0) * u;
  }

  /// The furniture being placed: where it is (the finger drags it; ✓ places it on the card
  /// under it, ✗ cancels). Lifting the finger never places anything.
  Offset? ghost;
  double _giftAgainAt = 0;

  /// Furniture being placed (dragged with the finger), and whether it was already placed.
  String? placing;
  bool placingMove = false;
  double _playSecs = 0;
  bool _react = false, _celebrate = false;
  int? _seenEvent;
  bool _seenLoaded = false;

  SharedPreferences? get _prefs {
    try {
      return ref.read(prefsProvider);
    } catch (_) {
      return null;
    }
  }

  bool has(String unlock) => data?.has(unlock) ?? false;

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
    if ((_play < .5 && _playSecs < 1) || (!force && t - _playSent < 5000)) return;
    _send('play', {
      'fun': double.parse(math.min(30.0, _play).toStringAsFixed(1)),
      'secs': _playSecs.round(),
    });
    _play = 0;
    _playSecs = 0;
    _playSent = t;
  }

  // ------------------------------------------------------------- data in

  void onData(PetData d) {
    final was = data;
    data = d;
    if (was == null || was.settings.size != d.settings.size || was.settings.show != d.settings.show) _sig = '';
    _syncFood(d);
    _events(d);
    if (d.giftReady == null && carrying) {
      carrying = false;
      if (sticky == 'gift') hush();
    }
    status.value++;
  }

  /// New coins, level-ups and gifts: a toast each, and one reaction from the cat. The newest
  /// handled id is remembered, so a screen never celebrates the same thing twice.
  void _events(PetData d) {
    final prefs = _prefs;
    if (!_seenLoaded) {
      _seenLoaded = true;
      _seenEvent = prefs?.getInt('pet.seenEvent');
    }
    final top = d.events.fold<int>(0, (m, e) => math.max(m, e.id));
    if (_seenEvent == null) {
      // First time this screen sees the cat: everything so far is old news.
      _seenEvent = top;
      prefs?.setInt('pet.seenEvent', top);
      return;
    }
    final fresh = d.events.where((e) => e.id > _seenEvent!).toList()..sort((a, b) => a.id.compareTo(b.id));
    if (fresh.isEmpty) return;
    _seenEvent = top;
    prefs?.setInt('pet.seenEvent', top);
    final t = now();
    // Several at once arrive one after another.
    double next() => toasts.isEmpty ? t : math.max(t, toasts.last.born + 700);
    for (final e in fresh) {
      if (e.type == 'level') {
        final what = petUnlockText[e.unlock];
        toasts.add(PetToast('Bond level ${e.level ?? d.level}${what == null ? '' : ' · $what'}',
            icon: 'heart', born: next(), id: ++_toastSerial));
        _celebrate = true;
      } else if (e.coins > 0) {
        toasts.add(PetToast(e.text, coins: e.coins, born: next(), id: ++_toastSerial));
        _react = true;
      }
    }
    while (toasts.length > 4) {
      toasts.removeAt(0);
    }
  }

  /// Toasts last 3.4 s; a queue of them shows up to 3 at once.
  static const toastMs = 3400.0;

  bool _targets(PetFood f) => cur?.item == f || steps.any((s) => s.item == f);

  void _syncFood(PetData d) {
    // bowl
    final b = d.bowl;
    if (bowl != null && bowl!.goneAt == null && (b == null || b.id != bowl!.id) && !_targets(bowl!)) {
      bowl!.goneAt = now();
    }
    if (b != null && (bowl == null || bowl!.goneAt != null) && !_eaten.contains(b.id) && started) {
      final p = plat != null && !plat!.bar && plat!.stage == null ? plat! : floorP!; // never on a control
      final side = x < (p.x1 + p.x2) / 2 ? 1 : -1;
      final bx = _clamp(plat == p ? x + side * cw * 1.1 : (p.x1 + p.x2) / 2, p.x1 + 20, p.x2 - 20);
      bowl = PetFood(id: b.id, bowl: true, x: bx, y: p.y, rest: true, plat: p, food: b.food);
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
      flags: {...flags.split(' ').where((f) => f.isNotEmpty), if (carrying) 'carry'},
      wear: data?.wearing,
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
  /// The Music page's controls (set by the layer before [layout]): rect, kind and marker.
  List<(Rect, String, double?)> stageRects = const [];

  void layout(Size size, List<(Rect, bool warm, bool bar, bool music)> cards) {
    W = size.width;
    H = size.height;
    u = .56 * ({'s': .8, 'm': 1.0, 'l': 1.25}[cfg.size] ?? 1.0);
    cw = 140 * u;
    ch = 110 * u;
    final pageCards = [for (final c in cards) if (!c.$3) c.$1];
    final order = readingOrderOf(pageCards);
    cardRects = List.filled(pageCards.length, Rect.zero);
    for (var i = 0; i < pageCards.length; i++) {
      cardRects[order[i]] = pageCards[i];
    }
    final out = <Plat>[];
    for (final (r, warm, bar, music) in cards) {
      final inset = math.min(16.0, r.width * .1);
      if (r.width < cw * .95 || r.top < ch * .8 || r.top > H - 6) continue;
      out.add(Plat(x1: r.left + inset, x2: r.right - inset, y: r.top, left: r.left, right: r.right,
          bottom: r.bottom, warm: warm, bar: bar, music: music, card: bar ? -1 : cardRects.indexOf(r)));
    }
    // This screen's furniture on this page.
    furniture = [];
    for (final f in data?.placements['phone'] ?? const <PetPlace>[]) {
      if (f.page != page || f.card < 0 || f.card >= cardRects.length || !(data?.owned.contains(f.item) ?? false)) {
        continue;
      }
      final r = cardRects[f.card];
      final fx = r.left + _clamp(f.fx, .08, .92) * r.width;
      final p = out.where((q) => q.card == f.card).firstOrNull;
      final use = data?.catalog.useOf(f.item) ?? 'sit';
      furniture.add(PetFurniture(f.item, x: fx, y: r.top, card: f.card, plat: p, use: use));
      if (use == 'climb') {
        // its top platform (the post's, the cat tree's) is a small ledge of its own...
        final top = r.top - (propSeats[f.item] ?? propSizes[f.item]?.height ?? 118) * u;
        final half = (f.item == 'tree' ? 26.0 : 2.0) * u;
        // ...with the same headroom rule as cards: on a top-row card it'd be off the screen
        if (top >= ch * .8) {
          out.add(Plat(x1: fx - half, x2: fx + half, y: top, left: fx - (propSizes[f.item]?.width ?? 40) / 2 * u,
              right: fx + (propSizes[f.item]?.width ?? 40) / 2 * u, bottom: r.top, furn: f.item));
        }
      }
    }
    // The Music page's controls: stages it dances on (round button tops, the track and volume bars).
    for (final (r, kind, marker) in stageRects) {
      if (r.top < ch * .8 || r.top > H - 6 || r.width < 8) continue;
      if (kind == 'button') {
        final w = math.max(3.0, r.width * .14);
        out.add(Plat(x1: r.center.dx - w, x2: r.center.dx + w, y: r.top + 1.5, left: r.left, right: r.right,
            bottom: r.bottom, stage: kind));
      } else {
        out.add(Plat(x1: r.left + 6, x2: r.right - 6, y: r.center.dy - 2, left: r.left, right: r.right, bottom: r.bottom,
            stage: kind, marker: marker));
      }
    }
    floorP = Plat(x1: cw * .4, x2: W - cw * .4, y: H - 3, left: 0, right: W, bottom: H, floor: true);
    out.add(floorP!);
    plats = out;
    _relayout();
    _seedGhost();
  }

  /// Reading order of [rects] (rows top to bottom, then left to right): index per rect.
  static List<int> readingOrderOf(List<Rect> rects) => readingOrder(rects);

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
    x = blocks((p.x1 + p.x2) / 2, p.y) ? spot(p) : (p.x1 + p.x2) / 2;
    y = p.y;
    steps = [_sit(1.4), PetStep('pose', pose: CatPose.stand, flags: 'stretch', dur: 1.6)];
    started = true;
    if (data != null) _syncFood(data!);
    // Bond level 7: says hello when the app opens.
    if (has('greet') && !_greeted && !(data?.asleep ?? false)) {
      _greeted = true;
      final tp = _topNear(W / 2);
      if (tp != null) go(tp, W / 2);
      steps.add(_sit(2.6, expr: CatExpr.happy, on: () {
        say('Mrrp! Welcome back', dur: 2.4);
        emote('heart', 3);
      }));
    }
  }

  /// The top-row ledge (a card, not the tab bar or furniture) whose span is closest to [tx].
  Plat? _topNear(double tx) {
    final cards = plats.where((p) => !p.floor && !p.bar && p.furn == null).toList();
    if (cards.isEmpty) return null;
    final topY = cards.map((p) => p.y).reduce(math.min);
    final row = cards.where((p) => p.y - topY < 12).toList();
    double d(Plat p) => tx < p.x1 ? p.x1 - tx : (tx > p.x2 ? tx - p.x2 : 0);
    return row.reduce((a, b) => d(b) < d(a) ? b : a);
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
    final list = plats.where((p) => p != plat && p.stage == null && (!p.floor || _rnd < .25)).toList();
    if (list.isEmpty) return plat ?? floorP!;
    if (far) {
      double dist(Plat p) => ((p.x1 + p.x2) / 2 - px).abs() + (p.y - py).abs();
      return list.reduce((a, p) => dist(p) > dist(a) ? p : a);
    }
    return pick(list);
  }

  // ------------------------------------------------------------- things it does

  PetStep _sit(double dur, {String flags = '', CatExpr? expr, VoidCallback? on, VoidCallback? cleanup}) =>
      PetStep('pose', pose: CatPose.sit, dur: dur, flags: flags, expr: expr, on: on, cleanup: cleanup);

  void idle() {
    // Bond unlocks and furniture first (each with its own chance), then the concept's idles.
    final u2 = _rnd;
    if (has('best_friends') && u2 < .07) {
      return steps.add(PetStep('pose', pose: CatPose.stand, flags: 'spin', expr: CatExpr.happy, dur: 1.4,
          on: () => emote('heart', 2)));
    }
    if (has('highfive') && (mood == 'content' || mood == 'happy') && u2 < .22) {
      return steps.add(_sit(4, flags: 'paw', expr: CatExpr.wide));
    }
    List<PetFurniture> using(String use) => furniture.where((f) => f.use == use && f.plat != null).toList();
    final climbs = using('climb'), scratchers = using('scratch'), sits = using('sit');
    if (climbs.isNotEmpty && _rnd < .22) return _usePost(pick(climbs));
    if (scratchers.isNotEmpty && _rnd < .2) return _useScratcher(pick(scratchers));
    if (sits.isNotEmpty && _rnd < .28) return _useSpot(pick(sits));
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
    go(tp, spot(tp));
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
    final beds = furniture.where((f) => f.use == 'nap' && f.plat != null).toList();
    final spots = plats.where((p) => p.warm || (p.music && has('music_nap'))).toList();
    final bed = beds.isNotEmpty && _rnd < .8 ? pick(beds) : null;
    final tp = bed != null ? bed.plat! : (spots.isNotEmpty && _rnd < .7 ? pick(spots) : choosePlat());
    // the igloo: its head shows in the door
    final dx = bed == null ? 0.0 : (propCatDx[bed.item] ?? 0) * u;
    final face = dx != 0 ? 1 : null;
    go(tp, bed != null ? bed.x + dx : spot(tp));
    steps.addAll([
      PetStep('pose', pose: CatPose.stand, flags: 'knead', dur: 1.6, face: face),
      PetStep('pose', pose: CatPose.loaf, expr: CatExpr.sleep, flags: 'breathe', dur: 999, lock: true, face: face,
          on: () {
            if (bed != null && (x - bed.x - dx).abs() < cw * .3) seat = bed;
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
            seat = null;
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

  // ------------------------------------------------------------- toys and furniture

  /// Plays with an owned toy on the current ledge: bats the yarn about, stalks and pounces
  /// on the mouse, or sits in the box.
  String? _lastToy;

  /// Where it dances: one of the Music page's controls (the play buttons, the track bar, the volume
  /// bar: the buttons and bars are favoured, never [not] — the one it's hopping off), else the
  /// lowest card on the page, else the tab bar, else the floor.
  Plat _dancePlat([Plat? not]) {
    final stages = plats.where((p) => p.stage != null && p != not && !blocks((p.x1 + p.x2) / 2, p.y)).toList();
    if (stages.isNotEmpty) {
      double w(Plat p) => switch (p.stage) { 'track' => 4.0, 'volume' => 3.0, _ => 3.0 };
      var pickAt = _rnd * stages.fold<double>(0, (a, p) => a + w(p));
      for (final p in stages) {
        pickAt -= w(p);
        if (pickAt <= 0) return p;
      }
      return stages.last;
    }
    final cards = plats.where((p) => !p.floor && !p.bar && p.furn == null && p.stage == null && p.x2 - p.x1 > cw * 1.5).toList();
    if (cards.isNotEmpty) return cards.reduce((a, b) => b.y > a.y ? b : a);
    return plats.where((p) => p.bar).firstOrNull ?? floorP!;
  }

  /// Where on [p] it dances: on a bar, at the playhead / knob; otherwise the middle.
  double _danceX(Plat p) {
    final m = p.marker;
    final x0 = m != null ? p.left + m.clamp(0.0, 1.0) * (p.right - p.left) : (p.x1 + p.x2) / 2;
    return _clamp(x0, p.x1, p.x2);
  }

  /// Walks (or jumps) to a stage, then dances until the music stops or you leave the Music page.
  void dance([Plat? not]) {
    final p = _dancePlat(not);
    var sx = _danceX(p);
    if (p.stage == null && blocks(sx, p.y)) sx = spot(p);
    go(p, sx);
    steps.add(PetStep('dance', x: sx, lock: true));
  }

  /// Dancing: a continuous beat count, locked to the song's beat. The laptop's beat numbers count
  /// from a recent beat that it moves on twice a second, so they restart near 0 all the time; the
  /// choreography needs a count that keeps going up. Each new reading keeps its phase and takes the
  /// whole beats from where the count should be by now.
  double? _contBeat;
  double _contAt = 0;
  double danceBeatFrom(double raw, double bpm, double nowMs) {
    final prev = _contBeat;
    double b;
    if (prev == null || nowMs - _contAt > 3000) {
      b = raw - raw.floorToDouble(); // a fresh start: keep the phase, count from 0
    } else {
      final expect = prev + (nowMs - _contAt) * bpm / 60000;
      b = raw + (expect - raw).roundToDouble();
      if (b < prev - .25) b = expect; // never backwards
    }
    _contBeat = b;
    _contAt = nowMs;
    return b;
  }

  /// Dancing on a small stage: a slip is planned for this beat (the wobble starts, then it falls).
  int? _slipBeat;
  int _slips = 0;
  @visibleForTesting
  int get slips => _slips;

  /// About one move in six on a small stage ends in a slip.
  static const slipChance = 1 / 6;

  /// The song it's dancing to (a new one gets a bow).
  String? trackTitle;
  String? _dancedTo;


  void playWith(String kind) {
    final p = plat ?? floorP;
    if (p == null) return idle();
    final side = _rnd < .5 ? -1.0 : 1.0;
    final use = data?.catalog.useOf(kind) ?? 'roll';
    if (use == 'hide') {
      final bw = (propSizes[kind]?.width ?? 110) * u;
      final bx = _clamp(x + side * cw * .9, p.x1 + bw / 2, p.x2 - bw / 2);
      if (p.x2 - p.x1 < bw) return zoomies();
      toy = PetToy(kind, x: bx, y: p.y, plat: p, use: use);
      // the tunnel: it runs in and its head peeks out of the far end
      final inX = bx + (propCatDx[kind] ?? 0) * u * side;
      go(p, bx - side * cw * .55);
      steps.addAll([
        PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .35, face: side.toInt()),
        PetStep('jump', x: inX, y: p.y, plat: p, hop: true),
        PetStep('pose', pose: CatPose.loaf, expr: kind == 'tunnel' ? CatExpr.wide : CatExpr.happy, dur: rand(6, 10),
            lock: true, face: side.toInt(),
            on: () {
              inBox = true;
              emote('heart');
            },
            tick: (dt, c) => _playSecs += dt,
            cleanup: () => inBox = false),
        PetStep('jump', x: _clamp(bx + side * cw * .9, p.x1, p.x2), y: p.y, plat: p, hop: true),
        PetStep('fn', fn: _toyDone),
      ]);
      return;
    }
    final pounce = use == 'pounce';
    final tx = _clamp(x + side * cw * (pounce ? 1.4 : .9), p.x1 + 10, p.x2 - 10);
    toy = PetToy(kind, x: tx, y: p.y, plat: p, use: use);
    final rounds = pounce ? 3 + _r.nextInt(2) : 4 + _r.nextInt(3);
    for (var i = 0; i < rounds; i++) {
      steps.add(PetStep('fn', fn: () {
        final t = toy;
        if (t == null) return;
        final s2 = x <= t.x ? 1.0 : -1.0;
        if (t.use == 'pounce') {
          steps.insertAll(0, [
            PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .5, face: s2.toInt()),
            PetStep('walk', x: t.x - s2 * cw * .6, flags: 'crouch walk', expr: CatExpr.wide),
            PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .35),
            PetStep('jump', x: t.x - s2 * cw * .15, y: t.plat.y, plat: t.plat, pounce: true),
            PetStep('fn', fn: () => _bat(s2)),
            PetStep('pose', pose: CatPose.stand, expr: CatExpr.wide, dur: .6),
          ]);
        } else {
          steps.insertAll(0, [
            PetStep('walk', x: t.x - s2 * cw * .35, run: true),
            PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .3, face: s2.toInt()),
            PetStep('fn', fn: () => _bat(s2)),
            PetStep('pose', pose: CatPose.stand, expr: CatExpr.wide, dur: .4),
          ]);
        }
      }));
    }
    steps.addAll([PetStep('fn', fn: _toyDone), _sit(2, expr: CatExpr.happy)]);
  }

  void _bat(double side) {
    final t = toy;
    if (t == null) return;
    // the wand only bobs where it is, the catnip pillow gets a kick and lots of love
    t.vx = side * cw * (t.kind == 'wand' ? .3 : t.kind == 'catnip' ? rand(1, 1.6) : rand(2.4, 3.8));
    if (t.kind == 'catnip') {
      emote('heart', 3);
    } else {
      emote(t.use == 'pounce' ? '!' : 'heart');
    }
  }

  void _toyDone() {
    toy = null;
    inBox = false;
    _addPlay(4);
    _flushPlay(force: true);
  }

  /// Scratches the post (or, now and then, climbs to its top and sits there).
  void _usePost(PetFurniture post) {
    final top = plats.where((p) => p.furn == post.item && ((p.x1 + p.x2) / 2 - post.x).abs() < 1).firstOrNull;
    if (top != null && _rnd < .3) {
      go(top, post.x);
      steps.add(_sit(rand(3, 5), expr: CatExpr.happy));
      return;
    }
    final side = x <= post.x ? -1.0 : 1.0;
    go(post.plat!, post.x + side * cw * .32);
    steps.add(PetStep('pose', pose: CatPose.stand, flags: 'scratch', expr: CatExpr.happy, dur: rand(2, 3),
        face: (-side).toInt()));
  }

  /// Kneads and scratches the flat scratcher, standing on it.
  void _useScratcher(PetFurniture f) {
    go(f.plat!, f.x);
    steps.add(PetStep('pose', pose: CatPose.stand, flags: 'knead', expr: CatExpr.happy, dur: rand(2, 3.2),
        on: () => seat = (x - f.x).abs() < cw * .3 ? f : null, cleanup: () => seat = null));
  }

  /// A favourite spot: sits on the perch or the shelf, nibbles the cat grass, watches the fish.
  void _useSpot(PetFurniture f) {
    final side = x <= f.x ? -1.0 : 1.0;
    switch (f.item) {
      case 'grass':
        go(f.plat!, f.x + side * cw * .5);
        steps.add(PetStep('pose', pose: CatPose.stand, flags: 'eat', expr: CatExpr.happy, dur: rand(2.5, 4),
            face: (-side).toInt(), on: () => emote('heart')));
      case 'aquarium':
        go(f.plat!, f.x + side * cw * .7);
        steps.add(PetStep('pose', pose: CatPose.sit, expr: CatExpr.wide, dur: rand(5, 8), face: (-side).toInt(),
            tick: (dt, c) {
              c.z += dt;
              if (c.z > 2.2) {
                c.z = 0;
                emote('!');
              }
            }));
      default: // perch, shelf: up on it
        go(f.plat!, f.x);
        steps.add(_sit(rand(4, 7), expr: _rnd < .5 ? CatExpr.happy : CatExpr.neutral, on: () {
          seat = (x - f.x).abs() < cw * .3 ? f : null;
          emote('heart');
        }, cleanup: () => seat = null));
    }
  }

  /// Bond level 4 (daily) / 9 (golden, weekly): carries a coin to you and waits to be thanked.
  void bringGift() {
    carrying = true;
    final golden = data?.giftReady == 'golden';
    final fresh = pInside && now() - pt < 9000;
    final tp = fresh ? platUnder(px, py) : (_topNear(W / 2) ?? floorP!);
    final tx = fresh ? px : W / 2;
    go(tp, tx + (tx > x ? -1 : 1) * cw * .4);
    steps.add(_sit(3, expr: CatExpr.happy, on: () {
      say(golden ? 'A golden gift for you' : 'A gift for you', icon: 'heart', btn: 'Take it', act: 'gift', sticky: 'gift');
      _bubbleUntil = now() + 60000; // waits a minute, then tries again later
      _giftAgainAt = now() + 120000;
    }));
  }

  /// The gift was taken (here or on another screen).
  void giftTaken() {
    carrying = false;
    if (sticky == 'gift') hush();
    emote('heart', 3);
    status.value++;
  }

  /// Bond level 6: the raised paw is up right now.
  bool get pawUp => cur?.type == 'pose' && (cur?.flags.contains('paw') ?? false);

  void highFive() {
    interrupt();
    steps.addAll([
      _sit(.6, flags: 'highfive', expr: CatExpr.happy, on: () {
        emote('heart', 2);
        ref.read(agentProvider.notifier).request('pet.highfive');
      }),
      _sit(1.6, expr: CatExpr.happy),
    ]);
  }

  // ------------------------------------------------------------- coins and level-ups

  /// Coins landed: a happy hop, then off to the toast (the top-row ledge nearest it).
  void _coinReaction() {
    emote('heart');
    if (asleep || held || (cur?.lock ?? false) || inAir) return;
    interrupt();
    final p = plat;
    steps.add(PetStep('pose', pose: CatPose.stand, expr: CatExpr.happy, dur: .25));
    if (p != null) steps.add(PetStep('jump', x: x, y: p.y, plat: p, hop: true));
    final tx = coinRect?.center.dx ?? W - cw;
    final tp = _topNear(tx);
    if (tp != null) go(tp, tx);
    steps.add(_sit(2.5, expr: CatExpr.happy, on: () => emote('heart', 2)));
  }

  /// A new bond level: hops and a burst of hearts, once.
  void _levelUp() {
    emote('heart', 8);
    if (asleep || held || (cur?.lock ?? false) || inAir) return;
    interrupt();
    final p = plat;
    steps.add(PetStep('pose', pose: CatPose.stand, expr: CatExpr.happy, dur: .2));
    if (p != null) {
      steps.addAll([
        PetStep('jump', x: x, y: p.y, plat: p, hop: true),
        PetStep('jump', x: x, y: p.y, plat: p, hop: true),
      ]);
    }
    steps.add(_sit(2.4, expr: CatExpr.happy, on: () => emote('heart', 3)));
  }

  // ------------------------------------------------------------- placing furniture

  /// The page placing starts on (the item appears once that page is showing).
  String? _placeOn;

  /// [onPage]: the page to start on (the Shop sends you Home, or to where the item already is).
  void startPlacing(String item, {bool move = false, String? onPage}) {
    placing = item;
    placingMove = move;
    ghost = null;
    _placeOn = onPage ?? page;
    _seedGhost();
    status.value++;
  }

  /// Puts the item being placed on screen once its page is showing: where it already is (moving
  /// it), else on the lowest widget (clear of the hint banner), else mid-screen.
  void _seedGhost() {
    final item = placing;
    if (item == null || ghost != null || page != _placeOn || W <= 0) return;
    final placed = placingMove ? furniture.where((f) => f.item == item).firstOrNull : null;
    if (placed != null) {
      ghost = Offset(placed.x, placed.y + 4);
    } else if (cardRects.isNotEmpty) {
      final r = cardRects.reduce((a, b) => b.top > a.top || (b.top == a.top && b.width > a.width) ? b : a);
      ghost = Offset(r.center.dx, r.top + 4);
    } else {
      ghost = Offset(W / 2, H * .55);
    }
  }

  void stopPlacing() {
    ghost = null;
    _placeOn = null;
    placing = null;
    placingMove = false;
    status.value++;
  }

  /// Where a drop at [p] lands: the card (reading order) whose top part is under it, and the
  /// x fraction across that card. Null when it isn't over a card.
  /// Anywhere over a card (or just above its top edge) counts; the item always goes on that
  /// card's top edge. Overlapping candidates: the card containing the point wins, then the
  /// nearest top edge.
  (int, double)? dropTarget(Offset p) {
    int? best;
    var bestScore = double.infinity;
    for (var i = 0; i < cardRects.length; i++) {
      final r = cardRects[i];
      if (p.dx < r.left || p.dx > r.right || p.dy < r.top - 40 || p.dy > r.bottom) continue;
      final score = (r.contains(p) ? 0 : 1e6) + (p.dy - r.top).abs();
      if (score < bestScore) {
        bestScore = score;
        best = i;
      }
    }
    if (best == null) return null;
    final r = cardRects[best];
    return (best, ((p.dx - r.left) / r.width).clamp(0.0, 1.0));
  }

  /// The card (and x fraction) the item being placed would go on, if it can go there.
  (int, double)? get ghostTarget {
    final g = ghost, item = placing;
    if (g == null || item == null) return null;
    final t = dropTarget(g);
    if (t == null || coversControls(item, t.$1, t.$2)) return null;
    return t;
  }

  /// Where the item being placed is drawn (its bottom centre): snapped onto its card's top
  /// edge when it's over one, otherwise wherever it's been dragged.
  Offset? get ghostAt {
    final g = ghost;
    if (g == null) return null;
    final t = ghostTarget;
    if (t == null) return g;
    final r = cardRects[t.$1];
    return Offset(r.left + _clamp(t.$2, .08, .92) * r.width, r.top);
  }

  /// Would [item] standing on card [card] at x fraction [fx] cover a top-bar button?
  bool coversControls(String item, int card, double fx) {
    if (card < 0 || card >= cardRects.length) return false;
    final r = cardRects[card], sz = (propSizes[item] ?? const Size(60, 40)) * u;
    final x = r.left + _clamp(fx, .08, .92) * r.width;
    final box = Rect.fromLTWH(x - sz.width / 2, r.top - sz.height, sz.width, sz.height);
    return avoid.any((a) => a.overlaps(box));
  }

  /// The placed furniture item under [p] (to drag it somewhere else).
  PetFurniture? furnitureAt(Offset p) {
    for (final f in furniture) {
      final sz = (propSizes[f.item] ?? const Size(60, 40)) * u;
      if ((p.dx - f.x).abs() < sz.width / 2 + 6 && p.dy <= f.y + 6 && p.dy >= f.y - sz.height - 6) return f;
    }
    return null;
  }

  void chase(double sec, [bool isLaser = false]) =>
      steps.add(PetStep('chase', endsAt: now() + sec * 1000, laser: isLaser));

  void think() {
    // A toy session that got interrupted (a mood change, food...) leaves its toy behind.
    if (toy != null) _toyDone();
    if (laserOn && mood != 'angry') return chase(4, true);
    if (treats.any((t) => t.goneAt == null) || (bowl != null && bowl!.goneAt == null && bowl!.rest)) {
      return fetchFood();
    }
    // Bond level 4 / 9: it has a gift for you.
    if (data?.giftReady != null && mood != 'angry' && mood != 'sleepy' && !carrying && now() > _giftAgainAt) {
      return bringGift();
    }
    // The Music page: it dances to the song (a hungry cat breaks off now and then to beg).
    if (danceTime) {
      if (mood == 'hungry' && _begNext) {
        _begNext = false;
        return beg();
      }
      return dance();
    }
    final freshPtr = pInside && now() - pt < 6000;
    // Bond level 8: follows the finger between widgets even when not playful.
    if (has('follow') && cfg.follow && freshPtr && (mood == 'content' || mood == 'happy') && _rnd < .6) {
      return steps.add(PetStep('chase', endsAt: now() + rand(6, 10) * 1000, follow: true));
    }
    final toys = [for (final t in data?.catalog.toys ?? const <PetShopItem>[]) if (data?.owned.contains(t.id) ?? false) t.id];
    if (toys.isNotEmpty && toy == null && (mood == 'playful' ? _rnd < .45 : mood == 'content' && _rnd < .12)) {
      final fresh = toys.length > 1 ? toys.where((t) => t != _lastToy).toList() : toys;
      _lastToy = pick(fresh);
      return playWith(_lastToy!);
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
    // Bond level 3: always comes when called.
    if (!has('come') && (mood == 'angry' || ((data?.bond ?? 0) < 30 && _rnd < .5))) {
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
      // Bond level 2: a slow blink back at you.
      steps.add(_sit(2.2, expr: has('blink') ? CatExpr.blink : CatExpr.happy, on: () => say('Purr…', dur: 1.6)));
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
        // About to settle over a top-bar button (whatever brought it here): shuffle to the
        // nearest clear spot on this ledge first, then do it there.
        final p = plat;
        if (!c.lock && !held && p != null && blocks(x, y)) {
          final cx = _clearNear(p);
          if (cx != null) {
            steps.insert(0, c);
            cur = PetStep('walk', x: cx);
            cur!.t = 0;
            return;
          }
        }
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
    if (c != null && c.type == 'fall' && c.slip) {
      steps.insertAll(0, [
        PetStep('pose', pose: CatPose.loaf, expr: CatExpr.wide, flags: 'puff', dur: .7, on: () => emote('dizzy', 2)),
        PetStep('pose', pose: CatPose.stand, expr: CatExpr.happy, flags: 'stretch', dur: 1.1),
      ]);
      return;
    }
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
        x += dir * v * (c.flags.contains('crouch') ? .55 : 1);
        setLook(CatPose.stand, c.expr ?? (c.run ? CatExpr.wide : null), c.flags.isNotEmpty ? c.flags : (c.run ? 'run' : 'walk'));
      case 'jump':
        final e = math.min(1.0, c.t / c.tT);
        x = c.x0 + (c.x! - c.x0) * e;
        // the arc stays on screen (like a fall, which stops at ch * .7 going up)
        y = math.max(c.y0 + (c.y! - c.y0) * e - 4 * c.h * e * (1 - e), math.min(ch * .7, c.y!));
        final vy = (c.y! - c.y0) - 4 * c.h * (1 - 2 * e), vx = (c.x! - c.x0).abs() + 1;
        tilt = _clamp(math.atan2(vy, vx) * 57.3, -38, 38);
        setLook(CatPose.stand, CatExpr.wide, 'air');
        if (e >= 1) {
          tilt = 0;
          cur = null;
          if (c.pounce && round != null) {
            if (c.face != null) dir = c.face!.toDouble(); // paws come down facing the dot
            _scorePounce();
          }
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
      case 'dance':
        final p = plat;
        if (p == null || !danceTime) {
          cur = null;
          danceBeat = null;
          danceRise = 0;
          _slipBeat = null;
          if (p != null) steps.add(_sit(1.2, expr: CatExpr.happy));
          return;
        }
        final (raw, live) = beatNow();
        final lvl = beatData?.level ?? .5;
        final bpm = live ? (beatData?.bpm ?? grooveBpm) : grooveBpm;
        final b = danceBeatFrom(raw, bpm, now());
        danceBeat = b;
        danceAmp = live ? .5 + .5 * lvl : .45;
        final n = b.floor();
        // a new song: a curtain-call bow first
        if (trackTitle != null && _dancedTo != null && trackTitle != _dancedTo) choreo.cue(n + 1);
        _dancedTo = trackTitle;
        if (n != _danceN) {
          final first = _danceN < 0;
          if (!first && n % 4 == 0) emote('note');
          if (!first && danceMoveNow == 'clap') emote('spark');
          if (!first && danceMoveNow == 'jazz') emote('sparkle', 2);
          _danceN = n;
          c.cool += 1; // beats danced
          // a hungry cat breaks off after a phrase to ask for food, then comes back
          if (mood == 'hungry' && c.cool > 32) {
            _begNext = true;
            cur = null;
            danceBeat = null;
            return;
          }
          final slip = _slipBeat;
          if (slip != null && n >= slip + 1) {
            // the wobble is over: off it goes (comedy: it lands, sees stars and climbs back up)
            _slipBeat = null;
            _slips++;
            final side = _rnd < .5 ? -1.0 : 1.0;
            dir = side;
            danceBeat = null;
            danceRise = 0;
            cur = PetStep('fall', vx: side * cw * 1.6, vy: -ch * 3, slip: true);
            _begin(cur!);
            return;
          }
          if (slip == n) emote('!');
          if (!first && slip == null) {
            // a new phrase: now and then it hops over to another of the page's controls
            final stages = plats.where((q) => q.stage != null).length;
            if (n % (DanceChoreo.phraseBars * 4) == 0 && stages > 1 && _rnd < .55) {
              cur = null;
              danceBeat = null;
              danceRise = 0;
              dance(p);
              return;
            }
            // a new move on a small stage: now and then it slips (a beat of wobbling, then a fall)
            if (p.small && choreo.segmentStart(n) && _rnd < slipChance) _slipBeat = n + 1;
          }
        }
        var (move, beatIn) = choreo.at(n, level: lvl, live: live);
        if (_slipBeat != null && n >= _slipBeat!) move = 'slip';
        if (move != danceMoveNow) {
          danceMoveNow = move;
          if (uprightMoves.contains(move) != (danceRise > .5)) emote('note');
        }
        // up onto two legs / back down to four: a quick hop
        final up = uprightMoves.contains(move);
        danceRise = _clamp(danceRise + (up ? 1 : -1) * dt / .22, 0, 1);
        // where it dances: on a bar it rides the playhead / sits by the knob; else its spot
        final base = p.stage != null ? _danceX(p) : c.x!;
        final room = p.x2 - p.x1 > cw * .9;
        if (move == 'sidestep' && room) {
          // a step to one side on each beat, facing the way it steps
          final tx = _clamp(base + ((n % 2 == 0) ? -1.0 : 1.0) * cw * .22, p.x1, p.x2);
          if ((tx - x).abs() > 1) dir = (tx - x).sign;
          x += (tx - x) * math.min(1.0, dt * 7);
        } else if (move == 'moon' && room) {
          // moonwalk: slides backwards (legs walking forwards), turning round at the ends
          x -= dir * cw * .5 * dt * bpm / 60;
          final lo = math.max(p.x1, base - cw * .6), hi = math.min(p.x2, base + cw * .6);
          if (x < lo || x > hi) {
            x = _clamp(x, lo, hi);
            dir = -dir;
          }
        } else {
          x += (base - x) * math.min(1.0, dt * 2.5); // back to its spot (on a bar: the moving playhead)
        }
        final (pose, baseFlags) = DanceChoreo.look(move, beatIn);
        var flags = baseFlags;
        if (danceRise > .02 && !flags.contains(' up')) flags = 'dance up mv-$move';
        // faces: wide-eyed robot and slips, open-mouthed head bang, a wink now and then, happy otherwise
        CatExpr expr;
        if (move == 'slip') {
          expr = CatExpr.wide;
        } else if (mood == 'hungry' || mood == 'sad') {
          expr = CatExpr.neutral;
        } else if (move == 'robot') {
          expr = CatExpr.wide;
        } else if (move == 'bang') {
          expr = lvl > .45 ? CatExpr.open : CatExpr.happy;
        } else if ((n * 2654435761) % 11 == 3 && move != 'spin') {
          expr = CatExpr.wide;
          flags = '$flags wink';
        } else {
          expr = CatExpr.happy;
        }
        setLook(pose, expr, flags);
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
          steps = [...route(tp, px, !c.follow), PetStep('chase', endsAt: c.endsAt, laser: c.laser, follow: c.follow)];
          cur = null;
          return;
        }
        final tx = _clamp(px, p.x1, p.x2), dx = tx - x;
        if (!c.follow && !c.laser) {
          _addPlay(.8 * dt);
          _playSecs += dt;
        }
        if (c.laser && round != null) {
          // Laser chase: pounce whenever the dot is in reach, on this ledge or above it.
          c.cool -= dt;
          final above = y - py, side = (px - x).abs() < 1 ? dir : (px - x).sign, reach = (px - x).abs();
          if (c.cool <= 0 && above > -ch * .3 && above <= ch * .7 && reach < cw * 1.8) {
            dir = side;
            round!.aimedAt = _hitLedge(Offset(px, py));
            steps = [
              PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .2),
              PetStep('jump', x: _clamp(px - side * cw * .3, p.x1, p.x2), y: p.y, plat: p, pounce: true, face: side.toInt()),
              PetStep('chase', endsAt: c.endsAt, laser: true, cool: .7),
            ];
            cur = null;
            return;
          }
          if (c.cool <= 0 && above > ch * .7 && above < ch * 3 && reach < cw * 1.2) {
            dir = side;
            round!.aimedAt = _hitLedge(Offset(px, py));
            steps = [
              PetStep('pose', pose: CatPose.stand, flags: 'crouch', expr: CatExpr.wide, dur: .24),
              PetStep('jump', x: px - side * cw * .3, y: py + ch * .3, pounce: true, face: side.toInt()),
              PetStep('chase', endsAt: c.endsAt, laser: true, cool: .9),
            ];
            cur = null;
            return;
          }
        }
        if (dx.abs() > cw * .2) {
          dir = dx.sign;
          x += dir * math.min(dx.abs(), speed(!c.follow) * dt);
          setLook(CatPose.stand, c.follow ? null : CatExpr.wide, c.follow ? 'walk' : 'run');
          return;
        }
        if (c.follow) {
          setLook(CatPose.sit, null);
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
    if (round != null && t >= round!.endsAt) finishRound();
    if (result != null && t > resultUntil) closeResult();
    if (t - _needsAt >= 500) {
      _needsAt = t;
      _needs();
    }
    if (_celebrate) {
      _celebrate = false;
      _react = false;
      _levelUp();
    } else if (_react) {
      _react = false;
      _coinReaction();
    }
    _step(dt);
    final ty = toy;
    if (ty != null && ty.vx != 0) {
      ty.x += ty.vx * dt;
      ty.vx *= 1 - math.min(1.0, 2.2 * dt);
      if (ty.x < ty.plat.x1 || ty.x > ty.plat.x2) {
        ty.x = _clamp(ty.x, ty.plat.x1, ty.plat.x2);
        ty.vx = -ty.vx * .5;
      }
      ty.angle += ty.vx * dt / (11 * u);
      if (ty.vx.abs() < 4) ty.vx = 0;
      _playSecs += dt;
    }
    toasts.removeWhere((m) => t - m.born > toastMs);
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
    e.trackTitle = d is MediaData ? d.title : null;
  }, fireImmediately: true);
  // the music's beat (subscribed on the Music page): the cat dances to it there
  ref.listen(topicProvider('media.beat'), (_, n) {
    final d = n?.data;
    if (n == null || n.fromCache) return;
    e.beatData = d is MediaBeat ? d : null;
    e.beatGot = e.now();
  }, fireImmediately: true);
  e.skewMs = () => ref.read(agentProvider.notifier).clockSkewMs;
  ref.listen(agentProvider, (was, c) {
    e.online = c.live;
    // focus sessions finished while the laptop was away still pay
    if (c.live && !(was?.live ?? false)) ref.read(timerProvider.notifier).flushEarnQueue();
  }, fireImmediately: true);
  ref.onDispose(e.dispose);
  return e;
});
