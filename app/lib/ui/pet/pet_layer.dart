// The desk pet's layer: sits above the whole Liquid shell (tab bar included), so the cat
// keeps its place when pages change. Only the cat itself and its speech bubble's button take
// touches; everything else passes through to the dashboard underneath.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart' as sched;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../icons.dart';
import '../pages/kit.dart';
import '../skins/liquid_kit.dart';
import '../widgets/common.dart' show Press;
import 'cat_art.dart';
import 'pet_engine.dart';
import 'pet_ledges.dart';

/// Feeds the cat (Pet page button and the speech bubble's "Feed").
Future<void> petFeed(BuildContext context, WidgetRef ref, [String food = 'kibble']) async {
  final e = ref.read(petEngineProvider);
  if (!e.cfg.show) return toast(context, 'Turn the cat on first');
  e.beforeFeed();
  await act(context, ref, 'pet.feed', {'food': food});
}

Future<void> petTreat(BuildContext context, WidgetRef ref) async {
  final e = ref.read(petEngineProvider);
  if (!e.cfg.show) return toast(context, 'Turn the cat on first');
  e.beforeTreat();
  await act(context, ref, 'pet.treat');
}

/// Wraps the shell: provides the ledge registry to its cards, tracks the finger without
/// taking touches, and puts the cat's layer on top of [child].
class PetHost extends ConsumerStatefulWidget {
  const PetHost({super.key, required this.child, this.page = 'home'});
  final Widget child;

  /// The page the shell shows (furniture is placed per page).
  final String page;

  @override
  ConsumerState<PetHost> createState() => _PetHostState();
}

class _PetHostState extends ConsumerState<PetHost> {
  final _registry = PetLedgeRegistry();
  Timer? _gone;

  void _ptr(PointerEvent e, {bool down = false}) {
    _gone?.cancel();
    ref.read(petEngineProvider).pointer(e.localPosition, down: down);
  }

  void _up(PointerEvent e) {
    _gone?.cancel();
    // A finger has no hover: the cat keeps watching where it lifted for a moment.
    _gone = Timer(const Duration(seconds: 3), () => ref.read(petEngineProvider).pointerGone());
  }

  @override
  void dispose() {
    _gone?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the engine subscribed: Riverpod pauses a provider nobody watches, and a paused
    // engine never hears the cat's state arrive (it'd only show up after a page change).
    ref.watch(petEngineProvider).page = widget.page;
    return PetScope(
        registry: _registry,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) => _ptr(e, down: true),
          onPointerMove: _ptr,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: Stack(fit: StackFit.expand, children: [
            widget.child,
            _PetLayer(registry: _registry),
          ]),
        ),
      );
  }
}

class _PetLayer extends ConsumerStatefulWidget {
  const _PetLayer({required this.registry});
  final PetLedgeRegistry registry;

  @override
  ConsumerState<_PetLayer> createState() => _PetLayerState();
}

class _PetLayerState extends ConsumerState<_PetLayer> with SingleTickerProviderStateMixin {
  late final PetEngine _e = ref.read(petEngineProvider);
  late final sched.Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  Timer? _debounce, _every;
  Offset? _press;
  Offset _grab = Offset.zero; // placing: finger -> item offset while dragging it
  bool _placeBusy = false;

  @override
  void initState() {
    super.initState();
    widget.registry.onChange = _schedule;
    _e.status.addListener(_onStatus);
    _e.onBubbleAct = (a) async {
      if (!mounted) return;
      if (a == 'feed') petFeed(context, ref);
      if (a == 'gift') {
        final r = await act(context, ref, 'pet.gift.claim');
        if (r.ok) _e.giftTaken();
      }
    };
    // Cards can move without relaying out (scrolling, page transitions): re-check now and then.
    _every = Timer.periodic(const Duration(seconds: 1), (_) => _rescan());
    _schedule();
    _onStatus();
  }

