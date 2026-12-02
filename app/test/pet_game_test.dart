// The desk pet game on the phone (Liquid): coin/level events are handled once per screen,
// furniture finds its card by reading order, and toys, furniture, gifts, the high five,
// accessories and placing all run through the layer without throwing.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/app.dart';
import 'package:deskpanel/core/conn/controller.dart';
import 'package:deskpanel/core/data/demo.dart';
import 'package:deskpanel/core/data/device_calendar.dart';
import 'package:deskpanel/core/data/topics.dart';
import 'package:deskpanel/core/pages.dart';
import 'package:deskpanel/core/proto/models.dart';
import 'package:deskpanel/core/settings.dart';
import 'package:deskpanel/ui/icons.dart';
import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:deskpanel/ui/pet/pet_engine.dart';
import 'package:deskpanel/ui/pet/pet_ledges.dart';
import 'package:deskpanel/ui/skins/liquid_pet.dart' show petQuestKind, petQuestProgress, petResetIn;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens_test.dart' show loadFonts;

class _Agent extends AgentController {
  final sent = <(String, Map<String, dynamic>)>[];
  @override
  ConnState build() => const ConnState(LinkStatus.demo, agentName: 'Demo laptop');
  @override
  Future<ActionResult> request(String action,
      [Map<String, dynamic> params = const {},
      void Function(Map<String, dynamic>)? onProgress,
      Duration timeout = const Duration(seconds: 10)]) async {
    sent.add((action, params));
    return const ActionResult(true);
  }
}

/// Answers laser chase like the laptop (short rounds so the test can let one run out).
class _LaserAgent extends _Agent {
  int roundSecs = 30;
  @override
  Future<ActionResult> request(String action,
      [Map<String, dynamic> params = const {},
      void Function(Map<String, dynamic>)? onProgress,
      Duration timeout = const Duration(seconds: 10)]) async {
    sent.add((action, params));
    if (action == 'pet.game.start') return ActionResult(true, result: {'round': 'r${sent.length}', 'seconds': roundSecs});
    if (action == 'pet.game.finish') {
      final score = (params['score'] as num).toInt();
      return ActionResult(true, result: {'coins': (score ~/ 2).clamp(0, 10), 'score': score, 'best': score > 5 ? score : 5,
          'new_best': score > 5, 'paid_round': true});
    }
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

class _NoCal extends DeviceCalendarNotifier {
  @override
  DeviceCalendarState build() => const DeviceCalendarState();
}

Map<String, Json> _fixtures() {
  const dir = '../shared/fixtures';
  final data = <String, Json>{
    for (final t in allTopics)
      if (File('$dir/$t.json').existsSync()) t: jsonDecode(File('$dir/$t.json').readAsStringSync()) as Json,
  };
  rebaseFixtures(data, (jsonDecode(File('$dir/_meta.json').readAsStringSync()) as Json)['generated_at'] as int,
      DateTime.now());
  data.remove('claude.ask'); // the cat's tests: no Claude prompts in the top bar
  return data;
}

Json _petJson() => jsonDecode(File('../shared/fixtures/pet.json').readAsStringSync()) as Json;

ProviderContainer _container(SharedPreferences prefs, Map<String, Json> data) => ProviderContainer(overrides: [
      prefsProvider.overrideWithValue(prefs),
      agentProvider.overrideWith(_Agent.new),
      topicStoreProvider.overrideWith(() => _Store(data)),
    ]);

void main() {
  setUpAll(loadFonts);

  test('cards are keyed by reading order (rows, then left to right)', () {
    final rects = [
      const Rect.fromLTWH(500, 10, 200, 100), // top row, middle
      const Rect.fromLTWH(10, 14, 400, 100), // top row, left (a few px lower: same row)
      const Rect.fromLTWH(10, 150, 300, 80), // second row
      const Rect.fromLTWH(720, 8, 150, 100), // top row, right
    ];
    expect(readingOrder(rects), [1, 0, 3, 2]);
  });

  test('coins and level-ups toast once per screen, remembered across restarts', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pet = _petJson();
    final top = (pet['events'] as List).map((e) => (e as Json)['id'] as int).reduce((a, b) => a > b ? a : b);
    var c = _container(prefs, {'pet': pet});
    c.listen(petEngineProvider, (_, _) {}); // watched, like the shell does
    var e = c.read(petEngineProvider);
    expect(e.toasts, isEmpty, reason: 'old news on first sight');
    expect(prefs.getInt('pet.seenEvent'), top);

    final next = Map<String, dynamic>.from(pet)
      ..['events'] = [
        ...(pet['events'] as List),
        {'id': top + 1, 'type': 'coins', 'coins': 10, 'text': 'Focus session', 'at': 0},
        {'id': top + 2, 'type': 'level', 'coins': 0, 'text': 'Bond level 6', 'at': 0, 'level': 6, 'unlock': 'highfive'},
      ];
    c.read(topicStoreProvider.notifier).ingest('pet', next);
    await Future<void>.delayed(Duration.zero); // listeners hear about it a microtask later
    expect(e.toasts.map((t) => t.text).toList(), ['Focus session', 'Bond level 6 · High five: tap its raised paw']);
    expect(e.toasts.first.coins, 10);
    expect(prefs.getInt('pet.seenEvent'), top + 2);

    c.read(topicStoreProvider.notifier).ingest('pet', next); // the same snapshot again
    await Future<void>.delayed(Duration.zero);
    expect(e.toasts.length, 2);

    c.dispose(); // the app restarts: nothing replays
    c = _container(prefs, {'pet': next});
    c.listen(petEngineProvider, (_, _) {});
    e = c.read(petEngineProvider);
    expect(e.toasts, isEmpty);
    c.dispose();
  });

  test('the cat never settles over a top-bar button', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pet = _petJson()
      ..['bowl'] = null
      ..['mood'] = 'content'
      ..['happy_until'] = 0
      ..['gift_ready'] = null
      ..['events'] = <Object>[]
      ..['placements'] = <String, Object>{};
    final c = _container(prefs, {'pet': pet});
    final e = c.read(petEngineProvider)..page = 'home';
    await Future<void>.delayed(Duration.zero);
    // one wide card under a button that covers its left two thirds
    const card = Rect.fromLTWH(14, 60, 470, 130), bar = Rect.fromLTWH(170, 340, 560, 48);
    e.avoid = [const Rect.fromLTWH(0, 10, 330, 40)];
    e.layout(const Size(915, 412), [(card, false, false, false), (bar, false, true, false)]);
    e
      ..plat = e.plats.first
      ..x = 100 // right under the button
      ..y = card.top
      ..cur = null
      ..steps = [PetStep('pose', pose: CatPose.sit, dur: 3)];
    var settled = false;
    for (var i = 0; i < 20 * 12; i++) {
      e.frame(.05);
      final cur = e.cur;
      if (cur != null && cur.type == 'pose' && e.plat == e.plats.first) {
        expect(e.blocks(e.x, e.y), isFalse, reason: 'sitting at x=${e.x} under the button');
        settled = true;
      }
    }
    expect(settled, isTrue);
    c.dispose();
  });

