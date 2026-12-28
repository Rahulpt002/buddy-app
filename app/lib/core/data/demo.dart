import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../conn/controller.dart';
import '../proto/models.dart';
import 'topics.dart';

/// Built-in demo mode: replays shared/fixtures (copied to assets/fixtures) with live
/// jitter, so the app is fully explorable with no laptop.
class DemoSource {
  DemoSource(this.store);
  final TopicStore store;
  final _r = Random(3);
  Timer? _t;
  final _data = <String, Json>{};
  int _tick = 0;

  static const _topics = [
    'system', 'network', 'claude', 'media', 'media.art', 'hotspot', 'house', 'slack', 'github',
    'shortcuts', 'calendar', 'zoho', 'headphones', 'pet', 'claude.ask',
  ];

  int? _generatedAt;

  Future<void> start() async {
    try {
      _generatedAt = (jsonDecode(await rootBundle.loadString('assets/fixtures/_meta.json')) as Json)['generated_at'] as int;
    } catch (_) {}
    for (final t in _topics) {
      try {
        _data[t] = jsonDecode(await rootBundle.loadString('assets/fixtures/$t.json')) as Json;
      } catch (_) {}
    }
    _rebase();
    _askSeed();
    _data.forEach(store.ingest);
    _beat();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _step());
  }

  /// Demo stand-in for `media.beat`: a steady 120 BPM while the demo music plays.
  final _beatAnchor = DateTime.now().millisecondsSinceEpoch;
  void _beat() {
    final playing = (_data['media']?['playing'] as bool?) ?? false;
    store.ingest('media.beat', playing
        ? {'status': 'ok', 'live': true, 'bpm': 120.0, 'anchor_ms': _beatAnchor, 'conf': .8,
           'level': .55 + .2 * sin(_tick / 3)}
        : {'status': 'ok', 'live': false, 'conf': 0.0, 'level': 0.0});
  }

  // ---------------------------------------------------------------- Claude Code asks
  // A stand-in for the laptop's Claude Code hook: one permission prompt and one question,
  // kept from running out while nobody answers; answering removes them.

  /// Tests: the demo's prompts without loading the asset bundle.
  @visibleForTesting
  void debugSeedAsks() {
    _askSeed();
    store.ingest('claude.ask', _data['claude.ask']!);
  }

  void _askSeed() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final items = ((_data['claude.ask']?['items'] as List?) ?? const []).cast<Json>();
    if (items.isNotEmpty) return; // the fixture's own
    _data['claude.ask'] = {
      'status': 'ok',
      'items': [
        {'id': 'demo-perm', 'kind': 'permission', 'session': 'demo', 'project': 'buddy app', 'tool': 'Bash',
          'title': 'Run a command', 'summary': 'flutter test test/pet_test.dart',
          'detail': 'Run the pet tests', 'created_at': now, 'expires_at': now + 110000},
        {'id': 'demo-question', 'kind': 'question', 'session': 'demo', 'project': 'buddy app',
          'tool': 'AskUserQuestion', 'title': 'Claude has a question', 'created_at': now, 'expires_at': now + 110000,
          'questions': [
            {'question': 'Which layout should the Shop use?', 'header': 'Layout', 'multiSelect': false, 'options': [
              {'label': 'Grid', 'description': 'Tiles in rows, scrolling down'},
              {'label': 'Carousel', 'description': 'One row that scrolls sideways'},
            ]},
          ]},
      ],
    };
  }

  void _askKeepAlive() {
    final a = _data['claude.ask'];
    final items = ((a?['items'] as List?) ?? const []).cast<Json>();
    if (items.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final i in items) {
      if (((i['expires_at'] as num?) ?? 0) - now < 30000) {
        i['created_at'] = now;
        i['expires_at'] = now + 110000;
      }
    }
    store.ingest('claude.ask', a!);
  }

  ActionResult _askAnswer(Map<String, dynamic> params) {
    final a = _data['claude.ask'];
    final items = ((a?['items'] as List?) ?? const []).cast<Json>();
    final n = items.length;
    items.removeWhere((i) => i['id'] == params['id']);
    if (items.length == n) return const ActionResult(false, code: 'bad_request', message: 'Already answered');
    a!['items'] = items;
    store.ingest('claude.ask', a);
    return const ActionResult(true);
  }

  void stop() => _t?.cancel();

  void _rebase() => rebaseFixtures(_data, _generatedAt, DateTime.now());

  double _w(num v, double a, double lo, double hi) =>
      (v + (_r.nextDouble() - .5) * a).clamp(lo, hi).toDouble();

  void _step() {
    _tick++;
    _beat();
    if (_tick % 5 == 0) _askKeepAlive();
    final s = _data['system'];
    if (s != null) {
      final cpu = s['cpu'] as Json, gpu = s['gpu'] as Json, h = s['history'] as Json;
      cpu['pct'] = _w(cpu['pct'] as num, 9, 12, 72);
      gpu['pct'] = _w(gpu['pct'] as num, 8, 30, 80);
      gpu['temp_c'] = (44 + (gpu['pct'] as double) * .2).roundToDouble();
      (h['cpu'] as List)
        ..removeAt(0)
        ..add(cpu['pct']);
      (h['gpu'] as List)
        ..removeAt(0)
        ..add(gpu['pct']);
      final net = s['net'] as Json;
      net['down_bps'] = _w(net['down_bps'] as num, 6e5, 2e5, 4.2e6);
      net['up_bps'] = _w(net['up_bps'] as num, 6e4, 6e4, 4.8e5);
      store.ingest('system', s);
    }
    final n = _data['network'];
    if (n != null) {
      final lat = n['latency'] as Json;
      final v = _r.nextDouble() < .03 ? 30 + _r.nextDouble() * 10 : 15 + _r.nextDouble() * 4;
      lat['ms'] = double.parse(v.toStringAsFixed(1));
      ((lat['history'] as Json)['ms'] as List)
        ..removeAt(0)
        ..add(lat['ms']);
      store.ingest('network', n);
    }
    if (_tick % 60 == 0 && _data['zoho'] != null) store.ingest('zoho', _data['zoho']!); // still fresh
    if (_tick % 5 == 0) {
      _petDrift(5);
      for (final t in ['claude', 'media', 'hotspot', 'house', 'shortcuts']) {
        if (_data[t] != null) store.ingest(t, _data[t]!);
      }
    }
  }

  Future<ActionResult> request(
      String action, Map<String, dynamic> params, void Function(Map<String, dynamic>)? onProgress) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    switch (action) {
      case 'mouse.displays': // a 27" 1440p monitor, for the Phone position screen
        return const ActionResult(true, result: {
          'displays': [
            {'x': 0, 'y': 0, 'w': 2560, 'h': 1440, 'mm_w': 591.1, 'mm_h': 329.5, 'main': true, 'builtin': false},
          ],
        });
      case 'media.play_pause':
        final m = _data['media']!;
        final pos = MediaData(m).positionNow(DateTime.now());
        m
          ..['playing'] = !(m['playing'] as bool)
          ..['position_ms'] = pos
          ..['position_at'] = now;
        store.ingest('media', m);
        _beat();
      case 'claude.answer':
        return _askAnswer(params);
      case 'zoho.start' || 'zoho.toggle' || 'zoho.stop':
        return _zoho(action, params, now);
      case 'zoho.ticket' || 'zoho.status' || 'zoho.sync':
        return _zohoTicket(action, params, now);
      case 'zoho.open': // the laptop would open the ticket's page in its browser
        return const ActionResult(true, result: {'message': 'Demo mode: nothing to open on a laptop'});
      case final a when a.startsWith('pet.'):
        try {
          return ActionResult(true, result: _pet(action, params, now));
        } on _PetRefused catch (e) {
          return ActionResult(false, code: e.code, message: e.message);
        }
      case 'headphones.mode':
        store.ingest('headphones', _data['headphones']!..['mode'] = params['mode']);
      case 'media.seek':
        _data['media']!
          ..['position_ms'] = params['position_ms']
          ..['position_at'] = now;
        store.ingest('media', _data['media']!);
      case 'shortcut.run':
        final sc = _data['shortcuts']!;
        for (final t in (sc['tiles'] as List).cast<Json>()) {
          if (t['id'] == params['id'] && (t['id'] as String).endsWith('.toggle')) {
            final st = (t['state'] as Json?) ?? <String, dynamic>{};
            st['active'] = !((st['active'] as bool?) ?? false);
            t['state'] = st;
          }
        }
        store.ingest('shortcuts', sc);
      case 'speedtest.run':
        final n = _data['network']!;
        final sp = n['speedtest'] as Json;
        sp['state'] = 'running';
        for (var i = 1; i <= 30; i++) {
          await Future.delayed(const Duration(milliseconds: 200));
          final p = i / 30;
          sp['progress'] = {
            'phase': p < .1 ? 'ping' : p < .6 ? 'download' : 'upload',
            'pct': p * 100,
            'down_bps': p >= .1 ? 115e6 * min(1, p / .3) : null,
            'up_bps': p >= .6 ? 4.7e6 * min(1, (p - .6) / .25) : null,
          };
          onProgress?.call(sp['progress'] as Json);
          store.ingest('network', n);
        }
        sp
          ..['state'] = 'idle'
          ..['progress'] = null
          ..['last'] = {'down_bps': 117e6, 'up_bps': 4.875e6, 'ping_ms': 8, 'at': now};
        store.ingest('network', n);
    }
    return const ActionResult(true);
  }

  // ---------------------------------------------------------------- Zoho
  // A stand-in for the laptop's Zoho timer (agent mock.py): start, pause / resume, stop and log.

  /// Tests: the demo's Zoho data without loading the asset bundle.
  @visibleForTesting
  void debugSeedZoho(Json zoho) => store.ingest('zoho', _data['zoho'] = zoho);

  static String _mins(int m) => m < 60 ? '${m}m' : (m % 60 == 0 ? '${m ~/ 60}h' : '${m ~/ 60}h ${m % 60}m');

  ActionResult _zoho(String action, Map<String, dynamic> params, int now) {
    final z = _data['zoho'];
    if (z == null) return const ActionResult(false, code: 'unconfigured', message: 'Zoho isn\'t set up');
    final tickets = ((z['tickets'] as List?) ?? const []).cast<Json>();
    Json? ticket(Object? id) => tickets.where((t) => t['id'] == id).firstOrNull;
    final timer = z['timer'] as Json?;
    int elapsed() => timer == null
        ? 0
        : (timer['elapsed_ms'] as num).toInt() + (timer['running'] == true ? now - (timer['at'] as num).toInt() : 0);

    /// Stops the timer and adds its time to its ticket: (ticket, minutes).
    (Json?, int) log() {
      if (timer == null) return (null, 0);
      final t = ticket(timer['ticket_id']);
      final m = (elapsed() / 60000).round();
      if (t != null && m > 0) {
        t['today_min'] = ((t['today_min'] as num?) ?? 0).toInt() + m;
        t['logged_min'] = ((t['logged_min'] as num?) ?? 0).toInt() + m;
        (z['blocks'] as List?)?.add({'start': now - m * 60000, 'end': now, 'ticket_id': t['id']});
      }
      z['timer'] = null;
      return (t, m);
    }

    ActionResult done(String message) {
      store.ingest('zoho', z);
      return ActionResult(true, result: {'message': message});
    }

    ActionResult toggle() {
      if (timer == null) {
        return const ActionResult(false, code: 'bad_request', message: 'No timer to pause. Press play on a ticket');
      }
      final was = timer['running'] == true;
      z['timer'] = {'ticket_id': timer['ticket_id'], 'running': !was, 'elapsed_ms': elapsed(), 'at': now};
      return done(was ? 'Timer paused' : 'Timer resumed');
    }

    switch (action) {
      case 'zoho.toggle':
        return toggle();
      case 'zoho.stop':
        final (t, m) = log();
        if (t == null) return const ActionResult(false, code: 'bad_request', message: 'No timer is running');
        return done('Logged ${_mins(m)} to ${t['key']}');
      default: // zoho.start
        final t = ticket(params['id']);
        if (t == null) {
          return const ActionResult(false, code: 'bad_request', message: 'That ticket isn\'t in your list any more');
        }
        if (timer != null && timer['ticket_id'] == t['id']) return toggle();
        final (was, m) = log();
        t
          ..['status'] = 'progress'
          ..['status_name'] = 'In progress';
        z['timer'] = {'ticket_id': t['id'], 'running': true, 'elapsed_ms': 0, 'at': now};
        final started = 'Timer started on ${t['key']}';
        return done(was == null ? started : 'Logged ${_mins(m)} to ${was['key']}. $started');
    }
  }

  static const _zohoStatuses = [
    {'id': 's1', 'name': 'To do', 'kind': 'todo'},
    {'id': 's2', 'name': 'In progress', 'kind': 'progress'},
    {'id': 's3', 'name': 'QA Review', 'kind': 'progress'},
    {'id': 's4', 'name': 'Done', 'kind': 'done'},
  ];

  /// Opening a ticket, moving it to another status, and the Sync button.
  Future<ActionResult> _zohoTicket(String action, Map<String, dynamic> params, int now) async {
    final z = _data['zoho'];
    if (z == null) return const ActionResult(false, code: 'unconfigured', message: 'Zoho isn\'t set up');
    if (action == 'zoho.sync') {
      if (z['syncing'] != null) return const ActionResult(true, result: {'message': 'Already syncing'});
      () async {
        for (final what in ['your projects', 'Storefront', 'Admin panel']) {
          store.ingest('zoho', z..['syncing'] = what);
          await Future.delayed(const Duration(milliseconds: 800));
        }
        store.ingest('zoho', z..['syncing'] = null..['synced_at'] = DateTime.now().millisecondsSinceEpoch);
      }();
      return const ActionResult(true, result: {'message': 'Syncing with Zoho'});
    }
    final tickets = ((z['tickets'] as List?) ?? const []).cast<Json>();
    final t = tickets.where((x) => x['id'] == params['id']).firstOrNull;
    if (t == null) {
      return const ActionResult(false, code: 'bad_request', message: 'That ticket isn\'t in your list any more');
    }
    await Future.delayed(const Duration(milliseconds: 400)); // the real one asks Zoho
    if (action == 'zoho.ticket') {
      return ActionResult(true, result: {
        'id': t['id'], 'status_id': t['status'] == 'progress' ? 's2' : 's1', 'statuses': _zohoStatuses,
        'description': '${t['title']}.\n\nSteps to reproduce\n1. Sign in as a customer\n2. Open ${t['project']}\n'
            '3. Follow the usual flow\n\nExpected: it works. Actual: it doesn\'t.',
        'created_at': now - 5 * 86400000, 'created_by': 'Maya Chen', 'owners': ['You', 'Jonas Weber'],
        'priority': t['priority'], 'start': null, 'due': t['due'], 'points': 3, 'can_change': true,
      });
    }
    final to = _zohoStatuses.where((s) => s['id'] == params['status_id']).firstOrNull;
    if (to == null) {
      return const ActionResult(false, code: 'bad_request', message: 'That status isn\'t in this project\'s workflow');
    }
    final onTimer = (z['timer'] as Json?)?['ticket_id'] == t['id'];
    if (onTimer && to['kind'] == 'done') {
      return const ActionResult(false, code: 'bad_request', message: 'Stop the timer on this ticket first');
    }
    final gone = to['id'] == 's3' || to['id'] == 's4';
    if (gone) {
      z['tickets'] = tickets.where((x) => x['id'] != t['id']).toList();
      if (onTimer) z['timer'] = null;
    } else {
      t
        ..['status'] = to['kind']
        ..['status_name'] = to['name'];
    }
    store.ingest('zoho', z);
    return ActionResult(true, result: {'message': '${t['key']} moved to ${to['name']}', 'gone': gone});
  }

  // ---------------------------------------------------------------- the desk pet
  // A small stand-in for the laptop's pet state (agent collectors/pet.py), so the cat and
  // its Pet tab work in demo mode: same events, same rules, real-time needs.

  int _petIds = 100;

  Json get _petData => _data['pet'] ??= {
        'status': 'ok', 'name': 'Mochi',
        'settings': {'show': true, 'follow': true, 'climb': true, 'focus_nap': true, 'music': true, 'sound': false,
          'size': 'm', 'activity': 'normal'},
        'hunger': 26.0, 'energy': 82.0, 'fun': 64.0, 'bond': 46.0, 'annoy': 0.0, 'mood': 'content', 'asleep': false,
        'happy_until': 0, 'last_touch': DateTime.now().millisecondsSinceEpoch, 'beg_since': 0, 'level': 5,
        'bond_name': 'Friendly', 'bowl': null, 'treats': <Json>[], 'diary': <Json>[],
      };

  static const _bondNames = ['Stranger', 'Wary', 'Curious', 'Warming up', 'Friendly', 'Trusting', 'Attached', 'Lap cat',
    'Shadow', 'Best friends'];

  // The game (a stand-in for the laptop's tuning file and ledger).
  static const _xpLevels = [0, 20, 50, 90, 140, 200, 280, 380, 500, 650];
  static const _unlockAt = {
    'blink': 2, 'come': 3, 'gift': 4, 'music_nap': 5, 'highfive': 6, 'greet': 7, 'follow': 8, 'golden': 9,
    'best_friends': 10,
  };
  static const _catalog = {
    'food': [
      {'id': 'kibble', 'name': 'Kibble', 'price': 0, 'fun': 10, 'xp': 4},
      {'id': 'milk', 'name': 'Cat milk', 'price': 10, 'fun': 14, 'xp': 5},
      {'id': 'tuna', 'name': 'Tuna', 'price': 15, 'fun': 20, 'xp': 8},
      {'id': 'cheese', 'name': 'Cheese nibbles', 'price': 18, 'fun': 20, 'xp': 8},
      {'id': 'sardines', 'name': 'Sardines', 'price': 20, 'fun': 22, 'xp': 9},
      {'id': 'chicken', 'name': 'Chicken', 'price': 25, 'fun': 30, 'xp': 12},
      {'id': 'salmon', 'name': 'Salmon', 'price': 30, 'fun': 32, 'xp': 13},
      {'id': 'turkey', 'name': 'Turkey', 'price': 30, 'fun': 32, 'xp': 13},
      {'id': 'shrimp', 'name': 'Shrimp', 'price': 35, 'fun': 35, 'xp': 14},
      {'id': 'beef', 'name': 'Beef', 'price': 40, 'fun': 38, 'xp': 16},
      {'id': 'crab', 'name': 'Crab', 'price': 45, 'fun': 40, 'xp': 17},
      {'id': 'sushi', 'name': 'Sushi feast', 'price': 60, 'fun': 45, 'xp': 20},
    ],
    'toys': [
      {'id': 'spring', 'name': 'Spring', 'price': 40, 'use': 'pounce'},
      {'id': 'crinkle', 'name': 'Crinkle ball', 'price': 45, 'use': 'roll'},
      {'id': 'bellball', 'name': 'Bell ball', 'price': 50, 'use': 'roll'},
      {'id': 'yarn', 'name': 'Yarn ball', 'price': 60, 'use': 'roll'},
      {'id': 'wand', 'name': 'Feather wand', 'price': 70, 'use': 'pounce'},
      {'id': 'fish', 'name': 'Fish plush', 'price': 75, 'use': 'pounce'},
      {'id': 'bag', 'name': 'Paper bag', 'price': 80, 'use': 'hide'},
      {'id': 'mouse', 'name': 'Toy mouse', 'price': 90, 'use': 'pounce'},
      {'id': 'treatball', 'name': 'Treat ball', 'price': 95, 'use': 'roll'},
      {'id': 'catnip', 'name': 'Catnip pillow', 'price': 110, 'use': 'pounce'},
      {'id': 'box', 'name': 'Cardboard box', 'price': 120, 'use': 'hide'},
      {'id': 'tunnel', 'name': 'Play tunnel', 'price': 160, 'use': 'hide'},
    ],
    'furniture': [
      {'id': 'scratcher', 'name': 'Flat scratcher', 'price': 90, 'use': 'scratch'},
      {'id': 'cushion', 'name': 'Cushion', 'price': 120, 'use': 'nap'},
      {'id': 'bed', 'name': 'Bed', 'price': 150, 'use': 'nap'},
      {'id': 'grass', 'name': 'Cat grass pot', 'price': 160, 'use': 'sit'},
      {'id': 'post', 'name': 'Scratching post', 'price': 200, 'use': 'climb'},
      {'id': 'shelf', 'name': 'Wall shelf', 'price': 220, 'use': 'sit'},
      {'id': 'heatpad', 'name': 'Heated pad', 'price': 260, 'use': 'nap'},
      {'id': 'hammock', 'name': 'Hammock', 'price': 280, 'use': 'nap'},
      {'id': 'perch', 'name': 'Window perch', 'price': 300, 'use': 'sit'},
      {'id': 'igloo', 'name': 'Igloo bed', 'price': 340, 'use': 'nap'},
      {'id': 'aquarium', 'name': 'Aquarium', 'price': 380, 'use': 'sit'},
      {'id': 'tree', 'name': 'Cat tree', 'price': 450, 'use': 'climb'},
    ],
    'accessories': [
      {'id': 'collar', 'name': 'Collar', 'price': 80, 'slot': 'neck'},
      {'id': 'bandana', 'name': 'Bandana', 'price': 90, 'slot': 'neck'},
      {'id': 'hairbow', 'name': 'Hair bow', 'price': 90, 'slot': 'head'},
      {'id': 'bowtie', 'name': 'Bow tie', 'price': 100, 'slot': 'neck'},
      {'id': 'scarf', 'name': 'Scarf', 'price': 110, 'slot': 'neck'},
      {'id': 'partyhat', 'name': 'Party hat', 'price': 120, 'slot': 'head'},
      {'id': 'hat', 'name': 'Beanie', 'price': 140, 'slot': 'head'},
      {'id': 'flowers', 'name': 'Flower crown', 'price': 160, 'slot': 'head'},
      {'id': 'sunglasses', 'name': 'Sunglasses', 'price': 180, 'slot': 'face'},
      {'id': 'headphones', 'name': 'Headphones', 'price': 200, 'slot': 'head'},
      {'id': 'wizard', 'name': 'Wizard hat', 'price': 260, 'slot': 'head'},
      {'id': 'crown', 'name': 'Crown', 'price': 500, 'slot': 'head'},
    ],
  };
  static final _foodXp = {for (final f in _catalog['food']!) f['id'] as String: f['xp'] as int};
  final _paidFocus = <String>{};
  String _feedDay = '';

  /// Fills in the game's fields when the fixture (or an old laptop snapshot) has none.
  void _petGame(Json p) {
    p.putIfAbsent('coins', () => 120);
    p.putIfAbsent('xp', () => 140);
    p.putIfAbsent('owned', () => <String>[]);
    p.putIfAbsent('wearing', () => null);
    p.putIfAbsent('placements', () => {'phone': <Json>[], 'desk': <Json>[]});
    p.putIfAbsent('gift_ready', () => null);
    p.putIfAbsent('streak', () => {'days': 2, 'today_fed': false, 'today_played': false, 'next': {'days': 7, 'coins': 30}});
    p.putIfAbsent('quests', () => {'day': '', 'items': <Json>[], 'bonus_done': false, 'resets_at': 0});
    p.putIfAbsent('laser', () => {'best': 0, 'paid_today': 0, 'paid_max': 3, 'can_start': true, 'why': null});
    p.putIfAbsent('events', () => <Json>[]);
    p.putIfAbsent('catalog', () => _catalog);
    p.putIfAbsent('rules', () => {'unlocks': _unlockAt, 'laser': {'seconds': 30, 'hit_radius': .45, 'combo_cards': 3, 'combo_mult': 2}});
    p.putIfAbsent('debug', () => false);
  }

  // Daily quests and the care streak (like the laptop's game.py).
  static const _questPool = [
    ('feed2', 'feed', 2, 'Feed {name} twice'), ('treat2', 'treat', 2, 'Give {name} 2 treats'),
    ('pet5', 'pet', 5, 'Pet {name} 5 times'), ('pet10', 'pet', 10, 'Pet {name} 10 times'),
    ('play60', 'play', 60, 'Play for a minute'), ('play180', 'play', 180, 'Play for 3 minutes'),
    ('focus2', 'focus', 2, 'Finish 2 focus sessions'), ('focus4', 'focus', 4, 'Finish 4 focus sessions'),
    ('laser10', 'laser', 10, 'Score 10 in laser chase'), ('laser20', 'laser', 20, 'Score 20 in laser chase'),
  ];
  String _qDay = '';
  final _qCount = <String, int>{};
  final _qPaid = <String>{};
  int _streakDays = 2;
  String? _streakLast;
  bool _fed = false, _played = false;
  int _dayShift = 0; // test tools: "+1 day"

  String _today(int now) =>
      DateTime.fromMillisecondsSinceEpoch(now).add(Duration(days: _dayShift)).toIso8601String().substring(0, 10);

  void _qRoll(int now) {
    final day = _today(now);
    if (day == _qDay) return;
    if (_qDay.isNotEmpty) {
      final y = DateTime.parse(day).subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
      if (_streakLast != day && _streakLast != y) _streakDays = 0;
    }
    _qDay = day;
    _qCount.clear();
    _qPaid.clear();
    _fed = _played = false;
  }

  List<(String, String, int, String)> _questsToday() {
    final pool = [..._questPool]..shuffle(Random(_qDay.hashCode));
    final out = <(String, String, int, String)>[], kinds = <String>{};
    for (final q in pool) {
      if (kinds.add(q.$2)) out.add(q);
      if (out.length == 3) break;
    }
    return out;
  }

  /// Counts toward today's quests (and the streak), paying what completes.
  void _qAdd(String kind, int n, int now, {bool max_ = false}) {
    _qRoll(now);
    _qCount[kind] = max_ ? max(_qCount[kind] ?? 0, n) : (_qCount[kind] ?? 0) + n;
    if (kind == 'feed') _fed = true;
    if (kind == 'play' && n > 0) _played = true;
    final name = (_petData['name'] as String?) ?? 'your cat';
    final today = _questsToday();
    for (final q in today) {
      if ((_qCount[q.$2] ?? 0) >= q.$3 && _qPaid.add(q.$1)) {
        _coins(10, 'Quest: ${q.$4.replaceAll('{name}', name)}', now, 'quest');
        _xp(10, now);
      }
    }
    if (today.every((q) => _qPaid.contains(q.$1)) && _qPaid.add('bonus')) _coins(15, 'All of today’s quests', now, 'quest');
    if (_fed && _played && _streakLast != _qDay) {
      final y = DateTime.parse(_qDay).subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
      _streakDays = _streakLast == y ? _streakDays + 1 : 1;
      _streakLast = _qDay;
      if (_streakDays == 7) _coins(30, '7-day care streak', now, 'streak');
      if (_streakDays == 30) _coins(100, '30-day care streak', now, 'streak');
    }
  }

  final _laserRounds = <String, int>{};
  String _laserDay = '';
  int _laserPlayed = 0;

  /// Why a laser round can't start (null = it can), like the laptop's game_block().
  String? _laserWhy() {
    final p = _petData;
    if (p['asleep'] == true) return 'asleep';
    if (p['mood'] == 'angry') return 'sulking';
    if (_pn('energy') < 25) return 'tired';
    return null;
  }

  int _levelFor(int xp) => _xpLevels.lastIndexWhere((t) => xp >= t) + 1;

  void _petEvent(String type, int coins, String text, int now, {int? level, String? unlock}) {
    final ev = ((_petData['events'] as List?) ?? []).cast<Json>().toList();
    final id = ev.fold<int>(0, (m, e) => max(m, (e['id'] as num).toInt())) + 1;
    ev.add({'id': id, 'type': type, 'coins': coins, 'text': text, 'at': now, 'level': ?level, 'unlock': ?unlock});
    _petData['events'] = ev.length > 20 ? ev.sublist(ev.length - 20) : ev;
  }

  void _coins(int n, String text, int now, [String type = 'coins']) {
    _petData['coins'] = ((_petData['coins'] as num?) ?? 0).toInt() + n;
    _petEvent(type, n, text, now);
  }

  void _xp(int n, int now) {
    final was = _levelFor(((_petData['xp'] as num?) ?? 0).toInt());
    _petData['xp'] = ((_petData['xp'] as num?) ?? 0).toInt() + n;
    final lvl = _levelFor((_petData['xp'] as num).toInt());
    for (var l = was + 1; l <= lvl; l++) {
      final unlock = _unlockAt.entries.where((e) => e.value == l).firstOrNull?.key;
      _petEvent('level', 0, 'Bond level $l', now, level: l, unlock: unlock);
    }
  }

  Json? _shopItem(String? id) {
    for (final g in _catalog.values) {
      for (final i in g) {
        if (i['id'] == id) return i;
      }
    }
    return null;
  }

  void _spend(int price) {
    final have = ((_petData['coins'] as num?) ?? 0).toInt();
    if (price > have) throw _PetRefused('Need ${price - have} more coins');
    _petData['coins'] = have - price;
  }

  double _pn(String k) => ((_petData[k] as num?) ?? 0).toDouble();

  void _petAdd(String k, double v) => _petData[k] = (_pn(k) + v).clamp(0.0, 100.0);

  void _petLog(String text, int now) {
    final d = ((_petData['diary'] as List?) ?? []).cast<Json>().toList()..insert(0, {'at': now, 'text': text});
    _petData['diary'] = d.take(6).toList();
  }

  void _petPublish(int now) {
    final p = _petData;
    _petGame(p);
    final xp = (p['xp'] as num).toInt();
    final level = _levelFor(xp).clamp(1, 10);
    final base = _xpLevels[level - 1], next = level < 10 ? _xpLevels[level] - base : null;
    p['level_xp'] = xp - base;
    p['next_xp'] = next;
    p['bond'] = ((level - 1) * 10 + (next == null ? 9.9 : (xp - base) / next * 10)).toDouble();
    p['unlocked'] = [for (final e in _unlockAt.entries) if (level >= e.value) e.key];
    final quiet = now - ((p['last_touch'] as int?) ?? now) > 20 * 60000;
    p['level'] = level;
    p['bond_name'] = _bondNames[level - 1];
    final was = p['mood'];
    p['mood'] = p['asleep'] == true
        ? 'sleepy'
        : _pn('annoy') > 50 || _pn('hunger') >= 97
            ? 'angry'
            : _pn('hunger') > 70
                ? 'hungry'
                : _pn('energy') < 22
                    ? 'sleepy'
                    : _pn('fun') < 16 && quiet
                        ? 'sad'
                        : now < ((p['happy_until'] as int?) ?? 0)
                            ? 'happy'
                            : _pn('fun') < 52 && _pn('energy') > 40
                                ? 'playful'
                                : 'content';
    if (p['mood'] == 'hungry' && was != 'hungry') p['beg_since'] = now;
    final why = _laserWhy();
    p['laser'] = {...((p['laser'] as Json?) ?? const {}), 'can_start': why == null, 'why': why};
    _qRoll(now);
    final name = (p['name'] as String?) ?? 'your cat';
    final midnight = DateTime.parse(_qDay).add(const Duration(days: 1)).subtract(Duration(days: _dayShift));
    p['quests'] = {
      'day': _qDay,
      'items': [
        for (final q in _questsToday())
          {'id': q.$1, 'text': q.$4.replaceAll('{name}', name), 'goal': q.$3,
            'progress': min(_qCount[q.$2] ?? 0, q.$3), 'done': (_qCount[q.$2] ?? 0) >= q.$3},
      ],
      'bonus_done': _qPaid.contains('bonus'),
      'resets_at': midnight.millisecondsSinceEpoch,
    };
    final nextReward = [7, 30].where((d) => d > _streakDays).firstOrNull;
    p['streak'] = {'days': _streakDays, 'today_fed': _fed, 'today_played': _played,
      'next': nextReward == null ? null : {'days': nextReward, 'coins': nextReward == 7 ? 30 : 100}};
    store.ingest('pet', p);
  }

  void _petDrift(double s) {
    final p = _data['pet'];
    if (p == null) return;
    final asleep = p['asleep'] == true;
    _petAdd('hunger', (asleep ? .00233 : .007) * s);
    _petAdd('energy', (asleep ? .075 : -.00333) * s);
    _petAdd('fun', (asleep ? -.00133 : -.00667) * s);
    _petAdd('annoy', -.087 * s);
    if (_pn('hunger') >= 97 && _pn('annoy') < 62) p['annoy'] = 62.0;
    if (asleep && _pn('energy') >= 100) p['asleep'] = false;
    _petPublish(DateTime.now().millisecondsSinceEpoch);
  }

  Json _pet(String action, Map<String, dynamic> params, int now) {
    final p = _petData;
    var out = <String, dynamic>{};
    void touch() => p['last_touch'] = now;
    switch (action) {
      case 'pet.feed':
        if (p['bowl'] == null) {
          final food = (params['food'] as String?) ?? 'kibble';
          _spend(((_shopItem(food)?['price'] as num?) ?? 0).toInt());
          p['bowl'] = {'id': ++_petIds, 'at': now, 'food': food};
        }
        out = {'bowl': (p['bowl'] as Json)['id']};
      case 'pet.treat':
        final t = ((p['treats'] as List?) ?? []).cast<Json>().toList();
        if (t.length < 5) t.add({'id': ++_petIds, 'at': now});
        p['treats'] = t;
        out = {'treat': t.last['id']};
        touch();
      case 'pet.ate':
        var applied = false;
        if (params['bowl'] != null && (p['bowl'] as Json?)?['id'] == params['bowl']) {
          final food = ((p['bowl'] as Json)['food'] as String?) ?? 'kibble';
          p['bowl'] = null;
          p['hunger'] = 3.0;
          _xp(_foodXp[food] ?? 4, now);
          final day = DateTime.fromMillisecondsSinceEpoch(now).toIso8601String().substring(0, 10);
          if (_feedDay != day) {
            _feedDay = day;
            _coins(3, 'First meal of the day', now);
          }
          _petAdd('fun', 10);
          _petAdd('annoy', -60);
          p['beg_since'] = 0;
          p['happy_until'] = now + 5 * 60000;
          _petLog('Ate a full bowl', now);
          applied = true;
          _qAdd('feed', 1, now);
        }
        final t = ((p['treats'] as List?) ?? []).cast<Json>().toList();
        if (params['treat'] != null && t.any((x) => x['id'] == params['treat'])) {
          p['treats'] = t.where((x) => x['id'] != params['treat']).toList();
          _petAdd('hunger', -12);
          _xp(2, now);
          _petAdd('fun', 6);
          _petAdd('annoy', -35);
          _petLog('Ate a treat', now);
          applied = true;
          _qAdd('treat', 1, now);
        }
        out = {'applied': applied};
      case 'pet.event':
        switch (params['kind']) {
          case 'stroke':
            _xp(1, now);
            _qAdd('pet', 1, now);
            _petAdd('fun', 3);
            _petAdd('annoy', -4);
            p['happy_until'] = max((p['happy_until'] as int?) ?? 0, now + 60000);
            if (params['first'] == true) _petLog('Got some pets', now);
          case 'hiss':
            _petAdd('annoy', 6); // bond never goes down
          case 'overstim':
            _petAdd('annoy', 66);
            _petLog('Got overstimulated', now);
          case 'woken':
            p['asleep'] = false;
            _petAdd('annoy', params['gentle'] == true ? 10 : 56);
            _petLog('Was woken up', now);
          case 'picked':
            _petAdd('annoy', 70);
            _petLog('Was picked up too many times', now);
          case 'landed':
            _petAdd('annoy', 14);
          case 'sleep':
            if (p['asleep'] != true) {
              _petLog(params['warm'] == true ? 'Fell asleep on the warm laptop card' : 'Curled up for a nap', now);
            }
            p['asleep'] = true;
          case 'wake':
            p['asleep'] = false;
          case 'play':
            _petAdd('fun', ((params['fun'] as num?) ?? 0).toDouble().clamp(0, 30));
            _qAdd('play', ((params['secs'] as num?) ?? 0).toInt().clamp(0, 600), now);
          case 'laser':
            _petLog('Chased the laser dot', now);
        }
        if (params['kind'] != 'sleep' && params['kind'] != 'wake') touch();
      case 'pet.mood':
        p
          ..['hunger'] = 22.0
          ..['energy'] = 80.0
          ..['fun'] = 66.0
          ..['annoy'] = 0.0
          ..['happy_until'] = 0
          ..['beg_since'] = 0
          ..['asleep'] = false;
        touch();
        switch (params['mood']) {
          case 'happy':
            p['happy_until'] = now + 120000;
          case 'playful':
            p['fun'] = 30.0;
            p['energy'] = 95.0;
          case 'hungry':
            p['hunger'] = 82.0;
          case 'sleepy':
            p['energy'] = 10.0;
          case 'sad':
            p['fun'] = 4.0;
            p['last_touch'] = now - 30 * 60000;
          case 'angry':
            p['annoy'] = 80.0;
        }
      case 'pet.nap':
        p['energy'] = min(_pn('energy'), 12.0);
        p['annoy'] = 0.0;
        touch();
      case 'pet.buy':
        final it = _shopItem(params['item'] as String?);
        final owned = ((p['owned'] as List?) ?? []).cast<String>().toList();
        if (it == null || _catalog['food']!.contains(it)) throw _PetRefused('That isn’t in the shop');
        if (owned.contains(it['id'])) throw _PetRefused('Already yours');
        _spend((it['price'] as num).toInt());
        p['owned'] = [...owned, it['id'] as String];
        out = {'coins': p['coins']};
      case 'pet.wear':
        final id = params['item'] as String?;
        if (id != null && !((p['owned'] as List?) ?? []).contains(id)) throw _PetRefused('Buy it first');
        p['wearing'] = id;
      case 'pet.place' || 'pet.unplace':
        final surface = (params['surface'] as String?) ?? 'phone', item = params['item'] as String?;
        final all = Map<String, dynamic>.from((p['placements'] as Json?) ?? {});
        final list = ((all[surface] as List?) ?? []).cast<Json>().where((x) => x['item'] != item).toList();
        if (action == 'pet.place') {
          if (!((p['owned'] as List?) ?? []).contains(item)) throw _PetRefused('Buy it first');
          list.add({'item': item, 'page': params['page'], 'card': params['card'], 'fx': params['fx']});
        }
        all[surface] = list;
        p['placements'] = all;
      case 'pet.earn':
        final id = '${params['id']}';
        var paid = 0;
        if (params['kind'] == 'focus' && _paidFocus.add(id) && _paidFocus.length <= 8) {
          paid = 10;
          _coins(10, 'Focus session', now);
        }
        if (params['kind'] == 'focus') _qAdd('focus', 1, now);
        out = {'paid': paid};
      case 'pet.gift.claim':
        final g = p['gift_ready'];
        if (g == null) throw _PetRefused('No gift right now');
        p['gift_ready'] = null;
        final n = g == 'golden' ? 25 : 1 + _r.nextInt(5);
        _coins(n, g == 'golden' ? 'Golden gift' : 'A gift from ${p['name']}', now, 'gift');
        out = {'coins': n};
      case 'pet.highfive':
        _xp(1, now);
      case 'pet.game.start':
        final why = _laserWhy();
        if (why != null) throw _PetRefused(const {'asleep': 'Asleep', 'sulking': 'Sulking', 'tired': 'Too tired'}[why]!, 'busy');
        _petAdd('energy', -12);
        touch();
        _petLog('Chased the laser dot', now);
        final id = 'demo${++_petIds}';
        _laserRounds[id] = now;
        out = {'round': id, 'seconds': 30};
      case 'pet.game.finish':
        final started = _laserRounds.remove(params['round']);
        if (started == null) throw _PetRefused('That round is over');
        final score = ((params['score'] as num?) ?? 0).toInt().clamp(0, 60);
        final l = Map<String, dynamic>.from((p['laser'] as Json?) ?? {});
        final day = DateTime.fromMillisecondsSinceEpoch(now).toIso8601String().substring(0, 10);
        if (_laserDay != day) {
          _laserDay = day;
          _laserPlayed = 0;
        }
        final paidRound = _laserPlayed < 3;
        _laserPlayed++;
        final coins = paidRound ? min(score ~/ 2, 10) : 0;
        if (coins > 0) _coins(coins, 'Laser chase: $score points', now);
        final best = ((l['best'] as num?) ?? 0).toInt();
        l['best'] = max(best, score);
        l['paid_today'] = min(_laserPlayed, 3);
        p['laser'] = l;
        _xp(3, now);
        _petAdd('fun', 20);
        _qAdd('laser', score, now, max_: true);
        _qAdd('play', 30, now);
        out = {'coins': coins, 'score': score, 'best': l['best'], 'new_best': score > best, 'paid_round': paidRound};
      case 'pet.debug':
        switch (params['op']) {
          case 'focus':
            _coins(10, 'Focus session', now);
            _qAdd('focus', 1, now);
          case 'commit':
            _coins(2, 'Commit', now);
          case 'print':
            _coins(15, '3D print finished', now);
          case 'coins':
            _coins(((params['n'] as num?) ?? 50).toInt(), 'Test coins', now);
          case 'level':
            final l = ((params['n'] as num?) ?? 1).toInt().clamp(1, 10);
            final want = _xpLevels[l - 1];
            final xp = ((p['xp'] as num?) ?? 0).toInt();
            if (want > xp) _xp(want - xp, now);
          case 'day':
            _dayShift++;
            p['gift_ready'] = _levelFor(((p['xp'] as num?) ?? 0).toInt()) >= 4 ? 'daily' : null;
        }
      case 'pet.settings':
        final s = Map<String, dynamic>.from((p['settings'] as Json?) ?? {});
        for (final e in params.entries) {
          if (e.key == 'name') {
            final n = (e.value as String).trim();
            p['name'] = n.length > 14 ? n.substring(0, 14) : n;
          } else {
            s[e.key] = e.value;
          }
        }
        p['settings'] = s;
    }
    _petPublish(now);
    return out;
  }
}