  @override
  void dispose() {
    widget.registry.onChange = null;
    _e.status.removeListener(_onStatus);
    _e.onBubbleAct = null;
    _debounce?.cancel();
    _every?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _onStatus() {
    if (!mounted) return;
    final on = _e.visible;
    if (on && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
      _schedule();
    } else if (!on && _ticker.isActive) {
      _ticker.stop();
      setState(() {});
    }
    _schedule();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 60), _rescan);
  }

  void _rescan() {
    if (!mounted || !_e.visible) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return;
    final cards = <(Rect, bool, bool, bool)>[];
    for (final b in widget.registry.boxes) {
      final r = b.rectIn(box);
      if (r != null) cards.add((r, b.warm, b.bar, b.music));
    }
    final pill = widget.registry.coinPill;
    if (pill != null && pill.attached && pill.hasSize) {
      try {
        _e.coinRect = MatrixUtils.transformRect(pill.getTransformTo(box), Offset.zero & pill.size);
      } catch (_) {}
    }
    _e.stageRects = [
      for (final st in widget.registry.stages)
        if (st.rectIn(box) case final r?) (r, st.kind, st.marker),
    ];
    _e.avoid = [
      for (final b in widget.registry.avoid)
        if (b.attached && b.hasSize)
          MatrixUtils.transformRect(b.getTransformTo(box), Offset.zero & b.size),
    ];
    _e.layout(box.size, cards);
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero ? 0.0 : math.min(.05, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    _e.frame(dt);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _e,
      builder: (context, _) {
        if (!_e.visible || !_e.started) return const SizedBox.shrink();
        final e = _e;
        final b = e.bubble;
        return Stack(fit: StackFit.expand, children: [
          IgnorePointer(child: CustomPaint(painter: _PetPainter(e))),
          // The cat's body: tap to pet, drag to pick up (and throw).
          Positioned(
            left: e.x - e.cw * .42,
            top: e.y - e.lift - e.ch * .92,
            width: e.cw * .84,
            // standing on a control: stop short of its feet so taps on the control still reach it
            height: e.ch * .92 - (e.plat?.stage != null ? 10 : 0),
            child: Semantics(
              button: true,
              label: '${e.data?.name ?? 'Your cat'}, your cat. Tap to pet, drag to pick up.',
              child: IgnorePointer(
                ignoring: !e.held && e.blocks(e.x, e.y),
                child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (p) => _press = p.position,
                onPointerMove: (p) {
                  if (_press != null && !e.held && (p.position - _press!).distance > 7) e.pickUp();
                },
                onPointerUp: (_) => _release(),
                onPointerCancel: (_) => _release(),
                ),
              ),
            ),
          ),
          // Placed furniture: long-press to move it (or put it away).
          if (e.placing == null)
            for (final f in e.furniture)
              Positioned(
                left: f.x - (propSizes[f.item]?.width ?? 60) * e.u / 2,
                top: f.y - (propSizes[f.item]?.height ?? 40) * e.u,
                width: (propSizes[f.item]?.width ?? 60) * e.u,
                height: (propSizes[f.item]?.height ?? 40) * e.u,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: () => e.startPlacing(f.item, move: true),
                ),
              ),
          if (b != null)
            CustomSingleChildLayout(
              delegate: _BubbleSpot(e.x, e.y, e.cw, e.ch),
              child: _Bubble(key: ValueKey(b.serial), b: b, onAct: () => e.onBubbleAct?.call(b.act ?? '')),
            ),
          if (e.toasts.isNotEmpty) _Toasts(e: e),
          if (e.placing != null) ..._placing(e),
          // Laser chase: every touch moves the dot (pages don't react); the bar's Stop still works.
          if (e.round != null) ...[
            const Positioned.fill(child: Listener(behavior: HitTestBehavior.opaque)),
            _RoundBar(e: e),
          ],
          if (e.result != null) _ResultCard(e: e),
        ]);
      },
    );
  }

  void _release() {
    if (_press == null) return;
    _press = null;
    if (_e.held) {
      _e.drop();
    } else if (_e.pawUp) {
      _e.highFive(); // bond level 6: the raised paw
    } else {
      _e.stroke();
    }
  }

  /// Placing furniture: drag the item (it snaps onto the top edge of the widget under it),
  /// then ✓ places it there and ✗ cancels. Lifting the finger never places anything, and the
  /// ✓/✗ buttons travel with the item. The tab bar stays usable, so it can go on another page.
  List<Widget> _placing(PetEngine e) {
    final item = e.placing!;
    final name = e.data?.catalog.find(item)?.name ?? item;
    final at = e.ghostAt;
    final size = (propSizes[item] ?? const Size(60, 40)) * e.u;
    final target = e.ghostTarget;

    Future<void> confirm() async {
      if (_placeBusy) return;
      final t = e.ghostTarget;
      if (t == null) {
        final g = e.ghost, raw = g == null ? null : e.dropTarget(g);
        toast(context, raw != null ? 'The $name would cover the buttons up there. Try a lower widget.' : 'Drag the $name onto a widget first');
        return;
      }
      _placeBusy = true;
      final r = await act(context, ref, 'pet.place',
          {'surface': 'phone', 'item': item, 'page': e.page, 'card': t.$1, 'fx': double.parse(t.$2.toStringAsFixed(3))});
      _placeBusy = false;
      if (r.ok) {
        e.stopPlacing();
        if (mounted) toast(context, '$name placed');
      }
      // on failure act() has shown why; placing stays on so it can be tried again
    }

    void down(Offset p) {
      final d = e.ghostAt;
      if (d == null) return;
      // grabbing the item drags it from where it is; touching elsewhere brings it to the finger
      final grabbed = Rect.fromLTRB(d.dx - size.width / 2 - 24, d.dy - size.height - 24, d.dx + size.width / 2 + 24, d.dy + 24)
          .contains(p);
      // (measured from where it's drawn, snapped onto its widget, so it doesn't jump)
      _grab = grabbed ? d - p : Offset.zero;
      e.ghost = p + _grab;
    }

    final w = e.W, h = e.H;
    double cx(double v) => _clampD(v, 4, w - 48);
    double cy(double v) => _clampD(v, 4, h - 72 - 48);
    return [
      Positioned(
        left: 0,
        top: 0,
        right: 0,
        bottom: 72,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (p) => down(p.localPosition),
          onPointerMove: (p) => e.ghost = p.localPosition + _grab,
        ),
      ),
      // the hint sits just above the tab bar, away from the widgets' top edges
      Positioned(
        bottom: 76,
        left: 0,
        right: 0,
        child: Center(
          child: LqGlass(
            radius: 99,
            fill: const Color(0xE61C1E2E), // solid like a toast: readable over busy widgets
            padding: EdgeInsets.fromLTRB(16, 5, e.placingMove ? 5 : 16, 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                height: 30,
                child: Center(child: Text('Drag the $name onto a widget', style: lqT(13, w: FontWeight.w600))),
              ),
              if (e.placingMove) ...[
                const SizedBox(width: 10),
                _pillBtn('Put away', () async {
                  final r = await act(context, ref, 'pet.unplace', {'surface': 'phone', 'item': item});
                  if (r.ok) e.stopPlacing();
                }),
              ],
            ]),
          ),
        ),
      ),
      // ✓ and ✗ last: always on top, even when the item is up under the hint banner
      if (at != null) ...[
        Positioned(
          left: cx(at.dx - size.width / 2 - 52),
          top: cy(at.dy - size.height / 2 - 22),
          child: _roundBtn('close', e.stopPlacing, key: const ValueKey('place-cancel'), label: 'Cancel placing the $name'),
        ),
        Positioned(
          left: cx(at.dx + size.width / 2 + 8),
          top: cy(at.dy - size.height / 2 - 22),
          child: _roundBtn('check', confirm,
              key: const ValueKey('place-confirm'), label: 'Place the $name here', solid: true, dim: target == null),
        ),
      ],
    ];
  }

  Widget _roundBtn(String icon, VoidCallback onTap, {Key? key, required String label, bool solid = false, bool dim = false}) =>
      Semantics(
        key: key,
        button: true,
        label: label,
        child: Press(
          onTap: onTap,
          child: Opacity(
            opacity: dim ? .45 : 1,
            child: LqGlass(
              radius: 99,
              fill: solid ? const Color(0xF2FFFFFF) : null,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(child: DpIcon(icon, size: 22, stroke: 2.4, color: solid ? const Color(0xFF16A34A) : lqTx)),
              ),
            ),
          ),
        ),
      );

  Widget _pillBtn(String label, VoidCallback onTap, {bool solid = false}) => Press(
        onTap: onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: solid ? const Color(0xEBFFFFFF) : const Color(0x24FFFFFF),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: solid ? const Color(0x00FFFFFF) : const Color(0x47FFFFFF)),
          ),
          child: Text(label, style: lqT(12.5, w: FontWeight.w700, c: solid ? lqInk : lqTx)),
        ),
      );
}

