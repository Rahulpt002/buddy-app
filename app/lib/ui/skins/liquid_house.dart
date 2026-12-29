// Liquid's House page: the Wi-Fi (router) battery and the LED bulb's battery at home, the main
// Homeflix phone (swipe up for the others), what is downloading, and the next Homeflix phone in
// short. Everything is read-only
// and comes from the laptop's `house` topic; whatever is offline keeps its last known values,
// shown without colour.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/settings.dart';
import '../fmt.dart';
import '../icons.dart';
import '../pages/kit.dart';
import '../widgets/common.dart';
import 'liquid_kit.dart';

const _gap = 11.0;

/// The page's subtitle: the most important thing to know right now.
String houseHeadline(HouseData? d) {
  if (d == null) return 'Power and Homeflix';
  final main = d.nodes.firstOrNull;
  final powerAway = d.powerSet && !d.powerOnline, mainAway = main != null && !main.online;
  if (powerAway && (mainAway || main == null)) return 'Home is offline';
  if (d.powerOnline && d.mains == false) return 'Power is out at home';
  if (mainAway) return '${main.name} is offline';
  if (powerAway) return 'The battery monitor is offline';
  if (main != null && main.jellyfin == false) return 'Jellyfin isn\'t answering';
  return 'Everything is running';
}

