// Renders every skin × page to PNG at the concepts' design size, with the shared
// fixtures as data. Opt-in (it writes files):
//
//   SCREENS=1 flutter test test/screens_test.dart
//   SCREENS=1 ONLY=glow flutter test test/screens_test.dart        # one skin
//   SCREENS=1 ONLY=glow PAGE=music flutter test test/screens_test.dart
//   NAV=bottom ...            # bottom nav bar instead of the rail (slate/expressive/blueprint)
//   TAPTEXT=Shop ...          # tap a text first (here: the Pet tab's Shop section)
//   FIXTURES=/some/dir ...    # other fixture JSONs, e.g. live agent data
//
// Output: build/screens/<skin>-<page>.png (2x).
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
import 'package:deskpanel/ui/screens/mouse_arrange_screen.dart';
import 'package:deskpanel/ui/icons.dart';
import 'package:deskpanel/ui/pages/kit.dart';
import 'package:deskpanel/ui/pet/pet_engine.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SampleWeather extends WeatherNotifier {
  @override
  WeatherData? build() => sampleWeather();
}

class NoDeviceCalendar extends DeviceCalendarNotifier {
  @override
  DeviceCalendarState build() => const DeviceCalendarState();
}

class FakeAgent extends AgentController {
  @override
  ConnState build() => const ConnState(LinkStatus.demo, agentName: 'Demo laptop');

  @override
  Future<ActionResult> request(String action,
      [Map<String, dynamic> params = const {},
      void Function(Map<String, dynamic>)? onProgress,
      Duration timeout = const Duration(seconds: 10)]) async {
    if (action == 'mouse.displays') {
      return const ActionResult(true, result: {
        'displays': [
          {'x': 0, 'y': 0, 'w': 2560, 'h': 1440, 'mm_w': 591.1, 'mm_h': 329.5, 'main': true, 'builtin': false},
        ],
      });
    }
    if (action == 'pet.game.start') return const ActionResult(true, result: {'round': 'shot', 'seconds': 30});
    if (action == 'zoho.ticket') {
      // TAPTEXT=<a ticket's title> with PAGE=zoho: the open ticket
      return const ActionResult(true, result: {
        'status_id': 's2', 'can_change': true,
        'statuses': [
          {'id': 's1', 'name': 'To do', 'kind': 'todo'},
          {'id': 's2', 'name': 'In progress', 'kind': 'progress'},
          {'id': 's3', 'name': 'QA Review', 'kind': 'progress'},
          {'id': 's4', 'name': 'Done', 'kind': 'done'},
        ],
        'description': 'Export orders to CSV.\n\nSteps to reproduce\n1. Sign in as an admin\n2. Open Orders and filter by '
            'last month\n3. Press Export\n\nExpected: a CSV with every order in the filter, one row per order line.\n'
            'Actual: the file stops at 500 rows and the totals column is empty.',
        'created_at': 1797000000000, 'created_by': 'Maya Chen', 'owners': ['rahul pt', 'Jonas Weber'],
        'priority': 'Medium', 'due': '2026-12-21', 'points': 3,
      });
    }
    if (action == 'pet.game.finish') {
      final score = ((params['score'] as num?) ?? 0).toInt();
      return ActionResult(true, result: {'coins': (score ~/ 2).clamp(0, 10), 'score': score, 'best': 18, 'new_best': false,
          'paid_round': true});
    }
    return const ActionResult(true);
  }
}

class FixtureStore extends TopicStore {
  FixtureStore(this.data);
  final Map<String, Json> data;
  @override
  Map<String, TopicEntry> build() => {
        for (final e in data.entries) e.key: TopicEntry(parseTopic(e.key, e.value), e.value, DateTime.now()),
      };
}

Map<String, Json> loadFixtures() {
  final dir = Directory(Platform.environment['FIXTURES'] ?? '../shared/fixtures');
  final meta = jsonDecode(File('${dir.path}/_meta.json').readAsStringSync()) as Json;
  final data = <String, Json>{
    for (final t in allTopics)
      if (File('${dir.path}/$t.json').existsSync()) t: jsonDecode(File('${dir.path}/$t.json').readAsStringSync()) as Json,
  };
  rebaseFixtures(data, meta['generated_at'] as int, DateTime.now());
  // Claude Code prompts waiting (the banner and the Approvals) only when asked for: ASK=1
  if (Platform.environment['ASK'] == null) data.remove('claude.ask');
  // ASK=question / ASK=permission: only that kind of card
  final askKind = Platform.environment['ASK'];
  if ((askKind == 'question' || askKind == 'permission') && data['claude.ask'] != null) {
    data['claude.ask']!['items'] = [
      for (final i in (data['claude.ask']!['items'] as List)) if ((i as Json)['kind'] == askKind) i,
    ];
  }
  return data;
}

