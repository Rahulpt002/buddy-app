// Claude Code waiting on you, on the phone (Liquid): the `claude.ask` topic, the answers we
// send back (`claude.answer`), the countdown, the banner on every page and the Claude tab's
// Approvals.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/app.dart';
import 'package:deskpanel/core/claude_ask.dart';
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

/// What the laptop would send (our own, so the tests don't depend on the fixture's details).
Json _asks({List<Json>? items}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return {
    'status': 'ok',
    'items': items ??
        [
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

ClaudeAskItem _item(Json j) => ClaudeAskItem(j);

Future<_Agent> _app(WidgetTester tester, Json asks) async {
  final data = _fixtures()..['claude.ask'] = asks;
  data['pet']?['settings'] = <String, dynamic>{...?(data['pet']?['settings'] as Json?), 'show': false}; // no cat in the way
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

void main() {
  setUpAll(loadFonts);

  test('the agent fixture parses: a permission and a question', () {
    final f = File('$_dir/claude.ask.json');
    if (!f.existsSync()) return; // the agent's next fixture run adds it
    final d = parseTopic('claude.ask', jsonDecode(f.readAsStringSync()) as Json);
    expect(d, isA<ClaudeAskData>());
    final items = (d as ClaudeAskData).items;
    expect(items.map((i) => i.kind), containsAll(['permission', 'question']));
    final q = items.firstWhere((i) => i.isQuestion);
    expect(q.questions.single.options.length, greaterThanOrEqualTo(2));
  });

  test('parsing: kinds, options, times; items without an id are dropped', () {
    final d = ClaudeAskData(_asks(items: [
      ..._asks()['items'] as List<Json>,
      {'kind': 'permission', 'tool': 'Bash'}, // no id
    ]));
    expect(d.items.length, 2);
    final p = d.items[0], q = d.items[1];
    expect(p.isQuestion, isFalse);
    expect(p.summary, 'flutter test');
    expect(q.isQuestion, isTrue);
    expect(q.questions.single.options.map((o) => o.label), ['Grid', 'List']);
    expect(q.expiresAt.difference(q.createdAt), const Duration(seconds: 110));
  });

  test('answer payloads: allow / deny, single, multi, typed reply', () {
    expect(askPermissionAnswer('p1', allow: true), {'id': 'p1', 'allow': true});
    expect(askPermissionAnswer('p1', allow: false), {'id': 'p1', 'allow': false});
    expect(askQuestionAnswer('q1', {'Which layout?': ['Grid']}), {
      'id': 'q1',
      'answers': {'Which layout?': ['Grid']},
    });
    expect(askQuestionAnswer('q1', {'Toppings?': ['Cheese', 'Olives']}), {
      'id': 'q1',
      'answers': {'Toppings?': ['Cheese', 'Olives']},
    });
    // a typed reply replaces that question's picks; blank text is ignored
    expect(
      askQuestionAnswer('q1', {'A?': ['x'], 'B?': ['y']}, other: {'A?': '  my own  ', 'B?': '  '}),
      {
        'id': 'q1',
        'answers': {'B?': ['y']},
        'other': {'A?': 'my own'},
      },
    );
  });

  test('complete only when every question has an answer', () {
    final it = _item({
      'id': 'q', 'kind': 'question',
      'questions': [
        {'question': 'A?', 'options': [{'label': 'x'}, {'label': 'y'}]},
        {'question': 'B?', 'multiSelect': true, 'options': [{'label': 'x'}, {'label': 'y'}]},
      ],
    });
    expect(askComplete(it, {'A?': ['x']}, {}), isFalse);
    expect(askComplete(it, {'A?': ['x'], 'B?': []}, {}), isFalse);
    expect(askComplete(it, {'A?': ['x']}, {'B?': 'none'}), isTrue);
    expect(askComplete(it, {'A?': ['x'], 'B?': ['x', 'y']}, {}), isTrue);
  });

  test('countdown: time left, fraction, label', () {
    final t0 = DateTime(2026, 12, 2, 10);
    final it = _item({
      'id': 'p', 'created_at': t0.millisecondsSinceEpoch,
      'expires_at': t0.add(const Duration(seconds: 110)).millisecondsSinceEpoch,
    });
    expect(askLeft(it, t0.add(const Duration(seconds: 45))), const Duration(seconds: 65));
    expect(askLeftFraction(it, t0), 1.0);
    expect(askLeftFraction(it, t0.add(const Duration(seconds: 55))), closeTo(.5, .001));
    expect(askLeftFraction(it, t0.add(const Duration(minutes: 5))), 0.0);
    expect(askLeftLabel(it, t0.add(const Duration(seconds: 45))), '1:05');
    expect(askLeftLabel(it, t0.add(const Duration(seconds: 100))), '10 s');
  });

  test('banner wording', () {
    final d = ClaudeAskData(_asks());
    expect(askBannerText([d.items[0]]), 'Run a command: flutter test');
    expect(askBannerText([d.items[1]]), 'Which layout?');
    expect(askBannerText(d.items), '2 waiting');
    expect(askTitle(_item({'id': 'x', 'tool': 'Write'})), 'Write a file');
    expect(askIcon(_item({'id': 'x', 'tool': 'Bash'})), 'terminal');
  });

  testWidgets('the banner shows on Home and opens the Claude tab, where Allow and an option answer', (tester) async {
    final agent = await _app(tester, _asks());
    expect(find.text('Claude needs you'), findsOneWidget);
    expect(find.textContaining('2 waiting'), findsOneWidget);
    await tester.tap(find.text('Claude needs you'));
    await _settle(tester);
    // on the Claude tab: no banner, the Approvals instead
    expect(find.text('Claude needs you'), findsNothing);
    expect(find.text('Approvals'), findsOneWidget);
    expect(find.text('flutter test'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('allow-p1')));
    await _settle(tester);
    expect(agent.sent, contains(predicate<(String, Map<String, dynamic>)>(
        (s) => s.$1 == 'claude.answer' && s.$2['id'] == 'p1' && s.$2['allow'] == true)));
    expect(find.textContaining('Allowed'), findsOneWidget);
    // one single-choice question: tapping the option is the answer
    await tester.ensureVisible(find.text('Grid'));
    await tester.pump();
    await tester.tap(find.text('Grid'));
    await _settle(tester);
    final q = agent.sent.lastWhere((s) => s.$1 == 'claude.answer');
    expect(q.$2, {
      'id': 'q1',
      'answers': {'Which layout?': ['Grid']},
    });
    await _done(tester);
  });

  testWidgets('Deny, multi-select with Send, and a typed "Other" reply', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final agent = await _app(tester, _asks(items: [
      {'id': 'p2', 'kind': 'permission', 'tool': 'Write', 'summary': '/tmp/x.txt', 'created_at': now, 'expires_at': now + 60000},
      {'id': 'q2', 'kind': 'question', 'tool': 'AskUserQuestion', 'created_at': now, 'expires_at': now + 60000,
        'questions': [
          {'question': 'Toppings?', 'header': 'Pizza', 'multiSelect': true,
            'options': [{'label': 'Cheese'}, {'label': 'Olives'}, {'label': 'Basil'}]},
          {'question': 'Size?', 'multiSelect': false, 'options': [{'label': 'Small'}, {'label': 'Large'}]},
        ]},
    ]));
    await tester.tap(find.text('Claude needs you'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('deny-p2')));
    await _settle(tester);
    expect(agent.sent.where((s) => s.$1 == 'claude.answer').single.$2, {'id': 'p2', 'allow': false});
    // multi-select: pick two, the second question by typing; Send stays off until both are answered
    await tester.ensureVisible(find.text('Cheese'));
    await tester.pump();
    await tester.tap(find.text('Cheese'));
    await tester.pump();
    await tester.tap(find.text('Basil'));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('send-q2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-q2')), warnIfMissed: false);
    await tester.pump();
    expect(agent.sent.where((s) => s.$1 == 'claude.answer').length, 1, reason: 'Size? not answered yet');
    await tester.ensureVisible(find.text('Other…').last);
    await tester.pump();
    await tester.tap(find.text('Other…').last);
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('other-q2-Size?')), 'Medium please');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('send-q2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('send-q2')));
    await _settle(tester);
    expect(agent.sent.where((s) => s.$1 == 'claude.answer').last.$2, {
      'id': 'q2',
      'answers': {'Toppings?': ['Cheese', 'Basil']},
      'other': {'Size?': 'Medium please'},
    });
    await _done(tester);
  });

  testWidgets('nothing waiting: no banner, the Claude tab is as before', (tester) async {
    await _app(tester, {'status': 'ok', 'items': <Object>[]});
    expect(find.text('Claude needs you'), findsNothing);
    await _done(tester);
  });

  test('demo mode: answering removes the card; a second answer is refused', () async {
    final c = ProviderContainer(overrides: [topicStoreProvider.overrideWith(() => _Store({}))]);
    addTearDown(c.dispose);
    final demo = DemoSource(c.read(topicStoreProvider.notifier))..debugSeedAsks();
    List<ClaudeAskItem> items() => (c.read(topicStoreProvider)['claude.ask']!.data as ClaudeAskData).items;
    expect(items().map((i) => i.kind), ['permission', 'question']);
    expect((await demo.request('claude.answer', {'id': 'demo-perm', 'allow': true}, null)).ok, isTrue);
    expect(items().map((i) => i.id), ['demo-question']);
    final again = await demo.request('claude.answer', {'id': 'demo-perm', 'allow': true}, null);
    expect(again.ok, isFalse);
    expect(again.code, 'bad_request');
    demo.stop();
  });
}
