// Liquid's Pet tab (concept 16 `PET.page(false)`, the compact phone layout): the cat's
// portrait and name, its needs, care and play buttons, mood shortcuts and settings. The cat
// itself walks around on every page (ui/pet/pet_layer.dart); its state lives on the laptop.
import 'dart:async';

import 'package:flutter/scheduler.dart' as sched;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../icons.dart';
import '../pages/kit.dart';
import '../pet/cat_art.dart';
import '../pet/pet_engine.dart';
import '../pet/pet_layer.dart';
import '../widgets/common.dart';
import 'liquid_kit.dart';

class LqPetPage extends ConsumerWidget {
  const LqPetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = topicData<PetData>(ref, 'pet');
    final e = ref.watch(petEngineProvider);
    if (d == null) {
      return Center(
        child: SizedBox(
          width: 420,
          height: 150,
          child: LqCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              lqLab('Your cat'),
              const Spacer(),
              Text('The cat lives on your laptop.', style: lqT(17, w: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('Connect your laptop (and update the DeskPanel agent) to meet it.', style: lqT(13, c: lqMu)),
            ]),
          ),
        ),
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: e.status,
      builder: (context, _, _) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 82, child: _Portrait(d: d, e: e)),
        const SizedBox(width: 12),
        Expanded(
          flex: 115,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Needs(d: d, e: e),
            const SizedBox(height: 12),
            Expanded(child: _Play(d: d, e: e)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(flex: 100, child: _Settings(d: d, e: e)),
      ]),
    );
  }
}

String _moodLabel(PetEngine e) => e.asleep ? 'Asleep' : petMoods[e.mood] ?? 'Content';
String _moodLine(PetEngine e) => e.asleep ? 'is asleep' : petLines[e.mood] ?? '';

// ------------------------------------------------------------------ portrait

class _Portrait extends ConsumerStatefulWidget {
  const _Portrait({required this.d, required this.e});
  final PetData d;
  final PetEngine e;

  @override
  ConsumerState<_Portrait> createState() => _PortraitState();
}

class _PortraitState extends ConsumerState<_Portrait> {
  late final _name = TextEditingController(text: widget.d.name);
  final _focus = FocusNode();
  Timer? _save;

  @override
  void didUpdateWidget(_Portrait old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _save == null && _name.text != widget.d.name) _name.text = widget.d.name;
  }

  @override
  void dispose() {
    _save?.cancel();
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () {
      _save = null;
      if (mounted) act(context, ref, 'pet.settings', {'name': v.trim()});
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d, e = widget.e;
    final name = d.name.isEmpty ? 'Your cat' : d.name;
    final level = d.level.clamp(1, 10);
    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: _name,
          focusNode: _focus,
          maxLength: 14,
          onChanged: _changed,
          style: lqT(19, w: FontWeight.w700, ls: -.02),
          cursorColor: lqTx,
          decoration: const InputDecoration.collapsed(hintText: 'Name').copyWith(counterText: ''),
        ),
        const SizedBox(height: 2),
        Text('$name ${_moodLine(e)}', style: lqT(12.5, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 150),
              child: AspectRatio(
                aspectRatio: 140 / 110,
                child: PetPortrait(look: petPortraitLook(e.mood, e.asleep)),
              ),
            ),
          ),
        ),
        Row(children: [
          for (var i = 0; i < 10; i++)
            Padding(
              padding: const EdgeInsets.only(right: 1),
              child: CustomPaint(
                size: const Size(12, 12),
                painter: _HeartPainter(i < level ? const Color(0xFFFF7A9C) : const Color(0x40FFFFFF)),
              ),
            ),
        ]),
        const SizedBox(height: 4),
        Text('${petBondNames[level - 1]}, bond level $level of 10',
            style: lqT(12, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

class _HeartPainter extends CustomPainter {
  _HeartPainter(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size size) => paintHeart(canvas, size, c);
  @override
  bool shouldRepaint(_HeartPainter o) => o.c != c;
}

/// The cat on a soft glass pedestal, animated (tail, blinking, breathing).
class PetPortrait extends StatefulWidget {
  const PetPortrait({super.key, required this.look});
  final CatLook look;

  @override
  State<PetPortrait> createState() => _PetPortraitState();
}

class _PetPortraitState extends State<PetPortrait> with SingleTickerProviderStateMixin {
  late final sched.Ticker _ticker = createTicker((_) => setState(() {}))..start();
  final _clock = Stopwatch()..start();
  double _lookAt = 0;

  @override
  void didUpdateWidget(PetPortrait old) {
    super.didUpdateWidget(old);
    if (old.look != widget.look) _lookAt = _clock.elapsedMilliseconds / 1000;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _clock.elapsedMilliseconds / 1000;
    return Stack(fit: StackFit.expand, children: [
      // the pedestal's glow
      FractionallySizedBox(
        alignment: const Alignment(-.05, 1.15),
        widthFactor: .8,
        heightFactor: .2,
        child: const DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.rectangle,
            gradient: RadialGradient(colors: [Color(0x61FFFFFF), Color(0x00FFFFFF)]),
          ),
        ),
      ),
      CustomPaint(painter: CatPainter(look: widget.look, t: t, since: t - _lookAt)),
    ]);
  }
}