class _PetRefused implements Exception {
  _PetRefused(this.message, [this.code = 'bad_request']);
  final String message, code;
}

const _timeKeys = {
  'position_at', 'resets_at', 'updated_at', 'online_since', 'last_drop', 'at', 'session_start', 'start', 'end',
  'fetched_at', 'ts',
  'last_seen', 'updated', 'down_since', 'session_expires', // hotspot
  'happy_until', 'last_touch', 'beg_since', // pet
  'anchor_ms', // media.beat
  'created_at', 'expires_at', // claude.ask
  'check_in', 'synced_at', // zoho
  'power_at', 'cut_since', // house
};

/// Fixtures were captured at [generatedAt]; shift every epoch-ms timestamp so the data
/// looks current (resets in 2h 12m, next event in 25 min, ...).
void rebaseFixtures(Map<String, Json> data, int? generatedAt, DateTime now) {
  if (generatedAt == null) return;
  final delta = now.millisecondsSinceEpoch - generatedAt;
  // Zoho's due dates are calendar days ("2026-12-18"): they move by whole days.
  final then = DateTime.fromMillisecondsSinceEpoch(generatedAt);
  final days = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
  for (final t in ((data['zoho']?['tickets'] as List?) ?? const []).cast<Json>()) {
    final due = t['due'] is String ? DateTime.tryParse(t['due'] as String) : null;
    if (due != null) {
      final d = DateTime.utc(due.year, due.month, due.day + days);
      t['due'] = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
  }
  void walk(Object? o) {
    if (o is Map<String, dynamic>) {
      for (final k in o.keys.toList()) {
        final v = o[k];
        if (_timeKeys.contains(k) && v is int && v > 1000000000000) {
          o[k] = v + delta;
        } else {
          walk(v);
        }
      }
    } else if (o is List) {
      o.forEach(walk);
    }
  }

  data.values.forEach(walk);
}