Future<void> loadFonts() async {
  const fams = {
    'Inter': ['inter-400', 'inter-500', 'inter-600', 'inter-700'],
    'Fraunces': ['fraunces-300', 'fraunces-400', 'fraunces-500'],
    'Manrope': ['manrope-400', 'manrope-500', 'manrope-600', 'manrope-700'],
    'Barlow': ['barlow-400', 'barlow-500', 'barlow-600', 'barlow-700'],
    'Barlow Condensed': ['barlow-condensed-500', 'barlow-condensed-600'],
    'Bricolage Grotesque': ['bricolage-grotesque-var'],
    'Atkinson Hyperlegible': ['atkinson-hyperlegible-400', 'atkinson-hyperlegible-700'],
    'Archivo': ['archivo-var'],
    'B612': ['b612-400', 'b612-700'],
    'B612 Mono': ['b612-mono-400', 'b612-mono-700'],
    'Overpass': ['overpass-var'],
    'Overpass Mono': ['overpass-mono-var'],
    'JetBrains Mono': ['jetbrains-mono-400', 'jetbrains-mono-700'],
    'Oswald': ['oswald-var'],
    'Roboto Flex': ['roboto-flex-var'],
    'Shantell Sans': ['shantell-sans-var'],
    'Fredoka': ['fredoka-var'],
  };
  for (final f in fams.entries) {
    final l = FontLoader(f.key);
    for (final file in f.value) {
      l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/$file.ttf').readAsBytesSync())));
    }
    await l.load();
  }
}