// ------------------------------------------------------------------ needs

class _Needs extends StatelessWidget {
  const _Needs({required this.d, required this.e});
  final PetData d;
  final PetEngine e;

  @override
  Widget build(BuildContext context) {
    Widget need(String l, double v) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            SizedBox(width: 50, child: Text(l, style: lqT(12.5))),
            const SizedBox(width: 10),
            Expanded(child: LqBar(value: v / 100, height: 8)),
            SizedBox(
              width: 44,
              child: Text('${v.round()}%', textAlign: TextAlign.right, style: lqT(12.5, w: FontWeight.w700)),
            ),
          ]),
        );
    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          lqLab('Needs'),
          const Spacer(),
          Text.rich(TextSpan(children: [
            TextSpan(text: 'Mood: ', style: lqT(12, c: lqMu)),
            TextSpan(text: _moodLabel(e), style: lqT(12, w: FontWeight.w700)),
          ])),
        ]),
        need('Food', 100 - d.hunger),
        need('Energy', d.energy),
        need('Fun', d.fun),
        const SizedBox(height: 6),
        Text('Kept on your laptop, in real time, for every screen.',
            style: lqT(11, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

// ------------------------------------------------------------------ care and play

class _Play extends ConsumerWidget {
  const _Play({required this.d, required this.e});
  final PetData d;
  final PetEngine e;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool on() {
      if (!e.cfg.show) toast(context, 'Turn the cat on first');
      return e.cfg.show;
    }

    final name = d.name.isEmpty ? 'Your cat' : d.name;
    Widget b(String label, String icon, VoidCallback onTap, {bool pressed = false}) => Press(
          onTap: onTap,
          scale: 1.08,
          child: SizedBox(
            height: 34,
            child: LqGlass(
              radius: 99,
              fill: pressed ? const Color(0xEBFFFFFF) : null,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  DpIcon(icon, size: 15, color: pressed ? lqInk : lqTx, stroke: 2),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(label,
                        style: lqT(12, w: FontWeight.w600, c: pressed ? lqInk : lqTx),
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false),
                  ),
                ]),
              ),
            ),
          ),
        );
    final buttons = [
      b('Feed', 'bowl', () => petFeed(context, ref)),
      b('Treat', 'fish', () => petTreat(context, ref)),
      b('Laser', 'laser', () {
        if (on()) e.toggleLaser();
      }, pressed: e.laserOn),
      b('Call over', 'call', () {
        if (on()) e.call();
      }),
      b('Nap time', 'moon', () async {
        if (!on()) return;
        final r = await act(context, ref, 'pet.nap');
        if (r.ok && context.mounted) toast(context, '$name is heading for a nap');
      }),
      b('Pet', 'heart', () {
        if (e.cfg.show) e.stroke();
      }),
    ];
    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        lqLab('Care and play'),
        const SizedBox(height: 8),
        for (var r = 0; r < 2; r++) ...[
          if (r > 0) const SizedBox(height: 6),
          Row(children: [
            for (var c = 0; c < 3; c++) ...[
              if (c > 0) const SizedBox(width: 6),
              Expanded(child: buttons[r * 3 + c]),
            ],
          ]),
        ],
      ]),
    );
  }
}

