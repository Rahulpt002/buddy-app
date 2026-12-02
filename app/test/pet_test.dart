// The desk pet (Liquid): runs the behaviour engine for a simulated minute while petting,
// throwing and switching pages, and checks it never throws and always ends up on a ledge.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/app.dart';
import 'package:deskpanel/core/conn/controller.dart';
import 'package:deskpanel/core/data/demo.dart';
import 'package:deskpanel/core/data/device_calendar.dart';
import 'package:deskpanel/core/data/topics.dart';
import 'package:deskpanel/core/pages.dart';
import 'package:deskpanel/core/settings.dart';
import 'package:deskpanel/ui/icons.dart';
import 'package:deskpanel/ui/pages/kit.dart';
import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:deskpanel/ui/pet/pet_engine.dart';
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

void main() {
  setUpAll(loadFonts);

  testWidgets('the cat walks, gets petted, thrown, and survives page changes', (tester) async {
    const dir = '../shared/fixtures';
    final data = <String, Json>{
      for (final t in allTopics)
      if (File('$dir/$t.json').existsSync()) t: jsonDecode(File('$dir/$t.json').readAsStringSync()) as Json,
    };
    rebaseFixtures(data, (jsonDecode(File('$dir/_meta.json').readAsStringSync()) as Json)['generated_at'] as int,
        DateTime.now());
    data.remove('claude.ask'); // the cat's tests: no Claude prompts in the top bar
    data['pet']!['mood'] = 'playful';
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
    expect(e.plats.length, greaterThan(3)); // six Home cards, the tab bar and the floor

    // pet it a few times
    for (var i = 0; i < 3; i++) {
      final cat = find.bySemanticsLabel(RegExp('your cat'));
      if (cat.evaluate().isNotEmpty) await tester.tap(cat, warnIfMissed: false);
      await run(1.5);
    }
    // pick it up and throw it
    final cat = find.bySemanticsLabel(RegExp('your cat'));
    final g = await tester.startGesture(tester.getCenter(cat));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(40, -15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(e.held, isTrue);
    await g.up();
    await run(4);
    expect(e.held, isFalse);

    // change pages: it keeps going
    for (final p in [PageId.system, PageId.pet, PageId.music, PageId.home]) {
      await tester.tap(find.byWidgetPredicate((w) => w is DpIcon && w.name == p.icon).last, warnIfMissed: false);
      await run(6);
    }
    await run(30);
    expect(e.plat != null || e.inAir, isTrue, reason: 'on a ledge or mid-jump, not lost');
    expect(e.y, inInclusiveRange(0, e.H), reason: 'still on screen (y=${e.y})');
    expect(agent.sent.where((s) => s.$1 == 'pet.event' && s.$2['kind'] == 'stroke'), isNotEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the cat shows up when its state arrives after the app is on screen', (tester) async {
    const dir = '../shared/fixtures';
    final data = <String, Json>{
      for (final t in allTopics)
      if (File('$dir/$t.json').existsSync()) t: jsonDecode(File('$dir/$t.json').readAsStringSync()) as Json,
    };
    rebaseFixtures(data, (jsonDecode(File('$dir/_meta.json').readAsStringSync()) as Json)['generated_at'] as int,
        DateTime.now());
    data.remove('claude.ask'); // the cat's tests: no Claude prompts in the top bar
    // a calm cat: no mood change, gift or food to interrupt the climb below
    final pet = data.remove('pet')!
      ..['bowl'] = null
      ..['mood'] = 'content'
      ..['happy_until'] = 0
      ..['gift_ready'] = null
      ..['events'] = <Object>[];
    SharedPreferences.setMockInitialValues({
      'settings.v1': jsonEncode(const AppSettings(skin: SkinId.liquid, idleDimMin: 0, saverMin: 0).toJson()),
    });
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        agentProvider.overrideWith(_Agent.new),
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
    expect(e.started, isFalse);
    container.read(topicStoreProvider.notifier).ingest('pet', pet);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await run(1);
    expect(e.started, isTrue);
    expect(find.bySemanticsLabel(RegExp('your cat')), findsOneWidget, reason: 'the cat is drawn');

    // Climb a tall card from the floor while the ledges are re-measured every second: it
    // must reach the top, not drop off mid-climb.
    final tp = e.plats.where((p) => !p.floor && !p.bar && p.bottom - p.y > e.ch * 1.2).reduce((a, b) => a.y > b.y ? a : b);
    List<PetStep> climb;
    var tries = 0;
    do {
      e
        ..plat = e.floorP
        ..x = tp.left - e.cw
        ..y = e.floorP!.y
        ..cur = null
        ..steps = [];
      climb = e.route(tp, (tp.x1 + tp.x2) / 2);
    } while (!climb.any((s) => s.type == 'climb') && ++tries < 200);
    expect(climb.any((s) => s.type == 'climb'), isTrue);
    e.steps = [...climb, PetStep('pose', pose: CatPose.sit, dur: 30)];
    var climbed = false, fell = false, reached = false;
    for (var i = 0; i < 8 * 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (e.cur?.type == 'climb') {
        climbed = true;
        e.interrupt(); // a mood change, food or a tap mid-climb
      }
      if (climbed && !reached && e.cur?.type == 'fall') fell = true;
      if (climbed && e.plat != null && (e.plat!.y - tp.y).abs() < 1) reached = true;
    }
    expect(climbed, isTrue);
    expect(fell, isFalse, reason: 'fell off mid-climb');
    expect(reached, isTrue, reason: 'made it to the top of the card');
    await tester.pumpWidget(const SizedBox());
  });
}
