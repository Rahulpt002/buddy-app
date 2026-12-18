// Liquid (concept 16): the Zoho page (running timer, my day, In progress and To do tickets)
// and its card on Home. Layouts follow `ZOHO.page(false)` / `ZOHO.home(false)` in
// deskpanel-concept-16-liquid.html. Data: the `zoho` topic; the timer buttons send
// `zoho.start` / `zoho.toggle` / `zoho.stop` to the laptop.
//
// Changed from the concept at the user's request: In progress and To do are two tabs of one
// wide card (not two cards), and its tickets are grouped by project, each group collapsible
// (which ones are folded is remembered). Also not in the concept: tapping a ticket opens it in
// the card's place (`zoho.ticket` reads it from Zoho: description, people, dates) with its
// workflow's statuses to move it to (`zoho.status`) and an "Open in Zoho" button that opens its
// page in the laptop's browser (`zoho.open`); a Sync chip beside the tabs (`zoho.sync`); and a
// spinner in whichever button is waiting for the laptop's answer.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/conn/controller.dart';
import '../../core/data/topics.dart';
import '../../core/settings.dart';
import '../fmt.dart';
import '../icons.dart';
import '../pages/kit.dart';
import '../widgets/common.dart';
import 'liquid_kit.dart';

const _gap = 12.0;
const _logged = lqGold, _office = lqCyan; // the two bars: time logged, time in the office

/// "4h 10m" / "8h" / "42m".
String zohoDur(num minutes) {
  final m = minutes.round().clamp(0, 1 << 30);
  final h = m ~/ 60;
  return h == 0 ? '${m}m' : (m % 60 == 0 ? '${h}h' : '${h}h ${m % 60}m');
}

/// "0:42:17".
String zohoClock(int ms) {
  final s = (ms < 0 ? 0 : ms) ~/ 1000;
  return '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

Color _priority(String? p) => switch (p) {
      'high' => const Color(0xFFFF8A8A),
      'medium' => lqGold,
      'low' => lqCyan,
      _ => const Color(0x4DFFFFFF),
    };

/// "Running" / "Paused" / "No timer", with a dot that's green and breathing while it runs.
class _State extends StatelessWidget {
  const _State(this.timer);
  final ZohoTimer? timer;

  @override
  Widget build(BuildContext context) {
    final t = timer;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      t != null && t.running
          ? const _Pulse(child: _Dot(lqGreen, glow: true))
          : const _Dot(Color(0x66FFFFFF)),
      const SizedBox(width: 6),
      Text(t == null ? 'No timer' : (t.running ? 'Running' : 'Paused'), style: lqT(12, c: lqMu)),
    ]);
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.glow = false});
  final Color color;
  final bool glow;

  @override
  Widget build(BuildContext context) => Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: glow
              ? Border.all(color: color.withValues(alpha: .35), width: 2, strokeAlign: BorderSide.strokeAlignOutside)
              : null,
        ),
      );
}

/// `zpulse`: fades to 35% and back every 1.6 s.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});
  final Widget child;
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat(reverse: true);
  late final _fade = Tween<double>(begin: 1, end: .35).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _fade, child: widget.child);
}

/// A label, its value and a thin bar under them (Home: stacked; the page: on one line).
Widget _stat(String label, String value, double frac, Color color) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: lqT(11, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(value, style: lqN(15, w: FontWeight.w700).copyWith(height: 1.15), maxLines: 1, softWrap: false),
        const SizedBox(height: 3),
        LqBar(value: frac, color: color, height: 4),
      ],
    );

// ------------------------------------------------------------------ Home card