// ------------------------------------------------------------------ settings

class _Settings extends ConsumerWidget {
  const _Settings({required this.d, required this.e});
  final PetData d;
  final PetEngine e;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = d.settings;
    void set(String k, Object v) => act(context, ref, 'pet.settings', {k: v});
    Widget tog(String key, bool v, String label, String sub, {bool first = false}) => Press(
          scale: .99,
          onTap: () {
            set(key, !v);
            if (key == 'sound' && !v) toast(context, 'Meow sounds aren’t in the app yet');
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: lqSep))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: lqT(12.5, w: FontWeight.w600)),
                  Text(sub, style: lqT(11, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              const SizedBox(width: 10),
              _Switch(on: v),
            ]),
          ),
        );
    Widget block(String label, Widget child) => Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: lqSep))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: lqT(12.5, w: FontWeight.w600)),
            const SizedBox(height: 6),
            child,
          ]),
        );
    final chips = Wrap(spacing: 6, runSpacing: 6, children: [
      for (final m in petMoods.keys.where((m) => m != 'content'))
        Press(
          onTap: () async {
            if (!e.cfg.show) return toast(context, 'Turn the cat on first');
            e.wakeUp(quiet: true);
            e.hush();
            e.begSince = 0;
            await act(context, ref, 'pet.mood', {'mood': m});
            e.interrupt();
          },
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: e.mood == m ? const Color(0xEBFFFFFF) : const Color(0x24FFFFFF),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: e.mood == m ? const Color(0x00FFFFFF) : const Color(0x47FFFFFF)),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(petMoods[m]!, style: lqT(12, w: FontWeight.w600, c: e.mood == m ? lqInk : lqTx)),
            ),
          ),
        ),
    ]);
    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        lqLab('Settings'),
        const SizedBox(height: 4),
        Expanded(
          child: ScrollConfiguration(
            behavior: const ScrollBehavior().copyWith(scrollbars: false, overscroll: false),
            child: ListView(padding: EdgeInsets.zero, children: [
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Try a mood', style: lqT(12.5, w: FontWeight.w600)),
                  const SizedBox(height: 6),
                  chips,
                ]),
              ),
              tog('show', s.show, 'Show the cat', 'On every page, not just this one'),
              tog('follow', s.follow, 'Follow my finger', 'When it feels playful'),
              tog('climb', s.climb, 'Climb the widgets', 'Otherwise it only jumps'),
              tog('focus_nap', s.focusNap, 'Nap during focus', 'Sleeps while the focus timer runs'),
              tog('music', s.music, 'React to music', 'Bobs along when something is playing'),
              tog('sound', s.sound, 'Meow sounds', 'Off by default'),
              block(
                'Size',
                LqSeg<String>(
                  items: const [('s', 'Small'), ('m', 'Medium'), ('l', 'Large')],
                  value: s.size,
                  onChanged: (v) => set('size', v),
                ),
              ),
              block(
                'Energy level',
                LqSeg<String>(
                  items: const [('calm', 'Calm'), ('normal', 'Normal'), ('zoomy', 'Zoomy')],
                  value: s.activity,
                  onChanged: (v) => set('activity', v),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// The concept's `.sw`: a glass track that turns green, with a white knob.
class _Switch extends StatelessWidget {
  const _Switch({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: 46,
        height: 28,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: on ? const Color(0xFF53D979) : const Color(0x33FFFFFF),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: on ? const Color(0x00FFFFFF) : const Color(0x4DFFFFFF)),
        ),
        child: Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: Color(0xFFFFFFFF),
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2))],
          ),
        ),
      );
}
