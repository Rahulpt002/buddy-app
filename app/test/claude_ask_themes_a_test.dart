// Claude Code approvals in Slate, Glow, Panel and Ink: the banner in each theme's chrome opens
// the Claude page, whose Approvals send the same `claude.answer` payloads as Liquid's.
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

Future<_Agent> _app(WidgetTester tester, SkinId skin) async {
  final data = _fixtures()..['claude.ask'] = _asks();
  SharedPreferences.setMockInitialValues({
    'settings.v1': jsonEncode(AppSettings(skin: skin, idleDimMin: 0, saverMin: 0).toJson()),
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
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpWidget(const SizedBox());
}

const _themes = {
  SkinId.slate: 'Claude needs you',
  SkinId.glow: 'Claude needs you',
  SkinId.panel: 'CLAUDE NEEDS YOU',
  SkinId.ink: 'Claude needs you',
};

Map<String, dynamic> _lastAnswer(_Agent a) => a.sent.lastWhere((s) => s.$1 == 'claude.answer').$2;

void main() {
  setUpAll(loadFonts);

  for (final MapEntry(key: skin, value: bannerText) in _themes.entries) {
    testWidgets('${skin.name}: the banner opens the Claude page; Allow and an option send their answers', (tester) async {
      final agent = await _app(tester, skin);
      expect(find.text(bannerText), findsOneWidget, reason: 'banner on Home');
      await tester.tap(find.text(bannerText));
      await _settle(tester);
      expect(find.text('Approvals'), findsOneWidget);
      expect(find.text(bannerText), findsNothing, reason: 'no banner on the Claude page');
      expect(find.text('flutter test'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('allow-p1')));
      await _settle(tester);
      expect(_lastAnswer(agent), {'id': 'p1', 'allow': true});

      final grid = find.byKey(const ValueKey('opt-q1-Which layout?-Grid'));
      await tester.ensureVisible(grid);
      await _settle(tester);
      await tester.tap(grid);
      await _settle(tester);
      expect(_lastAnswer(agent), {
        'id': 'q1',
        'answers': {'Which layout?': ['Grid']},
      });
      await _done(tester);
    });

    testWidgets('${skin.name}: Deny sends allow false', (tester) async {
      final agent = await _app(tester, skin);
      await tester.tap(find.text(bannerText));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('deny-p1')));
      await _settle(tester);
      expect(_lastAnswer(agent), {'id': 'p1', 'allow': false});
      expect(find.textContaining(RegExp('denied', caseSensitive: false)), findsOneWidget, reason: 'the card shows what was sent');
      await _done(tester);
    });
  }
}
