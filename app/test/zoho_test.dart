// Zoho (Liquid): the page that took Calendar's place, its card on Home, and the timer
// actions, against the shared fixture.
import 'dart:async';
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
import 'package:deskpanel/ui/skins/liquid_kit.dart' show LqButton;
import 'package:deskpanel/ui/skins/liquid_zoho.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens_test.dart' show loadFonts;

const _dir = '../shared/fixtures';

/// The fixture, moved to now: in at 5h 23m ago, 42:17 on the timer for #4821.
Json _fixture() {
  final data = {'zoho': jsonDecode(File('$_dir/zoho.json').readAsStringSync()) as Json};
  rebaseFixtures(data, (jsonDecode(File('$_dir/_meta.json').readAsStringSync()) as Json)['generated_at'] as int,
      DateTime.now());
  return data['zoho']!;
}

class _Agent extends AgentController {
  _Agent(this.status);
  final LinkStatus status;
  final sent = <(String, Map<String, dynamic>)>[];

  /// When set, the next answer waits for it (a slow laptop).
  Completer<void>? hold;
  bool failTicket = false;
  @override
  ConnState build() => ConnState(status, agentName: 'Demo laptop');
  @override
  Future<ActionResult> request(String action,
      [Map<String, dynamic> params = const {},
      void Function(Map<String, dynamic>)? onProgress,
      Duration timeout = const Duration(seconds: 10)]) async {
    sent.add((action, params));
    if (hold != null) await hold!.future;
    if (action == 'zoho.ticket') {
      if (failTicket) return const ActionResult(false, code: 'failed', message: 'Zoho is busy');
      return const ActionResult(true, result: {
        'status_id': 's2', 'can_change': true,
        'statuses': [
          {'id': 's1', 'name': 'To do', 'kind': 'todo'},
          {'id': 's2', 'name': 'In progress', 'kind': 'progress'},
          {'id': 's3', 'name': 'QA Review', 'kind': 'progress'},
          {'id': 's4', 'name': 'Done', 'kind': 'done'},
        ],
        'description': 'Steps to reproduce\n1. Open the cart and pay', 'created_by': 'Maya Chen',
        'owners': ['rahul pt', 'Jacob Tom'], 'priority': 'High', 'due': '2026-12-18', 'points': 3,
      });
    }
    if (action == 'zoho.status') {
      return ActionResult(true, result: {'message': 'Moved', 'gone': params['status_id'] == 's4'});
    }
    return ActionResult(true, result: {if (action.startsWith('zoho.')) 'message': 'Laptop says $action'});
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

class _Weather extends WeatherNotifier {
  @override
  WeatherData? build() => sampleWeather();
}

Future<_Agent> _app(WidgetTester tester, Map<String, Json> data,
    {PageId page = PageId.zoho, SkinId skin = SkinId.liquid, LinkStatus status = LinkStatus.demo,
    bool keepPrefs = false}) async {
  if (!keepPrefs) {
    SharedPreferences.setMockInitialValues({
      'settings.v1': jsonEncode(AppSettings(skin: skin, idleDimMin: 0, saverMin: 0).toJson()),
    });
  }
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const ui.Size(915 * 2, 412 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  late _Agent agent;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      agentProvider.overrideWith(() => agent = _Agent(status)),
      topicStoreProvider.overrideWith(() => _Store(data)),
      weatherProvider.overrideWith(_Weather.new),
      deviceCalendarProvider.overrideWith(_NoCal.new),
    ],
    child: DeskPanelApp(initialPage: page),
  ));
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
  await tester.pump(const Duration(milliseconds: 400));
  return agent;
}

Future<void> _done(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3)); // the toast's timer
  await tester.pumpWidget(const SizedBox());
}

Finder _icon(String name) => find.byWidgetPredicate((w) => w is DpIcon && w.name == name);

