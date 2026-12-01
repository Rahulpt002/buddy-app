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

class _Agent extends AgentController {
  @override
  ConnState build() => const ConnState(LinkStatus.demo, agentName: 'Demo laptop');
  @override
  Future<ActionResult> request(String action,
          [Map<String, dynamic> params = const {},
          void Function(Map<String, dynamic>)? onProgress,
          Duration timeout = const Duration(seconds: 10)]) async =>
      const ActionResult(true);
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
  test('the choreographer: 2- or 4-bar moves filling 6 bars, a 2-bar finale, never the same move twice', () {
    final ch = DanceChoreo(42);
    String? last;
    for (var p = 0; p < 200; p++) {
      final level = (p % 5) / 4, live = p % 3 != 0;
      final plan = ch.phrase(p, level: level, live: live, after: last);
      expect(plan.map((s) => s.bars).reduce((a, b) => a + b), DanceChoreo.phraseBars);
      expect(plan.last.bars, DanceChoreo.finaleBars);
      for (final seg in plan.take(plan.length - 1)) {
        expect(seg.bars, anyOf(2, 4));
      }
      for (var k = 0; k < plan.length; k++) {
        final before = k == 0 ? last : plan[k - 1].move;
        expect(plan[k].move, isNot(before), reason: 'phrase $p repeats ${plan[k].move} back to back');
      }
      if (!live) {
        expect(plan.every((s) => DanceChoreo.calm.contains(s.move)), isTrue, reason: 'calm moves only without the real beat');
      }
      last = plan.last.move;
    }
  });

  test('loud music picks the big moves, quiet music the small ones', () {
    int count(double level, Set<String> kind) {
      final ch = DanceChoreo(7);
      var n = 0;
      for (var p = 0; p < 400; p++) {
        n += ch.phrase(p, level: level, live: true).take(2).where((s) => kind.contains(s.move)).length;
      }
      return n;
    }

    expect(count(1, DanceChoreo.big), greaterThan(count(0, DanceChoreo.big) * 2));
    expect(count(0, DanceChoreo.small), greaterThan(count(1, DanceChoreo.small) * 2));
    // finales: jazz hands when it's loud, a spin when it isn't, a paw wave without the real beat
    expect(DanceChoreo(1).phrase(0, level: .9, live: true).last.move, anyOf('jazz', 'air'));
    expect(DanceChoreo(1).phrase(0, level: .2, live: true).last.move, anyOf('spin', 'air'));
    expect(DanceChoreo(1).phrase(0, level: .9, live: false).last.move, anyOf('paw', 'bounce'));
  });

  test('beats map onto the plan; each move has its look', () {
    final ch = DanceChoreo(3);
    final plan = ch.phrase(0, level: .6, live: true);
    final (m0, b0) = ch.at(0, level: .6, live: true);
    expect((m0, b0), (plan.first.move, 0));
    final (mEnd, _) = ch.at(31, level: .6, live: true);
    expect(mEnd, plan.last.move);
    final (_, bNext) = ch.at(32, level: .6, live: true);
    expect(bNext, 0, reason: 'a new phrase starts at beat 32');
    expect(DanceChoreo.look('air', 0), (CatPose.stand, 'dance up mv-air'));
    expect(DanceChoreo.look('bang', 3), (CatPose.stand, 'dance mv-bang'));
    expect(DanceChoreo.look('paw', 0), (CatPose.sit, 'dance paw'));
    expect(DanceChoreo.look('spin', 0), (CatPose.stand, 'dance spin'));
    expect(DanceChoreo.look('spin', 3), (CatPose.stand, 'dance'));
    for (final m in uprightMoves) {
      expect(DanceChoreo.look(m, 0).$2, contains('up'), reason: '$m is danced on two legs');
    }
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
    for (final move in [...DanceChoreo.moves, 'jazz']) {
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