/// Laser chase in progress: time left, score, combo, and Stop.
class _RoundBar extends StatelessWidget {
  const _RoundBar({required this.e});
  final PetEngine e;

  @override
  Widget build(BuildContext context) {
    final r = e.round!;
    final left = e.roundLeft.ceil();
    final flash = e.now() - r.lastAt < 700;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Center(
        child: LqGlass(
          radius: 99,
          padding: const EdgeInsets.fromLTRB(16, 5, 5, 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CustomPaint(size: const Size(16, 16), painter: _Dot()),
            const SizedBox(width: 8),
            Text('0:${left.toString().padLeft(2, '0')}',
                style: lqT(14, w: FontWeight.w700, c: left <= 5 ? lqGold : lqTx)),
            const SizedBox(width: 12),
            Text('${r.score.score}', style: lqT(16, w: FontWeight.w800)),
            SizedBox(
              width: 34,
              child: flash
                  ? Text(r.lastPts > 0 ? ' +${r.lastPts}' : ' miss',
                      style: lqT(12, w: FontWeight.w800, c: r.lastPts > 0 ? lqMint : lqRed))
                  : Text(' pts', style: lqT(12, c: lqMu)),
            ),
            if (r.score.combo)
              Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: lqGold, borderRadius: BorderRadius.circular(99)),
                child: Text('Combo ×${r.score.mult}', style: lqT(12, w: FontWeight.w800, c: lqInk)),
              ),
            const SizedBox(width: 8),
            Press(
              onTap: e.finishRound,
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(99)),
                child: Text('Stop', style: lqT(12.5, w: FontWeight.w700, c: lqInk)),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The round's result: points, coins (or why none), best score. Tap to close.
class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.e});
  final PetEngine e;