/// Home's Zoho card, next to the clock: the timer, its ticket, and today's two totals. Opens
/// the Zoho page.
class LqZohoHomeCard extends ConsumerWidget {
  const LqZohoHomeCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final z = topicData<ZohoData>(ref, 'zoho');
    final skew = ref.read(agentProvider.notifier).clockSkewMs;
    if (z == null) {
      // not set up on the laptop, or nothing has arrived yet
      final waiting = ref.watch(topicProvider('zoho')) == null;
      return LqCard(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          lqLab('Zoho timer'),
          const SizedBox(height: 4),
          Opacity(opacity: .45, child: lqBig('0:00:00', 36)),
          const Spacer(),
          Text(waiting ? 'Waiting for your laptop' : 'Zoho isn\'t connected yet',
              style: lqT(12, c: lqMu), maxLines: 2, overflow: TextOverflow.ellipsis),
        ]),
      );
    }
    final t = z.current;
    return LqCard(
      onTap: onTap,
      child: Ticker(
        period: const Duration(seconds: 1),
        builder: (context, now) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: lqLab('Zoho timer')), _State(z.timer)]),
          const SizedBox(height: 4),
          // The timer takes the height that's left (36 px at the design size) and shrinks on
          // a shorter card.
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topLeft,
                  child: Opacity(
                    opacity: t == null ? .45 : 1,
                    child: lqBig(zohoClock(z.timer?.elapsedNow(now, skewMs: skew) ?? 0), 36),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text.rich(
                t == null
                    ? TextSpan(text: 'Pick a ticket to start', style: lqT(12, c: lqMu))
                    : TextSpan(children: [
                        TextSpan(text: t.key, style: lqT(12, w: FontWeight.w700)),
                        TextSpan(text: ' ${t.title}', style: lqT(12, c: lqMu)),
                      ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          const SizedBox(height: 4),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: _stat('Logged today', zohoDur(z.loggedMin(now, skewMs: skew)),
                  z.loggedMin(now, skewMs: skew) / z.targetMin, _logged),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _stat('In office', z.hasOffice ? zohoDur(z.officeMin(now, skewMs: skew)) : '—',
                  z.officeMin(now, skewMs: skew) / z.shiftMin, _office),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ spinner

/// A small turning arc: something is on its way to or from the laptop.
class LqSpin extends StatefulWidget {
  const LqSpin({super.key, this.size = 14, this.color = lqTx});
  final double size;
  final Color color;
  @override
  State<LqSpin> createState() => _LqSpinState();
}

class _LqSpinState extends State<LqSpin> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(painter: _SpinPainter(_c.value, widget.color)),
        ),
      );
}

class _SpinPainter extends CustomPainter {
  _SpinPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.shortestSide * .14;
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: size.shortestSide / 2 - w / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = color.withValues(alpha: .25));
    canvas.drawArc(r, t * math.pi * 2, math.pi * .9, false, p..color = color);
  }

  @override
  bool shouldRepaint(_SpinPainter o) => o.t != t || o.color != color;
}

// ------------------------------------------------------------------ the page

/// The Zoho page: the running timer over "My day" on the left; on the right one card with an
/// In progress and a To do tab, its tickets grouped by project. Tapping a ticket opens it there.
class LqZohoPage extends ConsumerStatefulWidget {
  const LqZohoPage({super.key});
  @override
  ConsumerState<LqZohoPage> createState() => _ZohoPageState();
}

class _ZohoPageState extends ConsumerState<LqZohoPage> {
  /// The button waiting for the laptop: `start:<ticket>`, `toggle`, `stop`, `status:<id>`, `sync`,
  /// `open`.
  String? _busy;

  /// Which tab shows: In progress (the default) or To do.
  bool _todo = false;

  /// Projects whose group is folded (remembered across launches).
  static const _foldedKey = 'zoho.folded';
  late final Set<String> _folded = {...?ref.read(prefsProvider).getStringList(_foldedKey)};

  void _fold(String project) {
    setState(() => _folded.remove(project) ? null : _folded.add(project));
    ref.read(prefsProvider).setStringList(_foldedKey, _folded.toList());
  }

  /// The ticket that's open, and what Zoho said about it (null while loading).
  String? _open;
  ZohoTicketDetail? _detail;

  /// Why it couldn't be read, when it couldn't (the laptop's own words when it has some).
  String? _detailError;

  /// Sends an action and shows the laptop's answer ("Logged 42m to #4821"). One at a time: the
  /// button pressed shows a spinner until the answer is in.
  Future<ActionResult?> _run(String key, String action,
      [Map<String, dynamic> params = const {}, String offline = 'Connect your laptop first']) async {
    if (_busy != null) return null;
    if (!ref.read(agentProvider).live) {
      toast(context, offline);
      return null;
    }
    setState(() => _busy = key);
    final r = await act(context, ref, action, params);
    if (!mounted) return r;
    setState(() => _busy = null);
    final msg = r.ok ? r.result['message'] : null;
    if (msg is String) toast(context, msg);
    return r;
  }