  test('furniture sits on its card; a drop maps back to card and x fraction', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pet = _petJson()
      ..['owned'] = ['bed', 'post']
      ..['placements'] = {
        'phone': [
          {'item': 'bed', 'page': 'home', 'card': 1, 'fx': .5},
          {'item': 'post', 'page': 'home', 'card': 2, 'fx': .25},
          {'item': 'post', 'page': 'music', 'card': 0, 'fx': .5}, // another page: not here
        ],
      };
    final c = _container(prefs, {'pet': pet});
    final e = c.read(petEngineProvider)..page = 'home';
    const a = Rect.fromLTWH(14, 60, 470, 130), b = Rect.fromLTWH(496, 60, 190, 130), d = Rect.fromLTWH(698, 60, 190, 130);
    const bar = Rect.fromLTWH(170, 340, 560, 48);
    // registry order is arbitrary: reading order decides the keys
    e.layout(const Size(915, 412), [(d, false, false, false), (bar, false, true, false), (a, false, false, false), (b, true, false, false)]);
    expect(e.cardRects, [a, b, d]);
    final bed = e.furniture.singleWhere((f) => f.item == 'bed');
    expect(bed.x, b.left + .5 * b.width);
    expect(bed.y, b.top);
    expect(bed.plat?.warm, isTrue, reason: 'it sits on that card’s ledge');
    final post = e.furniture.singleWhere((f) => f.item == 'post');
    expect(post.x, closeTo(d.left + .25 * d.width, .01));
    expect(e.plats.where((p) => p.furn == 'post'), isEmpty, reason: 'on a top-row card its top would be off the screen');
    // on a lower card the post's top is a ledge
    final low = Rect.fromLTWH(d.left, 220, d.width, 110);
    e.layout(const Size(915, 412), [(low, false, false, false), (bar, false, true, false), (a, false, false, false), (b, true, false, false)]);
    expect(e.plats.where((p) => p.furn == 'post'), hasLength(1), reason: 'the post’s top is a ledge');
    e.layout(const Size(915, 412), [(d, false, false, false), (bar, false, true, false), (a, false, false, false), (b, true, false, false)]);
    final drop = e.dropTarget(Offset(d.left + d.width * .75, d.top + 4))!;
    expect(drop.$1, 2);
    expect(drop.$2, closeTo(.75, .001));
    expect(e.dropTarget(const Offset(450, 395)), isNull, reason: 'over the tab bar, not a card');
    c.dispose();
  });

  testWidgets('toys, furniture, gifts, the high five, accessories and placing run on the layer', (tester) async {
    final data = _fixtures();
    data['pet']!
      ..['mood'] = 'playful'
      ..['owned'] = ['yarn', 'mouse', 'box', 'bed', 'post', 'perch', 'hat']
      ..['wearing'] = 'hat'
      ..['gift_ready'] = 'daily'
      ..['unlocked'] = ['blink', 'come', 'gift', 'music_nap', 'highfive', 'greet', 'follow', 'golden', 'best_friends']
      ..['placements'] = {
        'phone': [
          {'item': 'bed', 'page': 'home', 'card': 0, 'fx': .3},
          {'item': 'post', 'page': 'home', 'card': 1, 'fx': .5},
          {'item': 'perch', 'page': 'home', 'card': 4, 'fx': .5},
        ],
      };
    SharedPreferences.setMockInitialValues({
      'settings.v1': jsonEncode(const AppSettings(skin: SkinId.liquid, idleDimMin: 0, saverMin: 0).toJson()),
    });
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    late _Agent agent;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        agentProvider.overrideWith(() => agent = _Agent()),
        topicStoreProvider.overrideWith(() => _Store(data)),
        deviceCalendarProvider.overrideWith(_NoCal.new),
      ],
      child: const DeskPanelApp(),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(DeskPanelHome)));
    final e = container.read(petEngineProvider);
    Future<void> run(double seconds) async {
      for (var i = 0; i < seconds * 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await run(2);
    expect(e.started, isTrue);
    expect(e.furniture.map((f) => f.item).toSet(), {'bed', 'post', 'perch'});
    expect(e.look.wear, 'hat');

    for (final kind in ['yarn', 'mouse', 'box']) {
      e.interrupt();
      e.cur = null;
      e.playWith(kind);
      expect(e.toy?.kind, kind);
      var putAway = false;
      for (var i = 0; i < 20 * 20 && !putAway; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        putAway = e.toy?.kind != kind;
      }
      expect(putAway, isTrue, reason: '$kind put away');
    }
    // the gift: carried over, then taken
    e.interrupt();
    e.cur = null;
    e.bringGift();
    await run(6);
    expect(e.carrying, isTrue);
    expect(e.look.flags, contains('carry'));
    e.giftTaken();
    // the raised paw and a high five
    e.interrupt();
    e.cur = null;
    e.steps.add(PetStep('pose', pose: CatPose.sit, flags: 'paw', dur: 4));
    await run(.5);
    expect(e.pawUp, isTrue);
    e.highFive();
    await run(3);
    expect(agent.sent.where((s) => s.$1 == 'pet.highfive'), isNotEmpty);
    // a coin toast and a level-up
    final pet = Map<String, dynamic>.from(data['pet']!)
      ..['events'] = [
        ...(data['pet']!['events'] as List),
        {'id': 900, 'type': 'coins', 'coins': 15, 'text': '3D print finished', 'at': 0},
        {'id': 901, 'type': 'level', 'coins': 0, 'text': 'Bond level 10', 'at': 0, 'level': 10, 'unlock': 'best_friends'},
      ];
    container.read(topicStoreProvider.notifier).ingest('pet', pet);
    await run(1.5);
    expect(find.text('3D print finished'), findsOneWidget);
    // placing furniture: drag mode, a drop on a card
    e.startPlacing('perch', move: true);
    await tester.pump();
    expect(find.text('Drag the Window perch onto a widget'), findsOneWidget);
    final card = e.cardRects.first;
    final drag = await tester.startGesture(e.ghostAt! + const Offset(0, -6));
    await drag.moveTo(Offset(card.center.dx, card.top + 6));
    await drag.up();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('place-confirm')));
    await tester.pump();
    await run(.5);
    expect(agent.sent.where((s) => s.$1 == 'pet.place').last.$2, containsPair('card', 0));
    expect(e.placing, isNull);
    // everything else for a while, including switching pages
    for (final p in [PageId.pet, PageId.home]) {
      await tester.tap(find.byWidgetPredicate((w) => w is DpIcon && w.name == p.icon).last, warnIfMissed: false);
      await run(8);
    }
    expect(tester.takeException(), isNull);
    expect(e.y, inInclusiveRange(0, e.H));
    await tester.pumpWidget(const SizedBox());
  });

  Future<(PetEngine, _LaserAgent, ProviderContainer)> laserSetup(WidgetTester tester, void Function(Json pet) tweak) async {
    final data = _fixtures();
    data['pet']!
      ..['mood'] = 'content'
      ..['happy_until'] = 0
      ..['gift_ready'] = null
      ..['events'] = <Object>[]
      ..['bowl'] = null
      ..['treats'] = <Object>[]
      ..['owned'] = <String>[]
      ..['placements'] = <String, Object>{}
      ..['laser'] = {'best': 5, 'paid_today': 1, 'paid_max': 3, 'can_start': true, 'why': null};
    tweak(data['pet']!);
    SharedPreferences.setMockInitialValues({
      'settings.v1': jsonEncode(const AppSettings(skin: SkinId.liquid, idleDimMin: 0, saverMin: 0).toJson()),
    });
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    late _LaserAgent agent;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        agentProvider.overrideWith(() => agent = _LaserAgent()),
        topicStoreProvider.overrideWith(() => _Store(data)),
        deviceCalendarProvider.overrideWith(_NoCal.new),
      ],
      child: const DeskPanelApp(),
    ));
    final c = ProviderScope.containerOf(tester.element(find.byType(DeskPanelHome)));
    final e = c.read(petEngineProvider);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // to the Pet tab
    await tester.tap(find.byWidgetPredicate((w) => w is DpIcon && w.name == PageId.pet.icon).last, warnIfMissed: false);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    return (e, agent, c);
  }

  testWidgets('laser chase: pounces score, three widgets make a combo, Stop finishes and shows the result', (tester) async {
    final (e, agent, _) = await laserSetup(tester, (_) {});
    Future<void> run(double seconds) async {
      for (var i = 0; i < seconds * 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    expect(find.text('Laser best 5 · 1/3 paid today'), findsOneWidget);
    await tester.tap(find.text('Laser chase'));
    await run(.2);
    expect(e.round, isNotNull);
    expect(agent.sent.where((s) => s.$1 == 'pet.game.start').single.$2, {'game': 'laser'});
    expect(find.text('Stop'), findsNWidgets(2)); // the bar's and the Pet tab's
    expect(find.text(' pts'), findsOneWidget);

    // a real pounce: hold the dot just in reach on the cat's ledge
    for (var i = 0; i < 60 && (e.plat == null || e.inAir); i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final p = e.plat!;
    final side = e.x + e.cw * .8 <= p.x2 ? 1 : -1;
    e.pointer(Offset(e.x + side * e.cw * .8, p.y - e.ch * .3));
    e
      ..interrupt() // drop the walk queued for earlier touches: chase from here
      ..chase(20, true);
    final sc0 = e.round!.score;
    for (var i = 0; i < 80 && sc0.hits + sc0.misses == 0; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(sc0.hits + sc0.misses, greaterThan(0), reason: 'the cat pounced at the dot in reach');
    final s0 = e.round!.score.score;

    // touches move the dot and don't reach the page underneath (the tab bar's Home icon)
    final home = tester.getCenter(find.byWidgetPredicate((w) => w is DpIcon && w.name == PageId.home.icon).last);
    await tester.tapAt(home);
    await run(.3);
    expect(e.px, closeTo(home.dx, 12)); // layer coordinates
    expect(find.text('Care and play'), findsOneWidget, reason: 'still on the Pet tab');


    // three different widgets in a row: combo, then each hit doubles; a miss ends it
    final cards = e.cardRects.take(3).toList();
    void pounceOn(Rect r, {bool miss = false}) {
      final dot = r.center;
      e
        ..px = dot.dx
        ..py = dot.dy
        ..dir = 1
        ..x = dot.dx - e.cw * .3 + (miss ? e.cw * 3 : 0)
        ..y = dot.dy + e.ch * .3;
      e.debugScorePounce();
    }

    final sc = e.round!.score;
    if (sc.hits > 0) pounceOn(cards[0], miss: true); // start the run fresh
    for (final r in cards) {
      pounceOn(r);
    }
    expect(sc.combo, isTrue);
    pounceOn(cards[1]);
    expect(sc.score, s0 + 3 + 2);
    await run(.1);
    expect(find.text('Combo ×2'), findsOneWidget);
    // the dot jumped to another widget while the cat was in the air: not a hit, not a miss
    final before = (sc.hits, sc.misses, sc.score);
    e
      ..px = cards[0].center.dx
      ..py = cards[0].center.dy
      ..x = cards[0].center.dx - e.cw * 3;
    e.debugScorePounce(aimedAt: e.debugHitLedge(cards[2].center));
    expect((sc.hits, sc.misses, sc.score), before);
    expect(sc.combo, isTrue);
    pounceOn(cards[2], miss: true);
    expect(sc.combo, isFalse);
    final score = sc.score;

    await tester.tap(find.text('Stop').last); // the bar's (above the absorbing layer)
    await run(.3);
    expect(e.round, isNull);
    expect(agent.sent.where((s) => s.$1 == 'pet.game.finish').single.$2, {'game': 'laser', 'round': 'r1', 'score': score});
    expect(find.text('+${(score ~/ 2).clamp(0, 10)} coins'), findsOneWidget);
    expect(find.text(score > 5 ? 'New best!' : 'Best 5'), findsOneWidget);
    await tester.tap(find.text('+${(score ~/ 2).clamp(0, 10)} coins'));
    await run(.2);
    expect(e.result, isNull, reason: 'tap closes the result');
    expect(e.round, isNull);

    // a second round runs out by itself
    agent.roundSecs = 3;
    await tester.tap(find.text('Laser chase'));
    await run(.2);
    expect(e.round, isNotNull);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 3200)));
    await run(.3);
    expect(e.round, isNull);
    expect(agent.sent.where((s) => s.$1 == 'pet.game.finish'), hasLength(2));
    expect(e.result, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5)); // toast timers
  });

  testWidgets('laser chase says why it can’t start', (tester) async {
    final (_, agent, c) = await laserSetup(tester, (p) => p
      ..['energy'] = 12.0
      ..['laser'] = {'best': 0, 'paid_today': 0, 'paid_max': 3, 'can_start': false, 'why': 'tired'});
    expect(find.text('Too tired (12%)'), findsOneWidget);
    await tester.tap(find.text('Too tired (12%)'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.where((s) => s.$1 == 'pet.game.start'), isEmpty);
    for (final (why, text) in [('asleep', 'Mochi is asleep'), ('sulking', 'Mochi is sulking')]) {
      final j = Map<String, dynamic>.from(jsonDecode(jsonEncode(c.read(topicStoreProvider)['pet']!.raw)) as Map)
        ..['laser'] = {'best': 0, 'paid_today': 0, 'paid_max': 3, 'can_start': false, 'why': why};
      c.read(topicStoreProvider.notifier).ingest('pet', j);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(text), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5)); // toast timers
  });

  test('quest helpers: kind from id, m:ss for play goals, time to the reset', () {
    expect(petQuestKind('pet10'), 'pet');
    expect(petQuestKind('play180'), 'play');
    expect(petQuestProgress('pet', 2, 5), '2/5');
    expect(petQuestProgress('pet', 9, 5), '5/5');
    expect(petQuestProgress('play', 40, 60), '0:40 / 1:00');
    expect(petQuestProgress('play', 75, 180), '1:15 / 3:00');
    final now = DateTime(2026, 12, 1, 17, 48);
    expect(petResetIn(DateTime(2026, 12, 2).millisecondsSinceEpoch, now), '6h 12m');
    expect(petResetIn(now.add(const Duration(minutes: 9, seconds: 10)).millisecondsSinceEpoch, now), '10m');
    expect(petResetIn(now.millisecondsSinceEpoch - 1000, now), isNull); // shown as "New quests soon"
  });

  testWidgets('Quests section: today’s quests with progress and coins, the bonus, the reset time and the streak',
      (tester) async {
    final resets = DateTime.now().add(const Duration(hours: 6, minutes: 12, seconds: 30)).millisecondsSinceEpoch;
    final (e, _, _) = await laserSetup(tester, (p) => p
      ..['quests'] = {
        'day': '2026-12-01',
        'items': [
          {'id': 'pet5', 'text': 'Pet Mochi 5 times', 'goal': 5, 'progress': 2, 'done': false},
          {'id': 'play60', 'text': 'Play for a minute', 'goal': 60, 'progress': 40, 'done': false},
          {'id': 'feed2', 'text': 'Feed Mochi twice', 'goal': 2, 'progress': 2, 'done': true},
        ],
        'bonus_done': false,
        'resets_at': resets,
      }
      ..['streak'] = {'days': 3, 'today_fed': true, 'today_played': false, 'next': {'days': 7, 'coins': 30}});
    await tester.tap(find.text('Quests'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Today’s quests'), findsOneWidget);
    expect(find.text('Pet Mochi 5 times'), findsOneWidget);
    expect(find.text('2/5'), findsOneWidget);
    expect(find.text('0:40 / 1:00'), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.text('+10'), findsNWidgets(3));
    expect(find.text('Finish all three'), findsOneWidget);
    expect(find.text('+15'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^New quests in 6h 1[23]m$')), findsOneWidget); // rounded up
    expect(find.text('Care streak'), findsOneWidget);
    expect(find.text('Day 7'), findsOneWidget);
    expect(find.text('+30'), findsOneWidget);
    expect(find.text('4 to go'), findsOneWidget);
    expect(find.text('Fed'), findsOneWidget);
    expect(find.text('Played'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(e.started, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5)); // toast timers
  });

  test('furniture and toys follow their catalog use: nap, climb, sit, hide', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pet = _petJson()
      ..['owned'] = ['tree', 'hammock', 'aquarium', 'tunnel']
      ..['placements'] = {
        'phone': [
          {'item': 'tree', 'page': 'home', 'card': 1, 'fx': .5},
          {'item': 'hammock', 'page': 'home', 'card': 0, 'fx': .5},
          {'item': 'aquarium', 'page': 'home', 'card': 1, 'fx': .1},
        ],
      };
    final c = _container(prefs, {'pet': pet});
    final e = c.read(petEngineProvider)..page = 'home';
    await Future<void>.delayed(Duration.zero);
    const top = Rect.fromLTWH(14, 60, 470, 130), low = Rect.fromLTWH(14, 230, 470, 110), bar = Rect.fromLTWH(170, 350, 560, 48);
    e.layout(const Size(915, 412), [(top, false, false, false), (low, false, false, false), (bar, false, true, false)]);
    expect({for (final f in e.furniture) f.item: f.use}, {'tree': 'climb', 'hammock': 'nap', 'aquarium': 'sit'});
    final treeTop = e.plats.where((p) => p.furn == 'tree').single;
    expect(treeTop.y, closeTo(low.top - propSeats['tree']! * e.u, .01), reason: 'the cat tree’s top is a ledge');
    // the tunnel is a hiding toy
    e
      ..plat = e.plats.firstWhere((p) => p.card == 1)
      ..x = 200
      ..y = low.top
      ..cur = null
      ..steps = [];
    e.playWith('tunnel');
    expect(e.toy?.use, 'hide');
    for (var i = 0; i < 20 * 4 && !e.inBox; i++) {
      e.frame(.05);
    }
    expect(e.inBox, isTrue, reason: 'it ran into the tunnel');
    expect(e.lift, closeTo(propSeats['tunnel']! * e.u, .01));
    c.dispose();
  });

  testWidgets('placing: drag onto the middle of a widget; lifting places nothing, ✓ places it there', (tester) async {
    final (e, agent) = await _app(tester, owned: ['bed']);
    e.startPlacing('bed');
    await tester.pump();
    expect(find.text('Done'), findsNothing);
    final i = e.cardRects.length - 1, card = e.cardRects[i];
    // users drag onto the middle or lower part of a widget, not its top edge
    final g = await tester.startGesture(e.ghostAt! + const Offset(0, -6));
    await g.moveTo(card.center + Offset(0, card.height * .3));
    await tester.pump();
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent.where((s) => s.$1 == 'pet.place'), isEmpty, reason: 'lifting the finger never places it');
    expect(e.placing, 'bed');
    expect(e.ghostTarget?.$1, i, reason: 'it sits on that widget, waiting for ✓');
    expect(e.ghostAt!.dy, card.top, reason: 'snapped to the top edge');
    // the ✓ travels with the item: it's right of it
    expect(tester.getCenter(find.byKey(const ValueKey('place-confirm'))).dx, greaterThan(e.ghostAt!.dx));
    expect(tester.getCenter(find.byKey(const ValueKey('place-cancel'))).dx, lessThan(e.ghostAt!.dx));
    await tester.tap(find.byKey(const ValueKey('place-confirm')));
    await tester.pump(const Duration(milliseconds: 300));
    final places = agent.sent.where((s) => s.$1 == 'pet.place').toList();
    expect(places, hasLength(1));
    expect(places.single.$2['card'], i);
    expect(e.placing, isNull);
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(seconds: 1)); // let the toasts finish
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('placing: ✓ off every widget places nothing; ✗ cancels', (tester) async {
    final (e, agent) = await _app(tester, owned: ['cushion']);
    e.startPlacing('cushion');
    await tester.pump();
    final g = await tester.startGesture(e.ghostAt! + const Offset(0, -6));
    await g.moveTo(const Offset(6, 200)); // the gutter left of every widget
    await g.up();
    await tester.pump();
    expect(e.ghostTarget, isNull);
    await tester.tap(find.byKey(const ValueKey('place-confirm')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent.where((s) => s.$1 == 'pet.place'), isEmpty);
    expect(e.placing, 'cushion', reason: 'still placing: it said where to drag it');
    await tester.tap(find.byKey(const ValueKey('place-cancel')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(e.placing, isNull);
    expect(agent.sent.where((s) => s.$1 == 'pet.place'), isEmpty);
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(seconds: 1)); // let the toasts finish
    }
    await tester.pumpWidget(const SizedBox());
  });
  _musicPageTests();
}

void _musicPageTests() {
  testWidgets('the Music page\'s controls are stages: three buttons, the speaker and the track bar', (tester) async {
    final (e, agent) = await _app(tester);
    await tester.tap(find.byWidgetPredicate((w) => w is DpIcon && w.name == PageId.music.icon).last, warnIfMissed: false);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(e.page, 'music');
    final kinds = [for (final s in e.stageRects) s.$2]..sort();
    expect(kinds, ['button', 'button', 'button', 'button', 'track'], reason: 'prev, play, next, the speaker; the seek bar');
    final track = e.stageRects.firstWhere((s) => s.$2 == 'track');
    expect(track.$3, inInclusiveRange(0.0, 1.0), reason: 'the playhead');
    expect(e.plats.where((p) => p.stage != null), isNotEmpty, reason: 'they became ledges');
    // the play button still takes a tap with the cat standing on it
    final play = e.plats.where((p) => p.stage == 'button').reduce((a, b) => (b.right - b.left) > (a.right - a.left) ? b : a);
    e
      ..plat = play
      ..x = (play.x1 + play.x2) / 2
      ..y = play.y
      ..cur = PetStep('pose', pose: CatPose.sit, dur: 30, lock: true)
      ..steps = [];
    await tester.pump(const Duration(milliseconds: 50));
    agent.sent.clear();
    await tester.tapAt(Offset((play.left + play.right) / 2, play.y + (play.bottom - play.y) * .6));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.where((s) => s.$1 == 'media.play_pause'), hasLength(1), reason: 'the button under its feet still works');
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpWidget(const SizedBox());
  });
}

/// The app on the Liquid Home page with [owned] items and nothing placed.
Future<(PetEngine, _Agent)> _app(WidgetTester tester, {List<String> owned = const []}) async {
  final data = _fixtures();
  data['pet']!
    ..['mood'] = 'content'
    ..['happy_until'] = 0
    ..['gift_ready'] = null
    ..['bowl'] = null
    ..['owned'] = owned
    ..['placements'] = <String, Object>{};
  SharedPreferences.setMockInitialValues({
    'settings.v1': jsonEncode(const AppSettings(skin: SkinId.liquid, idleDimMin: 0, saverMin: 0).toJson()),
  });
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  late _Agent agent;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      agentProvider.overrideWith(() => agent = _Agent()),
      topicStoreProvider.overrideWith(() => _Store(data)),
      deviceCalendarProvider.overrideWith(_NoCal.new),
    ],
    child: const DeskPanelApp(),
  ));
  final container = ProviderScope.containerOf(tester.element(find.byType(DeskPanelHome)));
  final e = container.read(petEngineProvider);
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return (e, agent);
}