  @override
  Widget build(BuildContext context) {
    final r = e.result!;
    final l = e.data?.laser;
    final line = r.failed
        ? 'Couldn’t reach the laptop, so no coins this time'
        : r.coins > 0
            ? '+${r.coins} coins'
            : !r.paidRound
                ? 'No coins: ${l?.paidMax ?? 3} paid rounds today'
                : 'Score 2 points for a coin';
    return Positioned.fill(
      child: Center(
        child: Press(
          onTap: e.closeResult,
          child: LqGlass(
            radius: 26,
            fill: const Color(0xE61C1E2E), // solid enough to read over the cards
            padding: const EdgeInsets.fromLTRB(26, 16, 26, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              lqLab('Laser chase'),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic, children: [
                Text('${r.score}', style: lqT(40, w: FontWeight.w800, ls: -.02)),
                Text(r.score == 1 ? ' point' : ' points', style: lqT(15, c: lqMu)),
              ]),
              const SizedBox(height: 2),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (r.coins > 0) ...[
                  CustomPaint(size: const Size(18, 18), painter: _PropIcon('coin')),
                  const SizedBox(width: 6),
                ],
                Text(line, style: lqT(14, w: FontWeight.w700, c: r.coins > 0 ? lqGold : lqTx)),
              ]),
              const SizedBox(height: 6),
              Text(r.newBest ? 'New best!' : 'Best ${r.failed ? (l?.best ?? 0) : r.best}',
                  style: lqT(13, w: r.newBest ? FontWeight.w800 : FontWeight.w500, c: r.newBest ? lqMint : lqMu)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The little red laser dot (the bar's icon).
class _Dot extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, size.width * .5, Paint()..color = const Color(0x66FF3C3C));
    canvas.drawCircle(c, size.width * .28, Paint()..color = const Color(0xFFFF3B3B));
    canvas.drawCircle(c, size.width * .1, Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(_Dot o) => false;
}

/// Coin toasts (and level-ups) under the top bar's coin pill, newest at the bottom.
class _Toasts extends StatelessWidget {
  const _Toasts({required this.e});
  final PetEngine e;

  @override
  Widget build(BuildContext context) {
    final t = e.now();
    final live = e.toasts.where((m) => m.born <= t).take(3).toList();
    final r = e.coinRect;
    return Positioned(
      top: (r?.bottom ?? 48) + 8,
      right: r == null ? 16 : math.max(8, e.W - r.right),
      child: IgnorePointer(
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final m in live)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(m.id),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 320),
                curve: const Cubic(.3, 1.6, .5, 1),
                builder: (context, k, child) => Opacity(
                  opacity: (t - m.born > PetEngine.toastMs - 400 ? (PetEngine.toastMs - (t - m.born)) / 400 : k)
                      .clamp(0.0, 1.0),
                  child: Transform.scale(scale: .6 + .4 * k, alignment: Alignment.topRight, child: child),
                ),
                child: LqGlass(
                  radius: 99,
                  padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    CustomPaint(
                      size: const Size(18, 18),
                      painter: _PropIcon(m.icon == 'heart' ? 'heart' : 'coin'),
                    ),
                    const SizedBox(width: 7),
                    if (m.coins > 0) Text('+${m.coins}', style: lqT(13.5, w: FontWeight.w800)),
                    if (m.coins > 0) Text('  ·  ', style: lqT(13, c: lqMu)),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 300),
                      child: Text(m.text, style: lqT(13, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// A small prop as an icon (the fish coin, a heart).
class _PropIcon extends CustomPainter {
  _PropIcon(this.kind);
  final String kind;
  @override
  void paint(Canvas canvas, Size size) =>
      kind == 'heart' ? paintHeart(canvas, size, const Color(0xFFFF7A9C)) : paintCoin(canvas, size);
  @override
  bool shouldRepaint(_PropIcon o) => o.kind != kind;
}

/// Above the cat's head, kept on screen; beside it when there's no room above.
class _BubbleSpot extends SingleChildLayoutDelegate {
  _BubbleSpot(this.x, this.y, this.cw, this.ch);
  final double x, y, cw, ch;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) {
    final half = child.width / 2 + 8;
    final w = size.width;
    final low = y - ch - child.height - 10 < 0;
    final shift = (half * 2 > w ? x : x.clamp(half, w - half)) - x;
    final cx = x + (low ? (x > w / 2 ? -1 : 1) * (cw * .5 + half) : shift);
    final bottom = y - (low ? ch * .35 : ch + 6);
    return Offset(cx - child.width / 2, bottom - child.height);
  }

  @override
  bool shouldRelayout(_BubbleSpot o) => o.x != x || o.y != y || o.cw != cw || o.ch != ch;
}

class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.b, required this.onAct});
  final PetBubble b;
  final VoidCallback onAct;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 280),
        curve: const Cubic(.3, 1.6, .5, 1),
        builder: (context, k, child) => Opacity(
          opacity: k.clamp(0.0, 1.0),
          child: Transform.scale(scale: .5 + .5 * k, alignment: Alignment.bottomCenter, child: child),
        ),
        child: LqGlass(
          radius: 16,
          padding: EdgeInsets.fromLTRB(12, 6, b.btn != null ? 6 : 12, 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (b.icon != null) ...[DpIcon(b.icon!, size: 15, color: lqTx), const SizedBox(width: 8)],
            Text(b.text, style: lqT(12.5, w: FontWeight.w600)),
            if (b.btn != null) ...[
              const SizedBox(width: 8),
              Press(
                onTap: onAct,
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(99)),
                  child: Text(b.btn!, style: lqT(12, w: FontWeight.w700, c: const Color(0xFF1A1A22))),
                ),
              ),
            ],
          ]),
        ),
      );
}

