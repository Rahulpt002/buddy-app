// The cat dances on the Music page: the beat clock (the laptop's `media.beat`, or a steady groove
// without it), the moves each beat calls for, when it dances and when it stops, and painting
// every dance frame.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/core/conn/controller.dart';
import 'package:deskpanel/core/data/topics.dart';
import 'package:deskpanel/core/proto/models.dart';
import 'package:deskpanel/core/settings.dart';
import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:deskpanel/ui/pet/pet_engine.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _sent = <(String, Map<String, dynamic>)>[];

class _Agent extends AgentController {
  @override
  ConnState build() => const ConnState(LinkStatus.demo, agentName: 'Demo laptop');
  @override
  Future<ActionResult> request(String action,
      [Map<String, dynamic> params = const {},
      void Function(Map<String, dynamic>)? onProgress,
      Duration timeout = const Duration(seconds: 10)]) async {
    _sent.add((action, params));
    return const ActionResult(true);
  }
}

class _Store extends TopicStore {
  _Store(this.data);
  final Map<String, Json> data;
  @override
  Map<String, TopicEntry> build() => {
        for (final e in data.entries) e.key: TopicEntry(parseTopic(e.key, e.value), e.value, DateTime.now()),
      };
}

Json _calmPet() => (jsonDecode(File('../shared/fixtures/pet.json').readAsStringSync()) as Json)
  ..['bowl'] = null
  ..['treats'] = <Object>[]
  ..['mood'] = 'content'
  ..['happy_until'] = 0
  ..['gift_ready'] = null
  ..['events'] = <Object>[]
  ..['placements'] = <String, Object>{}
  ..['owned'] = <Object>[];

Json _beat({bool live = true}) => live
    ? {'status': 'ok', 'live': true, 'bpm': 120.0, 'anchor_ms': DateTime.now().millisecondsSinceEpoch, 'conf': .8, 'level': .6}
    : {'status': 'ok', 'live': false, 'conf': 0.0, 'level': 0.0};

Future<(PetEngine, ProviderContainer)> _engine({bool playing = true, Json? beat}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    prefsProvider.overrideWithValue(prefs),
    agentProvider.overrideWith(_Agent.new),
    topicStoreProvider.overrideWith(() => _Store({
          'pet': _calmPet(),
          'media': {'status': 'ok', 'playing': playing, 'title': 'Song', 'artist': 'Band'},
          'media.beat': ?beat,
        })),
  ]);
  final e = c.read(petEngineProvider)..page = 'music';
  await Future<void>.delayed(Duration.zero);
  // the Liquid Music page has no cards: its stage is the tab bar
  const bar = Rect.fromLTWH(170, 350, 560, 48);
  e.layout(const Size(915, 412), [(bar, false, true, false)]);
  e
    ..cur = null
    ..steps = [];
  return (e, c);
}