/// Minutes as "1 h 40 min", "42 min".
String houseMins(int m) => m < 60 ? '$m min' : (m % 60 == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h ${m % 60} min');

/// Disk sizes as phones show them: 1 GB = 1000 MB.
String houseGb(num b) => b >= 1e12
    ? '${(b / 1e12).toStringAsFixed(1)} TB'
    : b >= 1e10
        ? '${(b / 1e9).round()} GB'
        : b >= 1e8
            ? '${(b / 1e9).toStringAsFixed(1)} GB'
            : '${(b / 1e6).round()} MB';

class LqHousePage extends ConsumerStatefulWidget {
  const LqHousePage({super.key});

  @override
  ConsumerState<LqHousePage> createState() => _LqHousePageState();
}

class _LqHousePageState extends ConsumerState<LqHousePage> {
  /// The big card shows one Homeflix phone; swiping up brings the next one.
  final _phones = PageController();
  int _phone = 0;

  @override
  void dispose() {
    _phones.dispose();
    super.dispose();
  }

  void _showPhone(int i) =>
      _phones.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final d = topicData<HouseData>(ref, 'house')!;
    final h24 = ref.watch(settingsProvider.select((s) => s.clock24));
    final f = ref.watch(settingsProvider.select((s) => s.fahrenheit));
    final n = d.nodes.length;
    // The small card: the phone that comes after the one on the big card.
    final next = n < 2 ? null : (_phone.clamp(0, n - 1) + 1) % n;
    return Ticker(
      period: const Duration(seconds: 10),
      builder: (context, now) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 280,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 150, child: _pack(d, now, h24)),
            const SizedBox(height: _gap),
            Expanded(flex: 104, child: _bulb(d, now, h24)),
          ]),
        ),
        const SizedBox(width: _gap),
        Expanded(flex: 402, child: n == 0 ? _noHomeflix() : _homeflixPhones(d.nodes, now, h24, f)),
        const SizedBox(width: _gap),
        Expanded(
          flex: 290,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 158, child: _downloads(d)),
            if (next != null) ...[
              const SizedBox(height: _gap),
              Expanded(flex: 100, child: _second(d.nodes[next], now, h24, f, () => _showPhone(next))),
            ],
          ]),
        ),
      ]),
    );
  }

  // ---------------------------------------------------------------- batteries

  Widget _pack(HouseData d, DateTime now, bool h24) {
    final b = d.pack;
    if (b == null) return _emptyBattery('Wi-Fi battery', d);
    final on = d.powerOnline;
    final c = _batteryColor(b, on);
    final (big, small) = _eta(b, d, now, h24);
    final (icon, line, lineColor) = switch (d.mains) {
      _ when !on => ('off', d.mains == false ? 'Power was out when last seen' : 'The battery monitor is offline', lqRed),
      false => ('bolt', d.cutSince == null ? 'The power is out' : 'Power cut since ${_when(d.cutSince!, now, h24)}', lqGold),
      true => ('usb', 'Mains power is on', lqMint),
      null => ('usb', 'Mains power unknown', lqMu),
    };
    return LqCard(
      child: _Fit(height: 150, children: [
        _head('Wi-Fi battery', on ? _batteryState(b) : 'Offline', on ? c : lqRed),
        Row(children: [
          LqRing(
            value: (b.pct ?? 0) / 100,
            size: 84,
            color: c,
            child: Text(b.pct == null ? '—' : '${b.pct!.round()}%', style: lqN(21)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(big, style: lqN(18), maxLines: 1, softWrap: false, overflow: TextOverflow.fade),
              const SizedBox(height: 5),
              _mu(small),
              if (b.volts != null) _mu('${b.volts!.toStringAsFixed(1)} V'),
            ]),
          ),
        ]),
        _hair,
        Row(children: [
          DpIcon(icon, size: 15, color: lineColor),
          const SizedBox(width: 7),
          Expanded(child: _b(line)),
        ]),
      ]),
    );
  }

  Widget _bulb(HouseData d, DateTime now, bool h24) {
    final b = d.bulb;
    if (b == null) return _emptyBattery('LED bulb battery', d);
    final on = d.powerOnline;
    final c = _batteryColor(b, on);
    final (big, small) = _eta(b, d, now, h24);
    final when = !on || b.etaMin == null ? big : '$big $small';
    return LqCard(
      child: _Fit(height: 94, children: [
        _head('LED bulb battery', on ? _batteryState(b) : 'Offline', on ? c : lqRed),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          lqBig(b.pct == null ? '—' : '${b.pct!.round()}', 27, unit: '%'),
          const SizedBox(width: 10),
          Expanded(child: Align(alignment: Alignment.centerRight, child: _b(on ? when : 'Last seen $big'))),
        ]),
        LqBar(value: (b.pct ?? 0) / 100, color: c, height: 7),
        _mu(b.volts == null ? 'Its own battery, separate from the Wi-Fi one' : '${b.volts!.toStringAsFixed(2)} V'),
      ]),
    );
  }

  Widget _emptyBattery(String name, HouseData d) => LqCard(
        child: _Fit(height: 80, children: [
          lqLab(name),
          Text(d.powerOnline ? 'Not reporting' : 'No reading yet', style: lqT(16, w: FontWeight.w700)),
          _mu(d.powerSet ? 'It shows up with the next reading.' : 'Add your battery page on the laptop.'),
        ]),
      );

  static Color _batteryColor(HouseBattery b, bool online) => !online
      ? lqFa
      : (b.pct ?? 100) <= 15 && b.state == 'battery'
          ? lqRed
          : b.state == 'battery'
              ? lqGold
              : lqMint;

  static String _batteryState(HouseBattery b) => switch (b.state) {
        'charging' => 'Charging',
        'battery' => 'On battery',
        'full' => 'Full',
        _ => 'Steady',
      };

  /// The large and the small line beside a battery.
  static (String, String) _eta(HouseBattery b, HouseData d, DateTime now, bool h24) {
    if (!d.powerOnline) return (d.powerAt == null ? 'Unknown' : _when(d.powerAt!, now, h24), 'last reading');
    final m = b.etaMin;
    if (m != null) return (houseMins(m), b.state == 'charging' ? 'until full' : 'left');
    return switch (b.state) {
      'full' => ('Full', 'nothing to charge'),
      'charging' || 'battery' => ('Measuring', 'time follows shortly'),
      _ => ('Steady', 'not charging or draining'),
    };
  }

  // ---------------------------------------------------------------- Homeflix

  Widget _homeflixPhones(List<HouseNode> nodes, DateTime now, bool h24, bool f) {
    if (nodes.length == 1) return _homeflix(nodes.first, now, h24, f);
    final at = _phone.clamp(0, nodes.length - 1);
    return Stack(fit: StackFit.expand, children: [
      ClipRect(
        clipper: const _CardClip(),
        child: PageView.builder(
          controller: _phones,
          scrollDirection: Axis.vertical,
          clipBehavior: Clip.none,
          itemCount: nodes.length,
          onPageChanged: (i) => setState(() => _phone = i),
          itemBuilder: (context, i) => _homeflix(nodes[i], now, h24, f),
        ),
      ),
      // Which phone this is, and that there are more above or below.
      Positioned(
        right: 6,
        top: 0,
        bottom: 0,
        child: IgnorePointer(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < nodes.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 4,
                height: i == at ? 16 : 4,
                margin: const EdgeInsets.symmetric(vertical: 2.5),
                decoration: BoxDecoration(color: i == at ? lqTx : lqFa, borderRadius: BorderRadius.circular(99)),
              ),
          ]),
        ),
      ),
    ]);
  }

  Widget _homeflix(HouseNode n, DateTime now, bool h24, bool f) {
    final on = n.online;
    final seen = n.lastSeen;
    Widget svc(String name, bool? ok, String good) => Expanded(
          child: Row(children: [
            _dot(!on || ok == false ? lqRed : ok == null ? lqFa : lqGreen),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: lqT(12.5, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                _mu(!on ? 'No answer' : ok == null ? 'Unknown' : ok ? good : 'Not running'),
              ]),
            ),
          ]),
        );
    final was = !on;
    final t = n.tempC;
    final total = n.storageTotal, free = n.storageFree;
    return LqCard(
      child: _Fit(height: 262, children: [
        _head(n.name, on ? 'Online' : 'Offline', on ? lqGreen : lqRed, sub: n.model),
        if (n.problem != null)
          _mu('${n.problem}. Check [house] in the laptop\'s settings file.', lines: 2)
        else
          Row(children: [
            svc('Homeflix', true, 'Running'),
            svc('Jellyfin', n.jellyfin, 'Running'),
            svc('Tailscale', n.tailscale, 'Connected'),
          ]),
        _hair,
        Row(children: [
          _stat('thermo', 'Temperature', t == null || was ? null : '${temp(t, f)}°${f ? 'F' : 'C'}',
              t == null ? '' : was ? 'Was ${temp(t, f)}°' : t >= 45 ? 'Hot' : t >= 40 ? 'Warm' : 'Normal'),
          _stat('phone', 'Phone battery', n.batteryPct == null || was ? null : '${n.batteryPct!.round()}%',
              n.batteryPct == null
                  ? ''
                  : was
                      ? 'Was ${n.batteryPct!.round()}%'
                      : n.charging == null ? '' : n.charging! ? 'On the charger' : 'On battery'),
        ]),
        Row(children: [
          _speed(n),
          was
              ? _stat('clock', 'Last seen', seen == null ? null : _when(seen, now, h24),
                  seen == null ? 'Not yet' : ago(now.difference(seen)))
              : _stat('clock', 'Running for', n.uptimeS == null ? null : durLong(Duration(seconds: n.uptimeS!)),
                  'Since Homeflix started'),
        ]),
        _hair,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            _b('Storage'),
            const Spacer(),
            Text(total == null || free == null ? 'Unknown' : '${houseGb(free)} free of ${houseGb(total)}',
                style: lqT(12, w: FontWeight.w600)),
          ]),
          const SizedBox(height: 6),
          LqBar(
            value: total == null || free == null || total == 0 ? 0 : 1 - free / total,
            color: was ? lqFa : free != null && free < 10e9 ? lqGold : lqCyan,
            height: 7,
          ),
          const SizedBox(height: 5),
          _mu([
            if (n.films != null) '${n.films} ${n.films == 1 ? 'film' : 'films'}',
            if (n.mediaBytes != null) '${houseGb(n.mediaBytes!)} of films and shows',
            if (was) 'when last seen',
          ].join(', ')),
        ]),
      ]),
    );
  }

  Widget _speed(HouseNode n) {
    final down = n.downBps, up = n.upBps;
    if (!n.online || down == null || up == null) {
      return _stat('wifi', 'Network speed', null, n.online ? 'Measuring' : 'No connection');
    }
    final (dv, du) = rate(down);
    final (uv, uu) = rate(up);
    Widget part(String icon, Color c, String v, String u) => Row(mainAxisSize: MainAxisSize.min, children: [
          DpIcon(icon, size: 13, color: c, stroke: 2.4),
          const SizedBox(width: 3),
          Text(v, style: lqN(17)),
          const SizedBox(width: 3),
          Text(u, style: lqT(10.5, w: FontWeight.w600, c: lqMu)),
        ]);
    return _stat(
      'wifi',
      n.netWholePhone ? 'Network speed' : 'Download speed',
      '',
      n.netWholePhone ? 'Down and up' : 'Downloads only',
      child: Row(children: [part('down', lqCyan, dv, du), const SizedBox(width: 10), part('up', lqMint, uv, uu)]),
    );
  }

  /// One number with its label and a line under it; null = nothing to show.
  Widget _stat(String icon, String label, String? value, String sub, {Widget? child}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            DpIcon(icon, size: 14, color: lqMu),
            const SizedBox(width: 5),
            Expanded(child: lqLabS(label)),
          ]),
          const SizedBox(height: 3),
          Container(
            height: 22,
            padding: const EdgeInsets.only(right: 12),
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: child ?? Text(value ?? 'No data', style: lqN(value == null ? 16 : 20)),
            ),
          ),
          _mu(sub),
        ]),
      );

  Widget _noHomeflix() => LqCard(
        child: _Fit(height: 90, children: [
          lqLab('Homeflix'),
          Text('Not set up', style: lqT(18, w: FontWeight.w700)),
          _mu('Add your Homeflix phones under [house] on the laptop.', lines: 2),
        ]),
      );

  // ---------------------------------------------------------------- downloads

  Widget _downloads(HouseData d) {
    final live = [for (final n in d.nodes) if (n.online) n];
    if (live.isEmpty) {
      return LqCard(
        child: _Fit(height: 110, children: [
          _head('Downloads', 'Unknown', lqFa),
          Text('Homeflix is offline', style: lqT(15, w: FontWeight.w700)),
          _mu('Downloads carry on when it is back.', lines: 2),
        ]),
      );
    }
    final all = [for (final n in live) for (final t in n.downloads) (n, t)]
      ..sort((a, b) => (a.$2.running ? 0 : 1).compareTo(b.$2.running ? 0 : 1));
    if (all.isEmpty && !d.nodes.first.online) {
      return LqCard(
        child: _Fit(height: 110, children: [
          _head('Downloads', 'Unknown', lqFa),
          Text('${d.nodes.first.name} is offline', style: lqT(15, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          _mu('Its downloads carry on when it is back. Nothing is downloading on ${live.first.name}.', lines: 3),
        ]),
      );
    }
    if (all.isEmpty) {
      return LqCard(
        child: _Fit(height: 110, children: [
          _head('Downloads', live.any((n) => n.downloader == false) ? 'Not running' : 'Idle',
              live.any((n) => n.downloader == false) ? lqRed : lqFa),
          Text('Nothing is downloading', style: lqT(15, w: FontWeight.w700)),
          _mu('Films you add in Homeflix show up here.', lines: 2),
        ]),
      );
    }
    final running = all.where((x) => x.$2.running).length;
    final (node, t) = all.first;
    final rest = all.skip(1).toList();
    final shown = rest.length > 2 ? 1 : rest.length;
    // Which phone it's on, only when that isn't the main one.
    String title((HouseNode, HouseDownload) x) =>
        identical(x.$1, d.nodes.first) ? x.$2.name : '${x.$2.name} (${x.$1.name})';
    final (v, u) = rate(t.downBps);
    return LqCard(
      child: _Fit(height: 150, children: [
        _head('Downloads', running == 0 ? '${all.length} waiting' : '$running now${rest.isEmpty || all.length == running ? '' : ', ${all.length - running} waiting'}',
            running == 0 ? lqFa : lqCyan),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(title((node, t)), style: lqT(13.5, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Text('${t.pct.floor()}%', style: lqN(18)),
          ]),
          const SizedBox(height: 7),
          LqBar(value: t.pct / 100, color: t.running ? lqCyan : lqFa, height: 7),
          const SizedBox(height: 5),
          Row(children: [
            Expanded(child: _mu(t.size == 0 ? 'Getting details' : '${houseGb(t.size - t.left)} of ${houseGb(t.size)}')),
            _mu(t.running
                ? '$v $u${t.etaS == null ? '' : ', ${houseMins((t.etaS! / 60).ceil())} left'}'
                : _dlState(t)),
          ]),
        ]),
        if (rest.isNotEmpty) ...[
          _hair,
          Column(children: [
            for (final x in rest.take(shown)) _row(title(x), _dlState(x.$2)),
            if (rest.length > shown) _row('${rest.length - shown} more', ''),
          ]),
        ],
      ]),
    );
  }

  static String _dlState(HouseDownload t) => switch (t.state) {
        'downloading' => '${t.pct.floor()}%',
        'paused' => 'Paused',
        'checking' => 'Checking',
        _ => 'Waiting',
      };

  Widget _row(String l, String r) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(l, style: lqT(12.5), maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          _mu(r),
        ]),
      );

  // ---------------------------------------------------------------- the next phone

  /// The next phone in short; a tap brings it to the big card.
  Widget _second(HouseNode n, DateTime now, bool h24, bool f, VoidCallback onTap) {
    final on = n.online;
    Widget cell(String v, String l) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v, style: lqN(17, c: on ? lqTx : lqMu), maxLines: 1, softWrap: false),
            const SizedBox(height: 4),
            _mu(l),
          ]),
        );
    final active = n.downloads.where((t) => t.running).length;
    return LqCard(
      onTap: onTap,
      child: _Fit(height: 88, children: [
        _head(n.name, on ? 'Online' : 'Offline', on ? lqGreen : lqRed, sub: n.model),
        Row(children: [
          cell(n.tempC == null ? '—' : '${temp(n.tempC!, f)}°', 'Temperature'),
          cell(n.batteryPct == null ? '—' : '${n.batteryPct!.round()}%', n.charging == true && on ? 'On charger' : 'Battery'),
          cell(n.storageFree == null ? '—' : houseGb(n.storageFree!), 'Free'),
        ]),
        _mu(!on
            ? n.problem ?? (n.lastSeen == null ? 'Not seen yet' : 'Last seen ${_when(n.lastSeen!, now, h24)}')
            : n.jellyfin == false
                ? 'Jellyfin isn\'t answering'
                : '${n.tailscale == true ? 'Tailscale connected' : 'Tailscale off'}, ${active == 0 ? 'no downloads' : '$active downloading'}'),
      ]),
    );
  }

  // ---------------------------------------------------------------- small pieces

  /// "10:40", or with the day when that wasn't today.
  static String _when(DateTime t, DateTime now, bool h24) =>
      (t.year, t.month, t.day) == (now.year, now.month, now.day)
          ? clockFull(t, h24: h24)
          : '${weekday3(t)} ${clockFull(t, h24: h24)}';

  Widget _head(String title, String state, Color c, {String? sub}) => Row(children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: title, style: lqT(13, w: FontWeight.w600)),
              if (sub != null) TextSpan(text: '  $sub', style: lqT(11.5, c: lqMu)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        _dot(c),
        const SizedBox(width: 6),
        Text(state, style: lqT(12, w: FontWeight.w600)),
      ]);

  Widget _mu(String s, {int lines = 1}) =>
      Text(s, style: lqT(11.5, c: lqMu, h: 1.25), maxLines: lines, overflow: TextOverflow.ellipsis);
  Widget _b(String s) => Text(s, style: lqT(12, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis);
  Widget lqLabS(String s) =>
      Text(s, style: lqT(11.5, w: FontWeight.w600, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis);

  Widget _dot(Color c) => Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: c));
  static const _hair = SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: lqSep));
}

/// The card's own area, plus the shadow under it.
class _CardClip extends CustomClipper<Rect> {
  const _CardClip();
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, size.width, size.height + 5);
  @override
  bool shouldReclip(_CardClip old) => false;
}

/// Card content spread over the card's height. On a card lower than [height], everything
/// shrinks together instead of overflowing.
class _Fit extends StatelessWidget {
  const _Fit({required this.height, required this.children});
  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final s = (c.maxHeight / height).clamp(.4, 1.0);
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: c.maxWidth / s,
            height: c.maxHeight / s,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: children,
            ),
          ),
        );
      });
}