class _PetPainter extends CustomPainter {
  _PetPainter(this.e) : super(repaint: e);
  final PetEngine e;

  static final _text = <String, TextPainter>{};

  TextPainter _label(String s) => _text.putIfAbsent(
      s,
      () => TextPainter(
            text: TextSpan(
              text: s,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFFFFFFFF),
                  shadows: [Shadow(color: Color(0x4D000000), blurRadius: 6, offset: Offset(0, 1))]),
            ),
            textDirection: TextDirection.ltr,
          )..layout());

  @override
  void paint(Canvas canvas, Size size) {
    final t = e.now();

    // the laser dot (under everything else, like the concept)
    if (e.laserOn && e.px >= 0) {
      final c = Offset(e.px, e.py);
      canvas.drawCircle(c, 12, Paint()
        ..color = const Color(0x8CFF3C3C)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
      canvas.drawCircle(c, 7, Paint()
        ..shader = ui.Gradient.radial(c, 7, const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFFFF3B3B), Color(0x00FF3B3B)],
            const [0, .18, .34, .72]));
    }

    // furniture on this page (the bed's front goes over the cat while it sleeps in it)
    final secs = t / 1000;
    for (final f in e.furniture) {
      if (e.placingMove && f.item == e.placing) continue; // drawn where it's being dragged instead
      _prop(canvas, f.item, f.x, f.y, e.u, front: false, t: secs);
      if (propLayered.contains(f.item) && e.seat != f) _prop(canvas, f.item, f.x, f.y, e.u, front: true, t: secs);
    }
    final toy = e.toy;
    if (toy != null) {
      _prop(canvas, toy.kind, toy.x, toy.y, toy.use == 'hide' ? e.u : e.u * toyScale, front: false,
          angle: toy.kind == 'wand' ? math.sin(secs * 5) * .6 : toy.angle, flip: toy.vx < 0 && toy.kind != 'wand', t: secs);
    }

    // food
    final bowl = e.bowl;
    if (bowl != null) {
      final fade = bowl.goneAt == null ? 1.0 : (1 - (t - bowl.goneAt!) / 900).clamp(0.0, 1.0);
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, fade));
      canvas.translate(bowl.x - 22, bowl.y - 21);
      paintBowl(canvas, const Size(44, 22), bowl.fill, food: bowl.food);
      canvas.restore();
    }
    for (final tr in e.treats) {
      canvas.save();
      canvas.translate(tr.x - 9, tr.y - 12);
      paintTreat(canvas, const Size(18, 12));
      canvas.restore();
    }

    // the cat
    final cw = e.cw, ch = e.ch;
    if (!e.inAir) {
      final r = Rect.fromLTWH(e.x - cw * .36, e.y - 5, cw * .72, 10);
      canvas.save();
      canvas.translate(r.center.dx, r.center.dy);
      canvas.scale(1, r.height / r.width);
      canvas.drawCircle(Offset.zero, r.width / 2, Paint()
        ..shader = ui.Gradient.radial(Offset.zero, r.width / 2, const [Color(0x57000000), Color(0x00000000)]));
      canvas.restore();
    }
    canvas.save();
    // in a box it sits a little higher, so its head shows over the front; on a cushion or a
    // shelf it's up on it
    canvas.translate(e.x, e.y - e.lift);
    canvas.scale(e.dir, 1);
    canvas.translate(-cw / 2, -ch * .9455);
    CatPainter(
      look: e.look,
      t: t / 1000,
      since: (t - e.lookAt) / 1000,
      eye: e.eye,
      tilt: e.vertical ? 0 : e.tilt,
      // dancing on the Music page: every move lands on the song's beat
      beat: e.look.flags.contains('dance') ? e.danceBeat : null,
      groove: e.danceAmp,
      rise: e.danceRise,
    ).paint(canvas, Size(cw, ch));
    canvas.restore();
    if (toy != null && propLayered.contains(toy.kind)) _prop(canvas, toy.kind, toy.x, toy.y, e.u, front: true, t: secs);
    final seat = e.seat;
    if (seat != null && propLayered.contains(seat.item)) _prop(canvas, seat.item, seat.x, seat.y, e.u, front: true, t: secs);

    // furniture being placed follows the finger; the card it would land on glows
    final placing = e.placing, at = e.ghostAt;
    if (placing != null && at != null) {
      // somewhere it can't go (it'd cover the top bar's buttons): no glow, no snapping
      final target = e.ghostTarget;
      if (target != null) {
        final r = e.cardRects[target.$1];
        canvas.drawLine(Offset(r.left + 18, r.top), Offset(r.right - 18, r.top), Paint()
          ..color = const Color(0xCCFFFFFF)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      }
      canvas.saveLayer(null, Paint()..color = const Color.fromRGBO(0, 0, 0, .85));
      _prop(canvas, placing, at.dx, at.dy, e.u, front: false, t: t / 1000);
      _prop(canvas, placing, at.dx, at.dy, e.u, front: true, t: t / 1000);
      canvas.restore();
    }

    // hearts, notes, z's...
    for (final m in e.emotes) {
      final age = t - m.born;
      if (age < 0) continue;
      final p = (age / 1500).clamp(0.0, 1.0);
      double op, dy, sc, dx;
      if (p < .18) {
        final k = p / .18;
        op = k;
        dy = -8 * k;
        sc = .6 + .4 * k;
        dx = 0;
      } else {
        final k = Curves.easeOut.transform(((p - .18) / .82).clamp(0.0, 1.0));
        op = 1 - k;
        dy = -8 + (-44 + 8) * k;
        sc = 1;
        dx = m.dx * k;
      }
      final cx = e.x + m.x + dx, cy = e.y - ch + m.y + dy;
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, op));
      canvas.translate(cx, cy);
      canvas.scale(sc);
      switch (m.kind) {
        case 'spark':
          // a clap: little lines bursting out
          final pnt = Paint()
            ..color = const Color(0xFFFFF4B8)
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round;
          for (var i = 0; i < 6; i++) {
            final a = i * math.pi / 3;
            canvas.drawLine(Offset(math.cos(a) * 3, math.sin(a) * 3), Offset(math.cos(a) * 8, math.sin(a) * 8), pnt);
          }
        case 'sparkle':
          // a four-point star (jazz hands)
          final path = Path()
            ..moveTo(0, -9)
            ..quadraticBezierTo(1.4, -1.4, 9, 0)
            ..quadraticBezierTo(1.4, 1.4, 0, 9)
            ..quadraticBezierTo(-1.4, 1.4, -9, 0)
            ..quadraticBezierTo(-1.4, -1.4, 0, -9)
            ..close();
          canvas.drawPath(path, Paint()..color = const Color(0xFFFFE27A));
          canvas.drawCircle(Offset.zero, 2, Paint()..color = const Color(0xFFFFFFFF));
        case 'dizzy':
          // stars circling its head after a slip
          final star = Paint()..color = const Color(0xFFFFE27A);
          for (var i = 0; i < 3; i++) {
            final a = age / 260 + i * 2 * math.pi / 3;
            final o = Offset(math.cos(a) * 11, math.sin(a) * 4);
            final path = Path()
              ..moveTo(o.dx, o.dy - 4)
              ..lineTo(o.dx + 1.2, o.dy - 1.2)
              ..lineTo(o.dx + 4, o.dy)
              ..lineTo(o.dx + 1.2, o.dy + 1.2)
              ..lineTo(o.dx, o.dy + 4)
              ..lineTo(o.dx - 1.2, o.dy + 1.2)
              ..lineTo(o.dx - 4, o.dy)
              ..lineTo(o.dx - 1.2, o.dy - 1.2)
              ..close();
            canvas.drawPath(path, star);
          }
        case 'heart' || 'anger' || 'note':
          canvas.translate(-8, 0);
          const s = Size(16, 16);
          if (m.kind == 'heart') {
            paintHeart(canvas, s, const Color(0xFFFF7A9C));
          } else if (m.kind == 'anger') {
            paintAnger(canvas, s);
          } else {
            paintNote(canvas, s);
          }
        default:
          final tp = _label(m.kind);
          tp.paint(canvas, Offset(-tp.width / 2, 0));
      }
      canvas.restore();
    }
  }

  /// A prop standing on a ledge: bottom centre at ([x], [y]), at the cat's scale.
  static void _prop(Canvas canvas, String kind, double x, double y, double u,
      {required bool front, double angle = 0, bool flip = false, double t = 0}) {
    final sz = propSizes[kind];
    if (sz == null) return;
    final w = sz.width * u, h = sz.height * u;
    canvas.save();
    canvas.translate(x, y);
    if (flip) canvas.scale(-1, 1);
    canvas.translate(-w / 2, -h);
    paintProp(canvas, Size(w, h), kind, front: front, angle: angle, t: t);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PetPainter o) => o.e != e;
}

double _clampD(double v, double lo, double hi) => hi < lo ? lo : (v < lo ? lo : (v > hi ? hi : v));
