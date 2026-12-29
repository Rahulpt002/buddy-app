// The Liquid theme's House page: every state it can be in fits its cards and says the right thing.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/app.dart';
import 'package:deskpanel/core/conn/controller.dart';
import 'package:deskpanel/core/data/demo.dart';
import 'package:deskpanel/core/data/topics.dart';
import 'package:deskpanel/core/pages.dart';
import 'package:deskpanel/core/proto/models.dart';
import 'package:deskpanel/core/settings.dart';
import 'package:deskpanel/ui/skins/liquid_house.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens_test.dart' show FakeAgent, FixtureStore, SampleWeather, loadFonts;
import 'package:deskpanel/ui/pages/kit.dart' show weatherProvider;

Json fixture() {
  Json read(String n) => jsonDecode(File('../shared/fixtures/$n.json').readAsStringSync()) as Json;
  final all = {'house': read('house')};
  rebaseFixtures(all, read('_meta')['generated_at'] as int, DateTime.now());
  return all['house']!;
}

int ago(int minutes) => DateTime.now().subtract(Duration(minutes: minutes)).millisecondsSinceEpoch;

Json powerCut() => fixture()
  ..['mains'] = false
  ..['cut_since'] = ago(50)
  ..['pack'] = {'pct': 74, 'volts': 11.7, 'state': 'battery', 'eta_min': 190}
  ..['bulb'] = {'pct': 58, 'volts': 3.84, 'state': 'battery', 'eta_min': 240};

Json homeOffline() {
  final d = powerCut()
    ..['power_online'] = false
    ..['power_at'] = ago(42)
    ..['pack'] = {'pct': 3, 'volts': 10.6, 'state': 'battery', 'eta_min': null};
  (d['nodes'] as List)[0]
    ..['online'] = false
    ..['last_seen'] = ago(42);
  return d;
}

/// Long names, big numbers and nothing known: the text that would overflow first.
Json extremes() {
  final d = powerCut()..['bulb'] = {'pct': null, 'volts': null, 'state': null, 'eta_min': null};
  final n = (d['nodes'] as List).cast<Json>();
  n[0]
    ..['name'] = 'Homeflix in the living room upstairs'
    ..['storage_total'] = 2000000000000
    ..['storage_free'] = 5000000000
    ..['down_bps'] = 112.4 * 1048576
    ..['up_bps'] = 101.9 * 1048576
    ..['net_of'] = 'downloads'
    ..['temp_c'] = 47.0
    ..['jellyfin'] = false
    ..['downloads'] = [
      for (var i = 0; i < 6; i++)
        {'name': 'A very long film name that never ends, part $i', 'state': i < 2 ? 'downloading' : 'paused', 'pct': 99.96,
          'size': 80000000000, 'left': 1000000, 'down_bps': 112.4 * 1048576, 'eta_s': 86000},
    ];
  n[1]
    ..['online'] = false
    ..['problem'] = "The panel key doesn't match";
  return d;
}

Json empty() => {'status': 'ok', 'nodes': <Json>[]};