void main() {
  test('the bag: every move comes up once before any comes up again, never twice in a row', () {
    for (final seed in [1, 2, 3, 42, 99]) {
      final ch = DanceChoreo(seed);
      final all = DanceChoreo.moves.length;
      final drawn = [for (var k = 0; k < all * 12; k++) ch.draw(level: .4 + (k % 7) / 10, live: true)];
      for (var start = 0; start + all <= drawn.length; start += all) {
        expect(drawn.sublist(start, start + all).toSet().length, all,
            reason: 'seed $seed: bag ${start ~/ all} must hold every move once');
      }
      for (var k = 1; k < drawn.length; k++) {
        expect(drawn[k], isNot(drawn[k - 1]), reason: 'seed $seed: ${drawn[k]} twice in a row at $k');
      }
    }
  });

  test('loud and quiet music both reach every move; loudness only nudges a fitting move first', () {
    for (final level in [.5, .65, .8, .95]) {
      final ch = DanceChoreo(5);
      final seen = <String>{};
      for (var k = 0; k < DanceChoreo.moves.length; k++) {
        seen.add(ch.draw(level: level, live: true));
      }
      expect(seen, DanceChoreo.moves.toSet(), reason: 'level $level: one bag reaches every move');
    }
    // a fresh bag opens with a big move when it's loud, a small one when it's quiet
    expect(DanceChoreo.big, contains(DanceChoreo(8).draw(level: .9, live: true)));
    expect(DanceChoreo.small, contains(DanceChoreo(8).draw(level: .5, live: true)));
  });

  test('without the real beat it rotates through all the calm moves', () {
    final ch = DanceChoreo(11);
    final n = DanceChoreo.calm.length;
    final drawn = [for (var k = 0; k < n * 3; k++) ch.draw(level: .6, live: false)];
    expect(drawn.every(DanceChoreo.calm.contains), isTrue);
    expect(drawn.take(n).toSet(), DanceChoreo.calm);
  });

  test('phrases: 8 bars of mostly 2-bar moves; every 4th ends with a bow; beats map onto the plan', () {
    final ch = DanceChoreo(3);
    var twos = 0, segs = 0;
    for (var p = 1; p <= 200; p++) {
      final plan = ch.phrase(level: .7, live: true);
      expect(plan.map((s) => s.bars).reduce((a, b) => a + b), DanceChoreo.phraseBars);
      expect(plan.last.move == 'bow', p % 4 == 0, reason: 'phrase $p');
      for (final seg in plan.where((s) => s.move != 'bow')) {
        segs++;
        if (seg.bars == 2) twos++;
      }
    }
    expect(twos / segs, greaterThan(.6), reason: 'mostly 2 bars: the moves change often');
    final c2 = DanceChoreo(4);
    final (m0, b0) = c2.at(0, level: .6, live: true);
    expect(b0, 0);
    expect(c2.segmentStart(0), isTrue);
    expect(c2.at(1, level: .6, live: true).$1, m0);
    expect(c2.at(32, level: .6, live: true).$2, 0, reason: 'a new phrase starts at beat 32');
    // a new song cues a bow for a bar
    c2.cue(40);
    expect(c2.at(41, level: .6, live: true), ('bow', 1));
    expect(DanceChoreo.look('air', 0), (CatPose.stand, 'dance up mv-air'));
    expect(DanceChoreo.look('bang', 3), (CatPose.stand, 'dance mv-bang'));
    expect(DanceChoreo.look('breaking', 1), (CatPose.stand, 'dance mv-breaking'));
    expect(DanceChoreo.look('heli', 1), (CatPose.stand, 'dance mv-heli'));
    expect(DanceChoreo.look('paw', 0), (CatPose.sit, 'dance paw'));
    expect(DanceChoreo.look('spin', 0), (CatPose.stand, 'dance spin'));
    for (final m in uprightMoves) {
      expect(DanceChoreo.look(m, 0).$2, contains('up'), reason: '$m is danced on two legs');
    }
  });

  test('the dance beat keeps counting up while the laptop\'s beat numbers restart near 0', () async {
    final (e, c) = await _engine(beat: _beat());
    // 120 BPM; the laptop moves its anchor on to the latest beat twice a second
    var last = -1.0;
    final moves = <String>{};
    for (var ms = 0; ms < 60000; ms += 50) {
      final raw = (ms % 500) / 500; // the laptop's count: always within the first beat
      final b = e.danceBeatFrom(raw, 120, ms.toDouble());
      expect(b, greaterThanOrEqualTo(last - 1e-9));
      last = b;
      moves.add(e.choreo.at(b.floor(), level: .7, live: true).$1);
    }
    expect(last, closeTo(119.9, .2), reason: 'a minute at 120 BPM');
    expect(moves.length, greaterThanOrEqualTo(10), reason: 'a minute of dancing goes through lots of moves');
    c.dispose();
  });

  test('the beat clock: the laptop\'s beats when fresh and sure, else a steady groove', () async {
    final (e, c) = await _engine(beat: _beat());
    final b = e.beatData!;
    final wall = b.anchorMs! + 1250; // 120 BPM: 2.5 beats later
    e.skewMs = () => 0;
    expect(e.beatNow(wall), (2.5, true));
    e.skewMs = () => 500; // the laptop's clock is half a second ahead: one more beat
    expect(e.beatNow(wall).$1, closeTo(3.5, 1e-9));
    // stale (no update for a while): steady groove instead
    e.beatGot = e.now() - 5000;
    final (g, live) = e.beatNow(wall);
    expect(live, isFalse);
    final (g2, _) = e.beatNow(wall + 600); // 100 BPM: 600 ms is one beat
    expect(g2 - g, closeTo(1, 1e-9));
    c.dispose();
  });

  test('not live (playing on another device, no permission): grooves at 100 BPM', () async {
    final (e, c) = await _engine(beat: _beat(live: false));
    expect(e.beatNow().$2, isFalse);
    c.dispose();
  });

  test('it dances on the Music page while music plays, and stops when it pauses or you leave', () async {
    final (e, c) = await _engine(beat: _beat());
    expect(e.danceTime, isTrue);
    var danced = false;
    for (var i = 0; i < 20 * 15 && !danced; i++) {
      e.frame(.05);
      if (e.cur?.type == 'dance' && e.look.flags.contains('dance')) danced = true;
    }
    expect(danced, isTrue, reason: 'walked to its stage and started dancing');
    expect(e.danceBeat, isNotNull);
    expect(e.plat?.bar, isTrue, reason: 'no cards on the Music page: the tab bar is the stage');
    expect(e.danceAmp, greaterThan(.5), reason: 'real beats: bigger moves with the loudness');

    // petting keeps it dancing
    e.stroke();
    e.frame(.05);
    expect(e.cur?.type, 'dance');

    // the music pauses: it stops
    e.playing = false;
    e.frame(.05);
    expect(e.cur?.type, isNot('dance'));
    expect(e.danceBeat, isNull);
    expect(e.danceTime, isFalse);

    // playing again, but on another page: no dancing there
    e
      ..playing = true
      ..page = 'home';
    expect(e.danceTime, isFalse);
    c.dispose();
  });

  test('on the Music page it dances on the controls: buttons, the track bar (riding the playhead)', () async {
    final (e, c) = await _engine(beat: _beat());
    const bar = Rect.fromLTWH(170, 350, 560, 48);
    const prev = Rect.fromLTWH(420, 260, 60, 60), play = Rect.fromLTWH(498, 252, 76, 76),
        next = Rect.fromLTWH(592, 260, 60, 60), track = Rect.fromLTWH(330, 200, 560, 30);
    e.stageRects = [(prev, 'button', null), (play, 'button', null), (next, 'button', null), (track, 'track', .25)];
    e.layout(const Size(915, 412), [(bar, false, true, false)]);
    expect(e.plats.where((p) => p.stage == 'button'), hasLength(3));
    final tp = e.plats.singleWhere((p) => p.stage == 'track');
    expect(tp.y, closeTo(track.center.dy - 2, .01), reason: 'stands on the bar line');
    expect(e.choosePlat().stage, isNull, reason: 'everyday life keeps off the controls');
    // dancing: it goes to a control, not the tab bar
    final stages = <String>{};
    for (var k = 0; k < 40; k++) {
      e
        ..cur = null
        ..steps = []
        ..plat = e.plats.firstWhere((p) => p.bar)
        ..x = 400
        ..y = bar.top;
      e.dance();
      final target = e.steps.lastWhere((s) => s.type == 'dance');
      expect(target.x, isNotNull);
      final on = e.steps.where((s) => s.plat != null).lastOrNull?.plat;
      if (on != null) stages.add(on.stage ?? 'none');
    }
    expect(stages, containsAll(['button', 'track']));
    // on the track bar it rides the playhead
    e
      ..plat = tp
      ..x = tp.left + .25 * (tp.right - tp.left)
      ..y = tp.y
      ..cur = PetStep('dance', x: 400, lock: true)
      ..steps = [];
    e.choreo.only = 'bounce';
    e.stageRects = [(prev, 'button', null), (play, 'button', null), (next, 'button', null), (track, 'track', .6)];
    e.layout(const Size(915, 412), [(bar, false, true, false)]);
    for (var i = 0; i < 40 && e.cur?.type == 'dance'; i++) {
      e.frame(.05);
    }
    expect(e.x, closeTo(track.left + .6 * track.width, 8), reason: 'it moved along with the playhead');
    c.dispose();
  });

  test('on a button it sometimes slips: wobbles, falls, sees stars, no annoyance, and dances again', () async {
    final (e, c) = await _engine(beat: _beat());
    const bar = Rect.fromLTWH(170, 350, 560, 48), play = Rect.fromLTWH(498, 252, 76, 76);
    e.stageRects = [(play, 'button', null)];
    e.layout(const Size(915, 412), [(bar, false, true, false)]);
    final btn = e.plats.singleWhere((p) => p.stage == 'button');
    // a long dance on the button (beats come from the steady test clock below)
    e
      ..plat = btn
      ..x = (btn.x1 + btn.x2) / 2
      ..y = btn.y
      ..cur = PetStep('dance', x: (btn.x1 + btn.x2) / 2, lock: true)
      ..steps = [];
    _sent.clear();
    var slipLooks = 0, segments = 0, lastSeg = -1, landed = 0, dizzy = 0;
    for (var i = 0; i < 20 * 600; i++) {
      e.clockShiftMs += 50; // simulated time: 10 minutes of dancing
      // keep the laptop's beat fresh (it'd arrive twice a second)
      if (i % 10 == 0) e.beatGot = e.now();
      e.frame(.05);
      if (e.look.flags.contains('mv-slip')) slipLooks++;
      if (e.cur?.type == 'dance') {
        final n = e.danceBeat?.floor() ?? -1;
        if (n >= 0 && n != lastSeg && e.choreo.segmentStart(n)) {
          segments++;
          lastSeg = n;
        }
      }
      if (e.emotes.any((m) => m.kind == 'dizzy')) dizzy++;
      if (e.plat != null && e.cur?.type != 'fall' && e.plat!.stage == null && e.y > btn.y + 20) landed++;
    }
    final rate = e.slips / segments;
    expect(e.slips, greaterThan(0));
    expect(rate, inInclusiveRange(.05, .35), reason: '${e.slips} slips in $segments moves');
    expect(slipLooks, greaterThan(0), reason: 'it wobbled before falling');
    expect(dizzy, greaterThan(0), reason: 'stars after the fall');
    expect(landed, greaterThan(0), reason: 'it landed on a ledge below');
    expect(_sent.where((s) => s.$1 == 'pet.event' && s.$2['kind'] == 'landed'), isEmpty, reason: 'slips are comedy: no annoyance');
    c.dispose();
  });

  test('sleepy or sulking cats don\'t dance', () async {
    final (e, c) = await _engine(beat: _beat());
    e.mood = 'angry';
    expect(e.danceTime, isFalse);
    e
      ..mood = 'sleepy'
      ..asleep = false;
    expect(e.danceTime, isFalse);
    e
      ..mood = 'content'
      ..asleep = true;
    expect(e.danceTime, isFalse);
    e.asleep = false;
    expect(e.danceTime, isTrue);
    c.dispose();
  });

  test('every dance frame paints (all moves, phases, loudness, accessories)', () {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    const wears = [null, 'collar', 'bowtie', 'hat', 'bandana', 'scarf', 'crown', 'flowers', 'sunglasses', 'partyhat', 'hairbow', 'wizard', 'headphones'];
    for (final move in [...DanceChoreo.moves, 'bow', 'slip']) {
      for (var b = 0.0; b < 8; b += .17) {
        final (pose, flags) = DanceChoreo.look(move, b.floor());
        for (final groove in [0.0, .45, 1.0]) {
          for (final wear in wears) {
            for (final rise in [0.0, .5, 1.0]) {
              CatPainter(
                look: CatLook(pose: pose, expr: CatExpr.happy, flags: {...flags.split(' '), if (b > 4) 'wink'}, wear: wear),
                t: b / 2,
                since: (b % 4) / 2,
                beat: b,
                groove: groove,
                rise: rise,
                shadow: false,
              ).paint(canvas, const Size(78, 62));
            }
          }
        }
      }
    }
    rec.endRecording().dispose();
  });

  test('upright, its feet stay on the ledge (the hind legs reach down to the paw line)', () async {
    // the lowest painted row: on two legs as on four, the paws end on the ledge
    Future<int> lowest(CatLook look) async {
      final rec = ui.PictureRecorder();
      CatPainter(look: look, t: 0, beat: .5, groove: 1, rise: 1, shadow: false).paint(Canvas(rec), const Size(140, 110));
      final img = await rec.endRecording().toImage(140, 140);
      final px = (await img.toByteData())!;
      for (var y = 139; y >= 0; y--) {
        for (var x = 0; x < 140; x++) {
          if (px.getUint8((y * 140 + x) * 4 + 3) > 40) return y;
        }
      }
      return -1;
    }

    final four = await lowest(const CatLook(pose: CatPose.stand, flags: {'dance'}));
    for (final m in uprightMoves) {
      final two = await lowest(CatLook(pose: CatPose.stand, flags: {'dance', 'up', 'mv-$m'}));
      expect((two - four).abs(), lessThanOrEqualTo(6), reason: '$m: feet at $two, on four legs at $four');
    }
  });

  test('dancing: it hops up onto two legs for upright moves, back down for others; the moonwalk slides it backwards',
      () async {
    final (e, c) = await _engine(beat: _beat());
    var started = false;
    for (var i = 0; i < 20 * 15 && !started; i++) {
      e.frame(.05);
      started = e.cur?.type == 'dance';
    }
    expect(started, isTrue);
    e.choreo.only = 'air';
    for (var i = 0; i < 10; i++) {
      e.frame(.05);
    }
    expect(e.danceRise, 1.0, reason: 'up on two legs within half a second');
    expect(e.look.flags, containsAll(['dance', 'up', 'mv-air']));
    e.choreo.only = 'bang';
    for (var i = 0; i < 10; i++) {
      e.frame(.05);
    }
    expect(e.danceRise, 0.0, reason: 'back on four legs');
    expect(e.look.flags, isNot(contains('up')));
    expect(e.look.expr, CatExpr.open, reason: 'head banging with its mouth open');
    e.choreo.only = 'moon';
    final x0 = e.x, d0 = e.dir;
    for (var i = 0; i < 6; i++) {
      e.frame(.05);
    }
    expect((e.x - x0) * d0, lessThan(0), reason: 'slides the opposite way to where it faces');
    expect(e.look.flags, contains('mv-moon'));
    c.dispose();
  });
}
