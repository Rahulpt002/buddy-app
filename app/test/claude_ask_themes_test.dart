// Claude Code waiting on you in the Mosaic, Cockpit, Blueprint and Terminal themes: each theme's
// banner shows on Home and opens the Claude page (where it hides), and the Approvals there send
// the same `claude.answer` payloads as Liquid's (Allow, Deny, an option tap).
// Helpers mirror claude_ask_test.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/app.dart';
import 'package:deskpanel/core/conn/controller.dart';
import 'package:deskpanel/core/data/demo.dart';
import 'package:deskpanel/core/data/device_calendar.dart';
import 'package:deskpanel/core/data/topics.dart';
import 'package:deskpanel/core/proto/models.dart';
import 'package:deskpanel/core/settings.dart';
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

const _dir = '../shared/fixtures';

Map<String, Json> _fixtures() {
  final data = <String, Json>{
    for (final t in allTopics)
      if (File('$_dir/$t.json').existsSync()) t: jsonDecode(File('$_dir/$t.json').readAsStringSync()) as Json,
  };
  rebaseFixtures(data, (jsonDecode(File('$_dir/_meta.json').readAsStringSync()) as Json)['generated_at'] as int,
      DateTime.now());
  return data;
}

Json _asks() {
  final now = DateTime.now().millisecondsSinceEpoch;
  return {
    'status': 'ok',
    'items': [
      {'id': 'p1', 'kind': 'permission', 'session': 's1', 'project': 'buddy app', 'tool': 'Bash',
        'title': 'Run a command', 'summary': 'flutter test', 'detail': 'Run the app tests',
        'created_at': now, 'expires_at': now + 110000},
      {'id': 'p2', 'kind': 'permission', 'session': 's1', 'project': 'buddy app', 'tool': 'Write',
        'summary': '/tmp/x.txt', 'created_at': now, 'expires_at': now + 110000},
      {'id': 'q1', 'kind': 'question', 'session': 's1', 'project': 'buddy app', 'tool': 'AskUserQuestion',
        'title': 'Claude has a question', 'created_at': now, 'expires_at': now + 110000,
        'questions': [
          {'question': 'Which layout?', 'header': 'Layout', 'multiSelect': false, 'options': [
            {'label': 'Grid', 'description': 'Tiles in rows'},
            {'label': 'List', 'description': 'One per line'},
          ]},
        ]},
    ],
  };
}

Future<_Agent> _app(WidgetTester tester, SkinId skin, {NavStyle nav = NavStyle.rail}) async {
  final data = _fixtures()..['claude.ask'] = _asks();
  SharedPreferences.setMockInitialValues({
    'settings.v1': jsonEncode(AppSettings(skin: skin, idleDimMin: 0, saverMin: 0, navStyle: nav).toJson()),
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
  await tester.pump(const Duration(milliseconds: 400));
  return agent;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _done(WidgetTester tester) async {
  for (var k = 0; k < 4; k++) {
    await tester.pump(const Duration(seconds: 1)); // let any toasts finish
  }
  await tester.pumpWidget(const SizedBox());
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await _settle(tester);
}

Iterable<Map<String, dynamic>> _answers(_Agent a) => a.sent.where((s) => s.$1 == 'claude.answer').map((s) => s.$2);

void main() {
  setUpAll(loadFonts);

  for (final (skin, nav) in [
    (SkinId.mosaic, NavStyle.rail),
    (SkinId.cockpit, NavStyle.rail),
    (SkinId.blueprint, NavStyle.rail),
    (SkinId.blueprint, NavStyle.bottom),
    (SkinId.terminal, NavStyle.rail),
  ]) {
    testWidgets('${skin.name} (${nav.name}): banner opens Claude; Allow, Deny and an option answer', (tester) async {
      final agent = await _app(tester, skin, nav: nav);
      final banner = find.byKey(const ValueKey('ask-banner'));
      expect(banner, findsOneWidget, reason: 'the banner shows on Home');
      await tester.tap(banner);
      await _settle(tester);
      expect(banner, findsNothing, reason: 'no banner on the Claude page');
      expect(find.textContaining('flutter test'), findsOneWidget);
      await _tapKey(tester, 'allow-p1');
      expect(_answers(agent), anyElement(equals({'id': 'p1', 'allow': true})));
      await _tapKey(tester, 'deny-p2');
      expect(_answers(agent), anyElement(equals({'id': 'p2', 'allow': false})));
      // one single-choice question: tapping the option is the answer
      await tester.ensureVisible(find.text('Grid'));
      await tester.pump();
      await tester.tap(find.text('Grid'));
      await _settle(tester);
      expect(_answers(agent).last, {
        'id': 'q1',
        'answers': {'Which layout?': ['Grid']},
      });
      await _done(tester);
    });
  }

  testWidgets('nothing waiting: no banner in any of the four themes', (tester) async {
    for (final skin in [SkinId.mosaic, SkinId.cockpit, SkinId.blueprint, SkinId.terminal]) {
      final data = _fixtures()..['claude.ask'] = {'status': 'ok', 'items': <Object>[]};
      SharedPreferences.setMockInitialValues({
        'settings.v1': jsonEncode(AppSettings(skin: skin, idleDimMin: 0, saverMin: 0).toJson()),
      });
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(skin),
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          agentProvider.overrideWith(_Agent.new),
          topicStoreProvider.overrideWith(() => _Store(data)),
          deviceCalendarProvider.overrideWith(_NoCal.new),
        ],
        child: const DeskPanelApp(),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('ask-banner')), findsNothing, reason: skin.name);
    }
    tester.view.reset();
    await _done(tester);
  });
}