void main() {
  setUpAll(loadFonts);

  Future<void> show(WidgetTester t, Json house, {ui.Size size = const ui.Size(1024, 461)}) async {
    SharedPreferences.setMockInitialValues({
      'settings.v1':
          jsonEncode(const AppSettings(skin: SkinId.liquid, shift: ShiftLevel.off, idleDimMin: 0, saverMin: 0).toJson()),
    });
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        agentProvider.overrideWith(FakeAgent.new),
        topicStoreProvider.overrideWith(() => FixtureStore({'house': house})),
        weatherProvider.overrideWith(SampleWeather.new),
      ],
      child: const DeskPanelApp(initialPage: PageId.house),
    ));
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> close(WidgetTester t) => t.pumpWidget(const SizedBox());

  testWidgets('everything running', (t) async {
    await show(t, fixture());
    for (final s in ['Everything is running', 'Mains power is on', '1 h 40 min', 'Big Buck Bunny', '338 GB free of 460 GB',
        '1 now, 2 waiting']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    expect(find.textContaining('Homeflix Office', findRichText: true), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('power cut', (t) async {
    await show(t, powerCut());
    expect(find.text('Power is out at home'), findsOneWidget);
    expect(find.textContaining('Power cut since'), findsOneWidget);
    expect(find.text('3 h 10 min'), findsOneWidget);
    expect(find.text('On battery'), findsNWidgets(2));
    await close(t);
  });

  testWidgets('home offline: last known values, nothing shown as live', (t) async {
    await show(t, homeOffline());
    expect(find.text('Home is offline'), findsOneWidget);
    expect(find.text('Power was out when last seen'), findsOneWidget);
    expect(find.text('Was 85%'), findsOneWidget);
    expect(find.text('No answer'), findsNWidgets(3));
    expect(find.text('Charging'), findsNothing);
    expect(find.text('Nothing is downloading'), findsNothing); // the Fold's downloads are unknown
    expect(find.textContaining('Nothing is downloading on Homeflix Office'), findsOneWidget);
    await close(t);
  });

  for (final (name, data) in [('extremes', extremes), ('empty', empty), ('cut', powerCut), ('offline', homeOffline)]) {
    for (final size in const [ui.Size(1024, 461), ui.Size(915, 412), ui.Size(800, 360), ui.Size(1280, 800)]) {
      testWidgets('$name fits at ${size.width.round()}x${size.height.round()}', (t) async {
        await show(t, data(), size: size);
        expect(t.takeException(), isNull);
        await close(t);
      });
    }
  }

  testWidgets('swiping up on the Homeflix card brings the next phone, down brings the first back', (t) async {
    await show(t, fixture());
    expect(find.text('338 GB free of 460 GB'), findsOneWidget);
    expect(find.text('90 GB free of 228 GB'), findsNothing);
    await t.fling(find.text('Storage'), const Offset(0, -200), 900);
    await t.pump(const Duration(milliseconds: 16));
    expect(t.takeException(), isNull); // both cards are on screen half way
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('90 GB free of 228 GB'), findsOneWidget);
    expect(find.text('338 GB free of 460 GB'), findsNothing);
    expect(find.text('338 GB'), findsOneWidget); // the first phone moved to the small card
    await t.fling(find.text('Storage'), const Offset(0, 200), 900);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('338 GB free of 460 GB'), findsOneWidget);
    // Tapping the small card does the same.
    await t.tap(find.text('90 GB'));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('90 GB free of 228 GB'), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('one phone only: nothing to swipe to', (t) async {
    await show(t, fixture()..update('nodes', (n) => [(n as List).first]));
    await t.fling(find.text('Storage'), const Offset(0, -200), 900);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('338 GB free of 460 GB'), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  test('headlines', () {
    expect(houseHeadline(null), 'Power and Homeflix');
    expect(houseHeadline(HouseData(fixture())), 'Everything is running');
    expect(houseHeadline(HouseData(homeOffline())), 'Home is offline');
    expect(houseHeadline(HouseData(fixture()..['power_online'] = false)), 'The battery monitor is offline');
  });

  test('sizes and times', () {
    expect(houseGb(338e9), '338 GB');
    expect(houseGb(2.8e9), '2.8 GB');
    expect(houseGb(40e6), '40 MB');
    expect(houseMins(59), '59 min');
    expect(houseMins(120), '2 h');
  });

  test('House is Liquid only, and lands after Hotspot for people who had the app before', () {
    for (final s in SkinId.values) {
      expect(AppSettings.skinHasPage(s, PageId.house), s == SkinId.liquid, reason: s.name);
    }
    final old = AppSettings.fromJson({'pages': ['home', 'hotspot', 'timer'], 'skin': 'liquid'});
    expect(old.pages.sublist(0, 4), [PageId.home, PageId.hotspot, PageId.house, PageId.timer]);
    expect(old.pages.toSet().length, PageId.values.length);
  });
}
