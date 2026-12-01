import 'dart:async';
import 'dart:convert';
import 'dart:math';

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
    'system', 'network', 'claude', 'media', 'media.art', 'hotspot', 'slack', 'github',
    'shortcuts', 'calendar', 'headphones', 'pet',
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
    _data.forEach(store.ingest);
    _t = Timer.periodic(const Duration(seconds: 1), (_) => _step());
  }

  void stop() => _t?.cancel();

  void _rebase() => rebaseFixtures(_data, _generatedAt, DateTime.now());

  double _w(num v, double a, double lo, double hi) =>
      (v + (_r.nextDouble() - .5) * a).clamp(lo, hi).toDouble();

  void _step() {
    _tick++;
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
    if (_tick % 5 == 0) {
      _petDrift(5);
      for (final t in ['claude', 'media', 'hotspot', 'shortcuts']) {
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
      case 'pet.feed' || 'pet.treat' || 'pet.ate' || 'pet.event' || 'pet.mood' || 'pet.nap' || 'pet.settings':
        return ActionResult(true, result: _pet(action, params, now));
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

  double _pn(String k) => ((_petData[k] as num?) ?? 0).toDouble();

  void _petAdd(String k, double v) => _petData[k] = (_pn(k) + v).clamp(0.0, 100.0);

  void _petLog(String text, int now) {
    final d = ((_petData['diary'] as List?) ?? []).cast<Json>().toList()..insert(0, {'at': now, 'text': text});
    _petData['diary'] = d.take(6).toList();
  }

  void _petPublish(int now) {
    final p = _petData;
    final level = ((_pn('bond') / 10).floor() + 1).clamp(1, 10);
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
    _petAdd('bond', (_pn('hunger') > 90 ? -.002 : -.000133) * s);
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
        p['bowl'] ??= {'id': ++_petIds, 'at': now};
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
          p['bowl'] = null;
          p['hunger'] = 3.0;
          _petAdd('bond', now - ((p['beg_since'] as int?) ?? 0) > 30 * 60000 || p['beg_since'] == 0 ? 5 : 1);
          _petAdd('fun', 10);
          _petAdd('annoy', -60);
          p['beg_since'] = 0;
          p['happy_until'] = now + 5 * 60000;
          _petLog('Ate a full bowl', now);
          applied = true;
        }
        final t = ((p['treats'] as List?) ?? []).cast<Json>().toList();
        if (params['treat'] != null && t.any((x) => x['id'] == params['treat'])) {
          p['treats'] = t.where((x) => x['id'] != params['treat']).toList();
          _petAdd('hunger', -12);
          _petAdd('bond', 3);
          _petAdd('fun', 6);
          _petAdd('annoy', -35);
          _petLog('Ate a treat', now);
          applied = true;
        }
        out = {'applied': applied};
      case 'pet.event':
        switch (params['kind']) {
          case 'stroke':
            _petAdd('bond', 1.2);
            _petAdd('fun', 3);
            _petAdd('annoy', -4);
            p['happy_until'] = max((p['happy_until'] as int?) ?? 0, now + 60000);
            if (params['first'] == true) _petLog('Got some pets', now);
          case 'hiss':
            _petAdd('bond', -2);
            _petAdd('annoy', 6);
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

const _timeKeys = {
  'position_at', 'resets_at', 'updated_at', 'online_since', 'last_drop', 'at', 'session_start', 'start', 'end',
  'fetched_at', 'ts',
  'last_seen', 'updated', 'down_since', 'session_expires', // hotspot
  'happy_until', 'last_touch', 'beg_since', // pet
};

/// Fixtures were captured at [generatedAt]; shift every epoch-ms timestamp so the data
/// looks current (resets in 2h 12m, next event in 25 min, ...).
void rebaseFixtures(Map<String, Json> data, int? generatedAt, DateTime now) {
  if (generatedAt == null) return;
  final delta = now.millisecondsSinceEpoch - generatedAt;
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
