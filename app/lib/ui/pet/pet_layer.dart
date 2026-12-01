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
Future<void> petFeed(BuildContext context, WidgetRef ref) async {
  final e = ref.read(petEngineProvider);
  if (!e.cfg.show) return toast(context, 'Turn the cat on first');
  e.beforeFeed();
  await act(context, ref, 'pet.feed');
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
  const PetHost({super.key, required this.child});
  final Widget child;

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
    ref.watch(petEngineProvider);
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

  @override
  void initState() {
    super.initState();
    widget.registry.onChange = _schedule;
    _e.status.addListener(_onStatus);
    _e.onBubbleAct = (a) {
      if (a == 'feed' && mounted) petFeed(context, ref);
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
    final cards = <(Rect, bool, bool)>[];
    for (final b in widget.registry.boxes) {
      final r = b.rectIn(box);
      if (r != null) cards.add((r, b.warm, b.bar));
    }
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
            top: e.y - e.ch * .92,
            width: e.cw * .84,
            height: e.ch * .92,
            child: Semantics(
              button: true,
              label: '${e.data?.name ?? 'Your cat'}, your cat. Tap to pet, drag to pick up.',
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
          if (b != null)
            CustomSingleChildLayout(
              delegate: _BubbleSpot(e.x, e.y, e.cw, e.ch),
              child: _Bubble(key: ValueKey(b.serial), b: b, onAct: () => e.onBubbleAct?.call(b.act ?? '')),
            ),
        ]);
      },
    );
  }

  void _release() {
    if (_press == null) return;
    _press = null;
    if (_e.held) {
      _e.drop();
    } else {
      _e.stroke();
    }
  }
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

    // food
    final bowl = e.bowl;
    if (bowl != null) {
      final fade = bowl.goneAt == null ? 1.0 : (1 - (t - bowl.goneAt!) / 900).clamp(0.0, 1.0);
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, fade));
      canvas.translate(bowl.x - 22, bowl.y - 21);
      paintBowl(canvas, const Size(44, 22), bowl.fill);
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
    canvas.translate(e.x, e.y);
    canvas.scale(e.dir, 1);
    canvas.translate(-cw / 2, -ch * .9455);
    CatPainter(
      look: e.look,
      t: t / 1000,
      since: (t - e.lookAt) / 1000,
      eye: e.eye,
      tilt: e.vertical ? 0 : e.tilt,
    ).paint(canvas, Size(cw, ch));
    canvas.restore();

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

  @override
  bool shouldRepaint(_PetPainter o) => o.e != e;
}