/// The round play / pause buttons of the ticket rows (not the group headers' arrows).
Finder _button(String icon) => find.ancestor(of: _icon(icon), matching: find.byType(LqButton));

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(loadFonts);

  test('timer, logged and office time count on from the snapshot', () {
    final at = DateTime(2026, 12, 18, 14, 35);
    final z = ZohoData({
      'status': 'ok',
      'check_in': at.subtract(const Duration(minutes: 323)).millisecondsSinceEpoch,
      'timer': {'ticket_id': 'a', 'running': true, 'elapsed_ms': 2537000, 'at': at.millisecondsSinceEpoch},
      'tickets': [
        {'id': 'a', 'key': '#1', 'title': 'A', 'status': 'progress', 'today_min': 83, 'logged_min': 205},
        {'id': 'b', 'key': '#2', 'title': 'B', 'status': 'todo', 'due': '2026-12-18'},
      ],
    });
    expect(z.current!.key, '#1');
    expect(z.inProgress.single.id, 'a');
    expect(z.todo.single.due, DateTime(2026, 12, 18));
    expect(zohoClock(z.timer!.elapsedNow(at)), '0:42:17');
    final later = at.add(const Duration(minutes: 20));
    expect(zohoClock(z.timer!.elapsedNow(later)), '1:02:17');
    expect(zohoClock(z.timer!.elapsedNow(later, skewMs: -60000)), '1:01:17'); // the laptop's clock is a minute behind
    expect(z.loggedMin(later).round(), 83 + 62);
    expect(z.officeMin(later).round(), 343);
    expect(zohoDur(z.loggedMin(later)), '2h 25m');
    expect(zohoDur(480), '8h');
    expect(zohoDur(42.4), '42m');

    // paused: the time stands still; no timer and no check-in: zeros
    final paused = ZohoData({
      'status': 'ok',
      'timer': {'ticket_id': 'gone', 'running': false, 'elapsed_ms': 60000, 'at': at.millisecondsSinceEpoch},
    });
    expect(paused.timer!.elapsedNow(later), 60000);
    expect(paused.current, isNull);
    expect(paused.officeMin(later), 0);
    expect(ZohoData({'status': 'ok'}).loggedMin(later), 0);
  });

  test('office time from attendance counts only while punched in; closed tickets count as logged', () {
    final at = DateTime(2026, 12, 18, 14, 35);
    Json z(bool isIn) => {
          'status': 'ok',
          'check_in': at.subtract(const Duration(minutes: 323)).millisecondsSinceEpoch,
          'office_ms': 285 * 60000, 'office_at': at.millisecondsSinceEpoch, 'office_in': isIn,
          'other_today_min': 30,
          'tickets': [
            {'id': 'a', 'key': '#1', 'title': 'A', 'status': 'progress', 'today_min': 83},
          ],
        };
    final later = at.add(const Duration(minutes: 20));
    expect(ZohoData(z(true)).officeMin(later).round(), 305); // not 343: the 38 min break is left out
    expect(ZohoData(z(false)).officeMin(later).round(), 285); // punched out: it stands still
    expect(ZohoData(z(true)).loggedMin(later).round(), 113);
    expect(ZohoData({'status': 'ok', 'office_ms': 60000}).hasOffice, isTrue);
    expect(ZohoData({'status': 'ok'}).hasOffice, isFalse);
  });

  test('Zoho takes Calendar\'s place in Liquid only, in its slot', () {
    expect(AppSettings.skinHasPage(SkinId.liquid, PageId.zoho), isTrue);
    expect(AppSettings.skinHasPage(SkinId.liquid, PageId.calendar), isFalse);
    for (final s in SkinId.values.where((s) => s != SkinId.liquid)) {
      expect(AppSettings.skinHasPage(s, PageId.zoho), isFalse, reason: s.name);
      expect(AppSettings.skinHasPage(s, PageId.calendar), isTrue, reason: s.name);
    }
    // settings saved before Zoho existed, with the pages reordered
    final old = AppSettings.fromJson({
      'skin': 'liquid',
      'pages': ['home', 'weather', 'calendar', 'system', 'claude', 'music', 'hotspot', 'timer', 'slack', 'github', 'shortcuts', 'pet'],
    });
    expect(old.pages.sublist(0, 5), [PageId.home, PageId.weather, PageId.calendar, PageId.zoho, PageId.system]);
    expect(old.visiblePages.sublist(0, 4), [PageId.home, PageId.weather, PageId.zoho, PageId.system]);
    expect(old.copyWith(skin: SkinId.slate).visiblePages.sublist(0, 4),
        [PageId.home, PageId.weather, PageId.calendar, PageId.system]);
    // and once saved with Zoho, its place is kept
    final again = AppSettings.fromJson(old.copyWith(pages: [PageId.zoho, ...old.pages.where((p) => p != PageId.zoho)]).toJson());
    expect(again.pages.first, PageId.zoho);
    expect(again.pages.toSet().length, PageId.values.length);
  });

  test('fixtures move to today: due dates by whole days', () {
    final z = ZohoData(_fixture());
    final now = DateTime.now();
    expect(z.tickets.first.due, DateTime(now.year, now.month, now.day));
    expect(z.officeMin(now).round(), 323);
  });

  testWidgets('the Zoho page: timer, my day and both lists', (tester) async {
    await _app(tester, {'zoho': _fixture()});
    expect(find.text('Timer and tickets'), findsOneWidget);
    expect(find.text('Synced 4m ago'), findsOneWidget);
    expect(find.text('Running timer'), findsOneWidget);
    expect(find.text('Running'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^0:42:\d\d$'), findRichText: true), findsOneWidget);
    expect(find.text('Checkout fails on saved cards'), findsNWidgets(2)); // the timer card and its row
    expect(find.text('#4821, Bug, due today'), findsOneWidget);
    expect(find.text('#4798, Story'), findsOneWidget);
    expect(find.text('2h 5m'), findsOneWidget); // 83 min today + 42 on the timer
    expect(find.text('4h 10m'), findsOneWidget);
    expect(find.text('3h 50m to go'), findsOneWidget);
    expect(find.text('of 8h'), findsOneWidget);
    expect(find.text('5h 23m'), findsOneWidget);
    // one card, two tabs; In progress shows first, grouped by project (the timer's project on top)
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('To do'), findsOneWidget);
    expect(find.text('Storefront'), findsOneWidget);
    expect(find.text('Admin panel'), findsOneWidget);
    expect(find.text('2h 50m today'), findsOneWidget); // Storefront: 83 + 45 min and the timer
    expect(tester.getTopLeft(find.text('Storefront')).dy, lessThan(tester.getTopLeft(find.text('Admin panel')).dy));
    expect(find.text('Password reset email not sent'), findsNothing);
    expect(_button('play'), findsNWidgets(2)); // the two that aren't running
    expect(_icon('pause'), findsNWidgets(2)); // the running row and the Pause button
    await _tab(tester, 'To do');
    expect(find.text('Password reset email not sent'), findsOneWidget);
    expect(find.text('Export orders to CSV'), findsNothing);
    // four projects with one ticket each: the list scrolls to the last
    for (final p in ['Accounts', 'Admin panel', 'Billing']) {
      expect(find.text(p), findsOneWidget, reason: p);
    }
    await tester.drag(find.text('Billing'), const Offset(0, -160));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Website'), findsOneWidget);
    expect(find.text('Update onboarding copy'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _done(tester);
  });

  testWidgets('a project folds away with a tap on its header, and stays folded', (tester) async {
    await _app(tester, {'zoho': _fixture()});
    expect(find.text('Slow search on product list'), findsOneWidget);
    await tester.tap(find.text('Storefront'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Slow search on product list'), findsNothing);
    expect(find.text('#4821, Bug, due today'), findsNothing);
    expect(find.text('Export orders to CSV'), findsOneWidget); // the other project is untouched
    expect(find.text('Storefront'), findsOneWidget); // its header stays, with its count and time
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('zoho.folded'), ['Storefront']);
    await _done(tester);
    // a fresh start: still folded; a tap opens it again
    SharedPreferences.setMockInitialValues({
      'settings.v1': jsonEncode(const AppSettings(skin: SkinId.liquid, idleDimMin: 0, saverMin: 0).toJson()),
      'zoho.folded': ['Storefront'],
    });
    await _app(tester, {'zoho': _fixture()}, keepPrefs: true);
    expect(find.text('Slow search on product list'), findsNothing);
    await tester.tap(find.text('Storefront'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Slow search on product list'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('the buttons send the timer actions and show the laptop\'s answer', (tester) async {
    final agent = await _app(tester, {'zoho': _fixture()});
    // play on a To do ticket (Accounts is the first project there)
    await _tab(tester, 'To do');
    await tester.tap(_button('play').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent.last.$1, 'zoho.start');
    expect(agent.sent.last.$2, {'id': '4835'});
    expect(find.text('Laptop says zoho.start'), findsOneWidget);
    // the running ticket's own button pauses
    await _tab(tester, 'In progress');
    await tester.tap(_button('pause').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent.last.$1, 'zoho.toggle');
    await tester.tap(find.text('Pause'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent.last.$1, 'zoho.toggle');
    await tester.tap(find.text('Stop and log'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent.last.$1, 'zoho.stop');
    expect(find.text('Laptop says zoho.stop'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('no timer, paused, and empty lists', (tester) async {
    final z = _fixture()..['timer'] = null;
    await _app(tester, {'zoho': z});
    expect(find.text('No timer'), findsOneWidget);
    expect(find.text('Nothing running. Press play on a ticket to start.'), findsOneWidget);
    expect(find.text('Pause'), findsNothing);
    expect(find.text('Stop and log'), findsNothing);
    expect(find.text('3h 28m'), findsOneWidget); // logged today without a timer
    await _done(tester);

    final p = _fixture();
    (p['timer'] as Json)['running'] = false;
    p['tickets'] = [(p['tickets'] as List).first];
    p['check_in'] = null;
    await _app(tester, {'zoho': p});
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('0:42:17', findRichText: true), findsOneWidget);
    expect(find.text('not checked in'), findsOneWidget);
    await _tab(tester, 'To do');
    expect(find.text('Nothing here'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _done(tester);
  });

  testWidgets('real data: punched out, long lists and tickets without the optional fields', (tester) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await _app(tester, {
      'zoho': {
        'status': 'ok',
        'check_in': now - 323 * 60000, 'office_ms': 285 * 60000, 'office_at': now, 'office_in': false,
        'target_min': 480, 'shift_min': 480, 'other_today_min': 30,
        'timer': null,
        'tickets': [
          for (var i = 0; i < 53; i++)
            {'id': '9$i', 'key': '#${600 - i}', 'status': 'progress', 'today_min': i == 0 ? 83 : 0, 'logged_min': i == 0 ? 83 : 0,
              'title': '[Student app- profile]-Edit profile-only the WhatsApp Number field is displayed', 'project': 'ASSAT Web & App'},
          {'id': 't1', 'key': '#12', 'title': 'No project, no priority, no due date', 'status': 'todo'},
        ],
      },
    });
    expect(find.text('punched out'), findsOneWidget);
    expect(find.text('4h 45m'), findsOneWidget); // in the office
    expect(find.text('1h 53m'), findsOneWidget); // logged: 83 on a ticket + 30 on closed ones
    expect(find.text('53'), findsNWidgets(2)); // on the tab and on the project's header
    expect(find.text('ASSAT Web & App'), findsOneWidget);
    expect(find.text('#600'), findsOneWidget);
    await _tab(tester, 'To do');
    expect(find.text('#12'), findsOneWidget);
    expect(find.text('No project'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _done(tester);
  });

  testWidgets('tapping a ticket opens it: details from Zoho, statuses to move it to, and back', (tester) async {
    final agent = await _app(tester, {'zoho': _fixture()});
    agent.hold = Completer<void>();
    await tester.tap(find.text('Export orders to CSV'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.last.$1, 'zoho.ticket');
    expect(agent.sent.last.$2, {'id': '4798'});
    // what the list knows shows at once, the rest is on its way
    expect(find.text('#4798 · Story · Admin panel · Sprint 14'), findsOneWidget);
    expect(find.text('Reading from Zoho'), findsOneWidget);
    expect(find.text('To do'), findsNothing); // the lists made room (and only its own status shows yet)
    expect(find.text('Running timer'), findsOneWidget); // the timer stays
    agent.hold!.complete();
    agent.hold = null;
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Steps to reproduce'), findsOneWidget);
    expect(find.text('rahul pt, Jacob Tom'), findsOneWidget);
    expect(find.text('High'), findsOneWidget);
    for (final s in ['To do', 'In progress', 'QA Review', 'Done']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    // its page on the Zoho website, opened on the laptop
    await tester.tap(find.text('Open in Zoho'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.last.$1, 'zoho.open');
    expect(agent.sent.last.$2, {'id': '4798'});
    expect(find.text('Laptop says zoho.open'), findsOneWidget);
    // move it: the pill shows a spinner until the laptop answers, then the ticket is read again
    agent.hold = Completer<void>();
    await tester.tap(find.text('QA Review'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.last.$1, 'zoho.status');
    expect(agent.sent.last.$2, {'id': '4798', 'status_id': 's3'});
    expect(find.byType(LqSpin), findsOneWidget);
    agent.hold!.complete();
    agent.hold = null;
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LqSpin), findsNothing);
    expect(agent.sent.last.$1, 'zoho.ticket');
    // Done takes it off the page: the panel closes
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('To do'), findsOneWidget);
    expect(find.textContaining('Steps to reproduce'), findsNothing);
    // open again and close with the button
    await tester.tap(find.text('Export orders to CSV'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(_button('close'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('In progress'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _done(tester);
  });

  testWidgets('a ticket that can\'t be read says so and tries again on a tap', (tester) async {
    final agent = await _app(tester, {'zoho': _fixture()});
    agent.failTicket = true;
    await _tab(tester, 'To do');
    await tester.tap(find.text('Password reset email not sent'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Zoho is busy. Tap to try again.'), findsOneWidget);
    agent.failTicket = false;
    await tester.tap(find.textContaining('Tap to try again'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Steps to reproduce'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('a pressed button spins until the laptop answers, and nothing else is sent meanwhile', (tester) async {
    final agent = await _app(tester, {'zoho': _fixture()});
    agent.hold = Completer<void>();
    await tester.tap(find.text('Pause'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LqSpin), findsOneWidget);
    expect(_icon('pause'), findsOneWidget); // the row's; the button's icon became the spinner
    await tester.tap(find.text('Stop and log'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.map((s) => s.$1), ['zoho.toggle']);
    agent.hold!.complete();
    agent.hold = null;
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LqSpin), findsNothing);
    await _done(tester);
  });

  testWidgets('sync: when it was last read, a tap to read now, and what is being read', (tester) async {
    final agent = await _app(tester, {'zoho': _fixture()});
    expect(find.text('Synced 4m ago'), findsOneWidget);
    await tester.tap(find.text('Synced 4m ago'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(agent.sent.last.$1, 'zoho.sync');
    await _done(tester);

    await _app(tester, {'zoho': _fixture()..['syncing'] = 'Storefront'});
    expect(find.text('Syncing'), findsOneWidget);
    expect(find.byType(LqSpin), findsOneWidget);
    expect(find.text('Syncing Storefront…'), findsOneWidget); // the top bar says what
    expect(find.text('Timer and tickets'), findsNothing);
    await _done(tester);

    // nothing yet, first read under way
    await _app(tester, {
      'zoho': {'status': 'ok', 'syncing': 'your projects', 'tickets': <Object>[]},
    });
    expect(find.text('Reading your tickets from Zoho'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('offline: play asks for the laptop instead of sending', (tester) async {
    final agent = await _app(tester, {'zoho': _fixture()}, status: LinkStatus.offline);
    await tester.tap(_button('play').first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(agent.sent, isEmpty);
    expect(find.text('Connect your laptop to start a timer'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('not connected on the laptop: the page says so, and so does Home', (tester) async {
    final data = <String, Json>{
      'zoho': {'status': 'unconfigured', 'message': 'Zoho isn\'t connected to this laptop yet.'},
    };
    await _app(tester, data);
    expect(find.text('Set up Zoho'), findsOneWidget);
    expect(find.text('Zoho isn\'t connected to this laptop yet.'), findsOneWidget);
    await _done(tester);
    await _app(tester, data, page: PageId.home);
    expect(find.text('Zoho timer'), findsOneWidget);
    expect(find.text('Zoho isn\'t connected yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _done(tester);
  });

  testWidgets('Home: the Zoho card sits by the clock and opens the page', (tester) async {
    await _app(tester, {'zoho': _fixture()}, page: PageId.home);
    expect(find.text('Zoho timer'), findsOneWidget);
    expect(find.text('Logged today'), findsOneWidget);
    expect(find.text('In office'), findsOneWidget);
    expect(find.textContaining('#4821', findRichText: true), findsOneWidget);
    expect(_icon('calendar'), findsNothing); // no Calendar tab, no next event under the clock
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Zoho timer'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Running timer'), findsOneWidget);
    await _done(tester);
  });

  testWidgets('other themes keep Calendar and have no Zoho tab', (tester) async {
    await _app(tester, {'zoho': _fixture()}, page: PageId.home, skin: SkinId.slate);
    expect(_icon('ticket'), findsNothing);
    expect(_icon('calendar'), findsWidgets);
    expect(tester.takeException(), isNull);
    await _done(tester);
  });

  test('demo mode: start, pause, switch and stop keep the books', () async {
    final c = ProviderContainer(overrides: [topicStoreProvider.overrideWith(() => _Store({}))]);
    addTearDown(c.dispose);
    final demo = DemoSource(c.read(topicStoreProvider.notifier))..debugSeedZoho(_fixture());
    ZohoData z() => c.read(topicStoreProvider)['zoho']!.data as ZohoData;
    ZohoTicket t(String id) => z().tickets.firstWhere((x) => x.id == id);

    var r = await demo.request('zoho.toggle', {}, null);
    expect(r.result['message'], 'Timer paused');
    expect(z().timer!.running, isFalse);
    r = await demo.request('zoho.start', {'id': '4821'}, null); // play on the paused ticket
    expect(r.result['message'], 'Timer resumed');
    expect(z().timer!.running, isTrue);

    r = await demo.request('zoho.start', {'id': '4835'}, null);
    expect(r.result['message'], 'Logged 42m to #4821. Timer started on #4835');
    expect((t('4821').todayMin, t('4821').loggedMin), (125, 247));
    expect(t('4835').inProgress, isTrue);
    expect(z().timer!.ticketId, '4835');
    expect(z().timer!.elapsedMs, 0);

    r = await demo.request('zoho.stop', {}, null);
    expect(r.result['message'], 'Logged 0m to #4835');
    expect(z().timer, isNull);
    expect((await demo.request('zoho.stop', {}, null)).code, 'bad_request');
    expect((await demo.request('zoho.toggle', {}, null)).code, 'bad_request');
    expect((await demo.request('zoho.start', {'id': 'nope'}, null)).code, 'bad_request');
    r = await demo.request('zoho.start', {'id': '4812'}, null);
    expect(r.result['message'], 'Timer started on #4812');
    demo.stop();
  });
}
