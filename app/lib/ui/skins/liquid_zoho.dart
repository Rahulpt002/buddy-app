// Liquid (concept 16): the Zoho page (running timer, my day, In progress and To do tickets)
// and its card on Home. Layouts follow `ZOHO.page(false)` / `ZOHO.home(false)` in
// deskpanel-concept-16-liquid.html. Data: the `zoho` topic; the timer buttons send
// `zoho.start` / `zoho.toggle` / `zoho.stop` to the laptop.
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

// ------------------------------------------------------------------ the page

/// Concept Zoho page: the running timer over "My day" on the left, then In progress and
/// To do, each a list of tickets with a play button.
class LqZohoPage extends ConsumerWidget {
  const LqZohoPage({super.key});

  /// Play on a ticket: start its timer (logging whatever was running), or pause / resume it
  /// when it's the one already on the timer.
  static Future<void> start(BuildContext context, WidgetRef ref, ZohoData z, ZohoTicket t) {
    if (!ref.read(agentProvider).live) {
      toast(context, 'Connect your laptop to start a timer');
      return Future.value();
    }
    return z.timer?.ticketId == t.id ? send(context, ref, 'zoho.toggle') : send(context, ref, 'zoho.start', {'id': t.id});
  }

  /// Sends a timer action; the laptop answers with what it did ("Logged 42m to #4821").
  static Future<void> send(BuildContext context, WidgetRef ref, String action,
      [Map<String, dynamic> params = const {}]) async {
    final r = await act(context, ref, action, params);
    final msg = r.ok ? r.result['message'] : null;
    if (msg is String && context.mounted) toast(context, msg);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final z = topicData<ZohoData>(ref, 'zoho')!;
    final skew = ref.read(agentProvider.notifier).clockSkewMs;
    final h24 = ref.watch(settingsProvider.select((s) => s.clock24));
    return Ticker(
      period: const Duration(seconds: 1),
      builder: (context, now) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 90,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: _timer(context, ref, z, now, skew)),
            const SizedBox(height: _gap),
            _day(z, now, skew, h24),
          ]),
        ),
        const SizedBox(width: _gap),
        Expanded(flex: 110, child: _list(context, ref, 'In progress', z, z.inProgress, now, skew)),
        const SizedBox(width: _gap),
        Expanded(flex: 110, child: _list(context, ref, 'To do', z, z.todo, now, skew)),
      ]),
    );
  }

  Widget _timer(BuildContext context, WidgetRef ref, ZohoData z, DateTime now, int skew) {
    final tm = z.timer, t = z.current;
    Widget button(String icon, String label, String action, {bool solid = false}) => LqButton(
          onTap: () => send(context, ref, action),
          solid: solid,
          height: 34,
          padding: EdgeInsets.symmetric(horizontal: solid ? 14 : 11),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            DpIcon(icon, size: 16, color: solid ? lqInk : lqTx, stroke: 2),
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
              Text(t?.title ?? 'Ticket ${tm.ticketId}',
                  style: lqT(13, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        if (tm != null) ...[
          const SizedBox(height: 6),
          // both buttons on one line; on a narrow card they shrink together
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              button(tm.running ? 'pause' : 'play', tm.running ? 'Pause' : 'Resume', 'zoho.toggle', solid: true),
              const SizedBox(width: 8),
              button('stop', 'Stop and log', 'zoho.stop'),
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

  Widget _list(BuildContext context, WidgetRef ref, String title, ZohoData z, List<ZohoTicket> tickets, DateTime now,
      int skew) {
    return LqCard(
      // rows reach 8 px into the card's side padding (`.zt` margin 0 -8px)
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
          child: Row(children: [
            lqLab(title),
            const SizedBox(width: 8),
            Container(
              height: 20,
              constraints: const BoxConstraints(minWidth: 20),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(99)),
              child: Text('${tickets.length}', style: lqT(11.5, w: FontWeight.w700)),
            ),
          ]),
        ),
        if (tickets.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text('Nothing here', style: lqT(14, c: lqMu)),
          )
        else
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [for (final t in tickets) _row(context, ref, z, t, now, skew)],
            ),
          ),
      ]),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, ZohoData z, ZohoTicket t, DateTime now, int skew) {
    final on = z.timer?.ticketId == t.id;
    final today = DateTime(now.year, now.month, now.day);
    final due = t.due == null ? '' : (sameDay(t.due!, today) ? ', due today' : (t.due!.isBefore(today) ? ', overdue' : ''));
    // the running ticket counts up; the others show today's time, else what's logged so far
    final time = on
        ? zohoDur(t.todayMin + z.timerMin(now, skewMs: skew))
        : (t.todayMin > 0 ? zohoDur(t.todayMin) : (t.loggedMin > 0 ? zohoDur(t.loggedMin) : ''));
    return Container(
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
              Text('${t.key}${t.project == null ? '' : ', ${t.project}'}$due',
                  style: lqT(11.5, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (time.isNotEmpty) ...[
            const SizedBox(width: 9),
            Center(child: Text(time, style: lqT(12.5, w: FontWeight.w600, ls: -.02, c: t.loggedMin > 0 || on ? lqTx : lqMu))),
          ],
          const SizedBox(width: 9),
          Center(
            child: LqButton.icon(on && z.timer!.running ? 'pause' : 'play', () => start(context, ref, z, t),
                size: 30, iconSize: 13),
          ),
        ]),
      ),
    );
  }
}