void main() {
  final enabled = Platform.environment['SCREENS'] == '1';
  final only = Platform.environment['ONLY'];
  final onlyPage = Platform.environment['PAGE'];

  setUpAll(() async {
    if (enabled) await loadFonts();
  });

  // PAGE=arrange: the Settings → Phone position screen, per skin.
  for (final skin in SkinId.values) {
    if (only != null && only != skin.name) continue;
    testWidgets('${skin.name}-arrange', skip: !enabled || onlyPage != 'arrange', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings.v1': jsonEncode(AppSettings(skin: skin, shift: ShiftLevel.off, idleDimMin: 0, saverMin: 0).toJson()),
      });
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          agentProvider.overrideWith(FakeAgent.new),
          topicStoreProvider.overrideWith(() => FixtureStore(loadFixtures())),
          weatherProvider.overrideWith(SampleWeather.new),
          deviceCalendarProvider.overrideWith(NoDeviceCalendar.new),
        ],
        child: RepaintBoundary(key: key, child: const DeskPanelApp()),
      ));
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator).first).push(mouseArrangeRoute());
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 400));
      }
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final img = await boundary.toImage(pixelRatio: 2);
        return (await img.toByteData(format: ui.ImageByteFormat.png))!;
      });
      File('build/screens/${skin.name}-arrange.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
      await tester.pumpWidget(const SizedBox());
    });
  }

  final variants = <(PageId, int)>[
    for (final p in PageId.values) ...[(p, 0), if (p == PageId.system || p == PageId.github) (p, 1)],
  ];

  for (final skin in SkinId.values) {
    if (only != null && only != skin.name) continue;
    for (final (page, tab) in variants) {
      if (onlyPage != null && onlyPage != page.name) continue;
      final name = '${skin.name}-${page.name}${tab == 1 ? (page == PageId.system ? '-internet' : '-gitlab') : ''}';
      testWidgets(name, skip: !enabled, (tester) async {
        SharedPreferences.setMockInitialValues({
          'settings.v1': jsonEncode(AppSettings(skin: skin, shift: ShiftLevel.off, idleDimMin: 0, saverMin: 0, navStyle: Platform.environment['NAV'] == 'bottom' ? NavStyle.bottom : NavStyle.rail).toJson()),
          // GLASS=tinted: the Liquid theme's Tinted glass.
          if (Platform.environment['GLASS'] != null) 'liquid.glass': Platform.environment['GLASS']!,
        });
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        final data = loadFixtures();
        await tester.pumpWidget(ProviderScope(
          overrides: [
            prefsProvider.overrideWithValue(prefs),
            agentProvider.overrideWith(FakeAgent.new),
            topicStoreProvider.overrideWith(() => FixtureStore(data)),
            systemTabProvider.overrideWith(() => SystemTab(page == PageId.system ? tab : 0)),
            codeSourceProvider.overrideWith(() => CodeSource(page == PageId.github ? tab : 0)),
            weatherProvider.overrideWith(SampleWeather.new),
            deviceCalendarProvider.overrideWith(NoDeviceCalendar.new),
          ],
          child: RepaintBoundary(key: key, child: DeskPanelApp(initialPage: page)),
        ));
        // SVG icons decode asynchronously; let them land, then settle animations.
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.pump(const Duration(seconds: 2));
        // TAP=<icon name>: tap that icon first (e.g. TAP=speaker opens Liquid's volume bar).
        final tap = Platform.environment['TAP'];
        if (tap != null) {
          await tester.tap(find.byWidgetPredicate((w) => w is DpIcon && w.name == tap).first);
          await tester.pump(); // starts the animations
          for (var i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        // TAPTEXT=<text>: tap that text first (e.g. TAPTEXT=Shop opens the Pet tab's shop).
        final tapText = Platform.environment['TAPTEXT'];
        if (tapText != null) {
          for (final text in tapText.split(',')) {  // e.g. TAPTEXT=Shop,Toys
            await tester.tap(find.text(text).first);
            for (var i = 0; i < 6; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
          }
        }
        // LASER=play|result (with TAPTEXT='Laser chase'): a round with a few pounces scored, or its result.
        final laser = Platform.environment['LASER'];
        if (laser != null) {
          final e = ProviderScope.containerOf(tester.element(find.byType(DeskPanelHome))).read(petEngineProvider);
          final cards = e.cardRects.take(3).toList();
          for (final r in [...cards, cards[1]]) {
            e
              ..px = r.center.dx
              ..py = r.center.dy
              ..dir = 1
              ..x = r.center.dx - e.cw * .3
              ..y = r.center.dy + e.ch * .3;
            e.debugScorePounce();
          }
          e.pointer(Offset(cards[1].center.dx, cards[1].top - 20));
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          if (laser == 'result') {
            await e.finishRound();
            for (var i = 0; i < 4; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
          }
        }
        // DANCE=<beat> (with PAGE=music): the cat on its stage, dancing at that beat of a 120 BPM song.
        final dance = Platform.environment['DANCE'];
        if (dance != null) {
          final container = ProviderScope.containerOf(tester.element(find.byType(DeskPanelHome)));
          final e = container.read(petEngineProvider);
          final b = double.parse(dance);
          // no food out: a bowl would (rightly) stop the dance for dinner
          final pet = Map<String, dynamic>.from(container.read(topicStoreProvider)['pet']!.raw)..['bowl'] = null;
          container.read(topicStoreProvider.notifier).ingest('pet', pet);
          e
            ..bowl = null
            ..treats.clear();
          container.read(topicStoreProvider.notifier).ingest('media.beat', {
            'status': 'ok', 'live': true, 'bpm': 120.0, 'conf': .8, 'level': .9,
            'anchor_ms': DateTime.now().millisecondsSinceEpoch - (b * 500).round(),
          });
          // DANCEMOVE=<move>: dance just that move (air, disco, robot, bang, moon...)
          e.choreo.only = Platform.environment['DANCEMOVE'];
          // DANCEON=button|track|volume: dance on that Music page control (the biggest button: play)
          final on = Platform.environment['DANCEON'];
          final onStage = on == null
              ? null
              : e.plats.where((p) => p.stage == on).fold<Plat?>(
                  null, (a, p) => a == null || (p.right - p.left) > (a.right - a.left) ? p : a);
          final stage = onStage ?? e.plats.where((p) => p.bar).firstOrNull ?? e.floorP!;
          final sx = stage.marker != null
              ? stage.left + stage.marker!.clamp(0.0, 1.0) * (stage.right - stage.left)
              : (stage.x1 + stage.x2) / 2;
          e
            ..interrupt()
            ..plat = stage
            ..x = sx.clamp(stage.x1, stage.x2)
            ..y = stage.y
            ..cur = null
            ..steps = [PetStep('dance', x: sx.clamp(stage.x1, stage.x2), lock: true)];
          // long enough to hop up onto two legs for an upright move
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }

        }
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 2);
          return (await img.toByteData(format: ui.ImageByteFormat.png))!;
        });
        final out = File('build/screens/$name.png')..createSync(recursive: true);
        out.writeAsBytesSync(bytes!.buffer.asUint8List());
        // Unmount so periodic timers (clocks, tickers) are cancelled.
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