  /// Play on a ticket: start its timer (logging whatever was running), or pause / resume it
  /// when it's the one already on the timer.
  void _start(ZohoData z, ZohoTicket t) => z.timer?.ticketId == t.id
      ? _run('start:${t.id}', 'zoho.toggle', const {}, 'Connect your laptop to start a timer')
      : _run('start:${t.id}', 'zoho.start', {'id': t.id}, 'Connect your laptop to start a timer');

  Future<void> _openTicket(String id) async {
    setState(() {
      _open = id;
      _detail = null;
      _detailError = null;
    });
    final r = await ref.read(agentProvider.notifier).request('zoho.ticket', {'id': id});
    if (!mounted || _open != id) return;
    setState(() {
      if (r.ok) {
        _detail = ZohoTicketDetail(r.result);
      } else {
        _detailError = r.code == 'disconnected' ? 'The laptop isn\'t connected.' : (r.message ?? 'Couldn\'t read this ticket from Zoho.');
      }
    });
  }

  Future<void> _setStatus(ZohoTicket t, ZohoStatus s) async {
    final r = await _run('status:${s.id}', 'zoho.status', {'id': t.id, 'status_id': s.id});
    if (!mounted || r == null || !r.ok || _open != t.id) return;
    if (r.result['gone'] == true) {
      setState(() => _open = null); // done, or off to QA: it has left the lists
    } else {
      _openTicket(t.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final z = topicData<ZohoData>(ref, 'zoho')!;
    final skew = ref.read(agentProvider.notifier).clockSkewMs;
    final h24 = ref.watch(settingsProvider.select((s) => s.clock24));
    final open = _open == null ? null : z.tickets.where((t) => t.id == _open).firstOrNull;
    return Ticker(
      period: const Duration(seconds: 1),
      builder: (context, now) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 90,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _timer(z, now, skew)),
            const SizedBox(height: _gap),
            _day(z, now, skew, h24),
          ]),
        ),
        const SizedBox(width: _gap),
        Expanded(flex: 220, child: open != null ? _ticket(z, open, now, skew) : _board(z, now, skew)),
      ]),
    );
  }

  // ---------------------------------------------------------------- timer and my day

  Widget _timer(ZohoData z, DateTime now, int skew) {
    final tm = z.timer, t = z.current;
    Widget button(String icon, String label, String key, String action, {bool solid = false}) => LqButton(
          onTap: () => _run(key, action),
          solid: solid,
          height: 34,
          padding: EdgeInsets.symmetric(horizontal: solid ? 14 : 11),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _busy == key
                ? LqSpin(size: 16, color: solid ? lqInk : lqTx)
                : DpIcon(icon, size: 16, color: solid ? lqInk : lqTx, stroke: 2),
            const SizedBox(width: 7),
            Text(label, style: lqT(solid ? 13 : 12.5, w: FontWeight.w600, c: solid ? lqInk : lqTx), maxLines: 1, softWrap: false),
          ]),
        );
    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: lqLab('Running timer')), _State(tm)]),
        const SizedBox(height: 4),
        // The timer takes the height that's left (46 px at the design size) and shrinks on a
        // shorter card; the buttons stay at the bottom.
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topLeft,
                child: Opacity(
                    opacity: tm == null ? .45 : 1, child: lqBig(zohoClock(tm?.elapsedNow(now, skewMs: skew) ?? 0), 46)),
              ),
            ),
            const SizedBox(height: 3),
            if (tm == null)
              Text('Nothing running. Press play on a ticket to start.',
                  style: lqT(13, c: lqMu), maxLines: 2, overflow: TextOverflow.ellipsis)
            else
              // a timer on a ticket that's no longer in my lists still shows, by its id
              Press(
                onTap: t == null ? null : () => _openTicket(t.id),
                child: Text(t?.title ?? 'Ticket ${tm.ticketId}',
                    style: lqT(13, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ]),
        ),
        if (tm != null) ...[
          const SizedBox(height: 6),
          // both buttons on one line; on a narrow card they shrink together
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              button(tm.running ? 'pause' : 'play', tm.running ? 'Pause' : 'Resume', 'toggle', 'zoho.toggle', solid: true),
              const SizedBox(width: 8),
              button('stop', 'Stop and log', 'stop', 'zoho.stop'),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _day(ZohoData z, DateTime now, int skew, bool h24) {
    final logged = z.loggedMin(now, skewMs: skew), office = z.officeMin(now, skewMs: skew);
    final left = z.targetMin - logged;
    Widget line(String label, String value, String sub, double frac, Color c) => Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(label, style: lqT(12.5, c: lqMu)),
              const Spacer(),
              Text(value, style: lqT(14, w: FontWeight.w700, ls: -.02)),
              const SizedBox(width: 6),
              Text(sub, style: lqT(11.5, c: lqMu)),
            ]),
            const SizedBox(height: 3),
            LqBar(value: frac, color: c, height: 5),
          ]),
        );
    return LqCard(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: lqLab('My day')),
          Text(left >= .5 ? '${zohoDur(left)} to go' : 'Target reached', style: lqT(12, c: lqMu)),
        ]),
        line('Logged today', zohoDur(logged), 'of ${zohoDur(z.targetMin)}', logged / z.targetMin, _logged),
        line(
            'In office',
            z.hasOffice ? zohoDur(office) : '—',
            // punched out (a break, or done for the day): the time stands still
            z.checkIn == null
                ? (z.hasOffice ? '' : 'not checked in')
                : (z.officeMs != null && !z.officeIn ? 'punched out' : 'since ${clockFull(z.checkIn!, h24: h24)}'),
            office / z.shiftMin,
            _office),
      ]),
    );
  }

  // ---------------------------------------------------------------- the lists

  /// "Synced 3m ago" with a refresh arrow (tap = read Zoho now); a spinner while it's reading.
  Widget _sync(ZohoData z, DateTime now) {
    if (z.syncing != null || _busy == 'sync') {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        const LqSpin(size: 12, color: lqMu),
        const SizedBox(width: 6),
        Text('Syncing', style: lqT(11.5, c: lqMu)),
      ]);
    }
    final at = z.syncedAt;
    final age = at == null ? null : now.difference(at);
    return Press(
      onTap: () => _run('sync', 'zoho.sync'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const DpIcon('reset', size: 12, color: lqMu, stroke: 2),
          const SizedBox(width: 5),
          Text(age == null ? 'Sync' : (age.inMinutes < 1 ? 'Synced just now' : 'Synced ${dur(age)} ago'),
              style: lqT(11.5, c: lqMu)),
        ]),
      ),
    );
  }

  /// The two tabs, each with its count; the chosen one is solid white (like `.seg`).
  Widget _tabs(ZohoData z) {
    Widget tab(String label, int n, bool todo) {
      final on = _todo == todo;
      return Press(
        onTap: () => setState(() => _todo = todo),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: 30,
          padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: on ? const Color(0xE6FFFFFF) : const Color(0x00FFFFFF),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: lqT(13, w: FontWeight.w600, c: on ? lqInk : lqMu)),
            const SizedBox(width: 7),
            Container(
              height: 20,
              constraints: const BoxConstraints(minWidth: 20),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: on ? const Color(0x1F000000) : const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(99)),
              child: Text('$n', style: lqT(11.5, w: FontWeight.w700, c: on ? lqInk : lqTx)),
            ),
          ]),
        ),
      );
    }

    return LqGlass(
      radius: 99,
      shadow: false,
      padding: const EdgeInsets.all(3),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        tab('In progress', z.inProgress.length, false),
        tab('To do', z.todo.length, true),
      ]),
    );
  }

  /// One card for both lists: the tabs and the Sync chip, then the chosen tab's tickets grouped
  /// by project. A group folds away with a tap on its header; inside it the tickets sit two
  /// across. The project with the timer comes first, then those worked on today.
  Widget _board(ZohoData z, DateTime now, int skew) {
    final tickets = _todo ? z.todo : z.inProgress;
    final groups = <String, List<ZohoTicket>>{};
    for (final t in tickets) {
      (groups[t.project ?? 'No project'] ??= []).add(t);
    }
    int today(List<ZohoTicket> ts) => ts.fold(0, (a, t) => a + t.todayMin);
    bool timed(List<ZohoTicket> ts) => ts.any((t) => t.id == z.timer?.ticketId);
    final names = groups.keys.toList()
      ..sort((a, b) {
        final ga = groups[a]!, gb = groups[b]!;
        if (timed(ga) != timed(gb)) return timed(ga) ? -1 : 1;
        if (today(ga) != today(gb)) return today(gb).compareTo(today(ga));
        return gb.length != ga.length ? gb.length.compareTo(ga.length) : a.compareTo(b);
      });

    Widget header(String name) {
      final ts = groups[name]!, folded = _folded.contains(name);
      final mins = today(ts) + (timed(ts) ? z.timerMin(now, skewMs: skew).floor() : 0);
      return Press(
        onTap: () => _fold(name),
        scale: .99,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 8, 3),
          child: Row(children: [
            AnimatedRotation(
              turns: folded ? 0 : .25,
              duration: const Duration(milliseconds: 180),
              child: const DpIcon('play', size: 10, color: lqMu),
            ),
            const SizedBox(width: 7),
            // capped, so the rule after it takes the rest of the line
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 330),
              child: Text(name, style: lqT(12.5, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 7),
            Text('${ts.length}', style: lqT(12, w: FontWeight.w600, c: lqMu)),
            const SizedBox(width: 10),
            const Expanded(child: SizedBox(height: 1, child: ColoredBox(color: lqSep))),
            if (mins > 0) ...[
              const SizedBox(width: 10),
              Text('${zohoDur(mins)} today', style: lqT(11.5, c: lqMu)),
            ],
          ]),
        ),
      );
    }

    return LqCard(
      // rows reach 8 px into the card's side padding (`.zt` margin 0 -8px)
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(children: [_tabs(z), const Spacer(), _sync(z, now)]),
        ),
        const SizedBox(height: 4),
        if (tickets.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text(z.syncing != null && z.tickets.isEmpty ? 'Reading your tickets from Zoho' : 'Nothing here',
                style: lqT(14, c: lqMu)),
          )
        else
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final name in names) ...[
                  header(name),
                  if (!_folded.contains(name))
                    for (var i = 0; i < groups[name]!.length; i += 2)
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: _row(z, groups[name]![i], now, skew)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: i + 1 < groups[name]!.length
                              ? _row(z, groups[name]![i + 1], now, skew)
                              : const SizedBox.shrink(),
                        ),
                      ]),
                ],
              ],
            ),
          ),
      ]),
    );
  }

  /// The round play / pause button of a ticket (a spinner while its call is out).
  Widget _play(ZohoData z, ZohoTicket t, {double size = 30}) {
    final on = z.timer?.ticketId == t.id;
    if (_busy == 'start:${t.id}') {
      return LqButton(onTap: () {}, circle: true, size: size, child: LqSpin(size: size * .45));
    }
    return LqButton.icon(on && z.timer!.running ? 'pause' : 'play', () => _start(z, t), size: size, iconSize: size * .43);
  }

  /// "2h 5m": the running ticket counts up; the others show today's time, else what's logged.
  String _time(ZohoData z, ZohoTicket t, DateTime now, int skew) => z.timer?.ticketId == t.id
      ? zohoDur(t.todayMin + z.timerMin(now, skewMs: skew))
      : (t.todayMin > 0 ? zohoDur(t.todayMin) : (t.loggedMin > 0 ? zohoDur(t.loggedMin) : ''));

  Widget _row(ZohoData z, ZohoTicket t, DateTime now, int skew) {
    final on = z.timer?.ticketId == t.id;
    final today = DateTime(now.year, now.month, now.day);
    final due = t.due == null ? '' : (sameDay(t.due!, today) ? ', due today' : (t.due!.isBefore(today) ? ', overdue' : ''));
    final time = _time(z, t, now, skew);
    return Press(
      onTap: () => _openTicket(t.id),
      scale: .99,
      child: Container(
        margin: const EdgeInsets.only(top: 2),
        padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
        decoration: on
            ? BoxDecoration(
                color: const Color(0x29FFFFFF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x52FFFFFF)),
              )
            : null,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 4,
              decoration: BoxDecoration(color: _priority(t.priority), borderRadius: BorderRadius.circular(4)),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(t.title, style: lqT(13, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('${t.key}${t.type == null ? '' : ', ${t.type}'}$due',
                    style: lqT(11.5, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            if (time.isNotEmpty) ...[
              const SizedBox(width: 9),
              Center(child: Text(time, style: lqT(12.5, w: FontWeight.w600, ls: -.02, c: t.loggedMin > 0 || on ? lqTx : lqMu))),
            ],
            const SizedBox(width: 9),
            Center(child: _play(z, t)),
          ]),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- an open ticket

  /// The open ticket, in place of the two lists: what it is, its statuses to move it to, the
  /// description and the people on it. The list's own facts show at once; the rest arrives
  /// from Zoho a moment later.
  Widget _ticket(ZohoData z, ZohoTicket t, DateTime now, int skew) {
    final d = _detail;
    final time = _time(z, t, now, skew);
    final facts = [t.key, if (t.type != null) t.type!, if (t.project != null) t.project!, if (t.sprint != null) t.sprint!];

    Widget status(String id, String name, bool current, VoidCallback? onTap) {
      final pill = Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: current ? const Color(0xEBFFFFFF) : const Color(0x24FFFFFF),
          borderRadius: BorderRadius.circular(99),
          border: current ? null : Border.all(color: const Color(0x3DFFFFFF)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (_busy == 'status:$id') ...[const LqSpin(size: 12), const SizedBox(width: 6)],
          Text(name, style: lqT(12.5, w: FontWeight.w600, c: current ? lqInk : lqTx)),
        ]),
      );
      return onTap == null ? pill : Press(onTap: onTap, child: pill);
    }

    Widget fact(String label, String? value) => value == null || value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: lqT(11, c: lqMu)),
              Text(value, style: lqT(12.5, w: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          );

    String? date(DateTime? v) => v == null ? null : '${weekday3(v)}, ${month3(v)} ${v.day}';

    final Widget body;
    if (d == null) {
      body = _detailError != null
          ? Press(
              onTap: () => _openTicket(t.id),
              child: Text('$_detailError${_detailError!.endsWith('.') ? '' : '.'} Tap to try again.', style: lqT(13, c: lqMu)),
            )
          : Row(mainAxisSize: MainAxisSize.min, children: [
              const LqSpin(size: 13, color: lqMu),
              const SizedBox(width: 8),
              Text('Reading from Zoho', style: lqT(13, c: lqMu)),
            ]);
    } else {
      body = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: d.description.isEmpty
              ? Text('No description', style: lqT(13, c: lqMu))
              : SingleChildScrollView(child: Text(d.description, style: lqT(13, h: 1.4))),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 138,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              fact('Priority', d.priority == null || d.priority!.toLowerCase() == 'none' ? null : d.priority),
              fact('Due', date(d.due)),
              fact('Starts', date(d.start)),
              fact('Assigned to', d.owners.join(', ')),
              fact('Created by', d.createdBy == null ? date(d.createdAt) : '${d.createdBy}${d.createdAt == null ? '' : ', ${date(d.createdAt)}'}'),
              fact('Points', d.points == null ? null : (d.points! % 1 == 0 ? '${d.points!.round()}' : '${d.points}')),
            ]),
          ),
        ),
      ]);
    }

    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          LqButton.icon('close', () => setState(() => _open = null), size: 30, iconSize: 13),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(facts.join(' · '), style: lqT(11.5, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(t.title, style: lqT(15, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (time.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text('$time today', style: lqT(12.5, w: FontWeight.w600)),
          ],
          const SizedBox(width: 10),
          _play(z, t, size: 34),
        ]),
        const SizedBox(height: 9),
        SizedBox(
          height: 28,
          child: Row(children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  if (d == null || d.statuses.isEmpty)
                    status('', t.statusName ?? (t.inProgress ? 'In progress' : 'To do'), true, null)
                  else
                    for (final s in d.statuses)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: status(s.id, s.name, s.id == d.statusId,
                            s.id == d.statusId || !d.canChange ? null : () => _setStatus(t, s)),
                      ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // the ticket's own page on the Zoho website, in the laptop's browser
            Press(
              onTap: () => _run('open', 'zoho.open', {'id': t.id}),
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0x24FFFFFF),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: const Color(0x3DFFFFFF)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _busy == 'open' ? const LqSpin(size: 12) : const DpIcon('open', size: 13, color: lqTx, stroke: 2),
                  const SizedBox(width: 6),
                  Text('Open in Zoho', style: lqT(12.5, w: FontWeight.w600)),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Container(height: 1, color: lqSep),
        const SizedBox(height: 9),
        Expanded(child: Align(alignment: Alignment.topLeft, child: body)),
      ]),
    );
  }
}
