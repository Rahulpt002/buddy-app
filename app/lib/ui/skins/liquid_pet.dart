// Liquid's Pet tab (concept 16 `PET.page(false)`, the compact phone layout): the cat's
// portrait and name, its needs, care and play buttons, mood shortcuts and settings. The cat
// itself walks around on every page (ui/pet/pet_layer.dart); its state lives on the laptop.
//
// The game: a section switch in the top bar (Care · Shop · Quests), the portrait's bond level
// with XP to the next one and the care streak, a shop paid in fish coins (prices come from the
// laptop), and, in the laptop's mock mode, Test tools.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' as sched;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/pages.dart';
import '../icons.dart';
import '../pages/kit.dart';
import '../pet/cat_art.dart';
import '../pet/pet_engine.dart';
import '../pet/pet_layer.dart';
import '../pet/pet_ledges.dart';
import '../widgets/common.dart';
import 'liquid_kit.dart';

/// The Pet tab's sections (switched from the top bar).
enum PetSection { care, shop, quests }

class PetSectionNotifier extends Notifier<PetSection> {
  @override
  PetSection build() => PetSection.care;
  void set(PetSection v) => state = v;
}

final petSectionProvider = NotifierProvider<PetSectionNotifier, PetSection>(PetSectionNotifier.new);

/// The Pet tab's section switch, in the top bar in place of the subtitle.
class LqPetSections extends ConsumerWidget {
  const LqPetSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LqSeg<PetSection>(
        items: const [(PetSection.care, 'Care'), (PetSection.shop, 'Shop'), (PetSection.quests, 'Quests')],
        value: ref.watch(petSectionProvider),
        onChanged: ref.read(petSectionProvider.notifier).set,
      );
}

/// The fish-coin balance in the top bar (every page). Tapping opens the shop.
class LqCoinPill extends ConsumerWidget {
  const LqCoinPill({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = topicData<PetData>(ref, 'pet');
    if (d == null || !d.settings.show) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PetCoinAnchor(
        child: LqPill(
          onTap: () {
            ref.read(petSectionProvider.notifier).set(PetSection.shop);
            onOpen();
          },
          children: [
            const CustomPaint(size: Size(18, 18), painter: _Prop('coin')),
            Text('${d.coins}', style: lqT(13.5, w: FontWeight.w700).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      ),
    );
  }
}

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
    final section = ref.watch(petSectionProvider);
    return ValueListenableBuilder<int>(
      valueListenable: e.status,
      builder: (context, _, _) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 82, child: _Portrait(d: d, e: e)),
        const SizedBox(width: 12),
        Expanded(
          flex: 227,
          child: switch (section) {
            PetSection.care => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
            PetSection.shop => _Shop(d: d, e: e),
            PetSection.quests => _Quests(d: d),
          },
        ),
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
                child: PetPortrait(look: petPortraitLook(e.mood, e.asleep, wear: d.wearing)),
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
          const Spacer(),
          // the care streak, next to the bond level
          if (d.streak.days > 0) ...[
            const DpIcon('flame', size: 13, color: Color(0xFFFFB547), stroke: 2),
            const SizedBox(width: 2),
            Text('${d.streak.days}', style: lqT(12, w: FontWeight.w800)),
          ],
        ]),
        const SizedBox(height: 4),
        Text('${d.bondName.isEmpty ? petBondNames[level - 1] : d.bondName} · Level $level',
            style: lqT(12, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 4),
        if (level >= 10 || d.nextXp == null)
          Row(children: [
            Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: const Color(0xEBFFFFFF), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const CustomPaint(size: Size(11, 11), painter: _HeartPainter(Color(0xFFFF5C8A))),
                const SizedBox(width: 4),
                Text('Best friends', style: lqT(11, w: FontWeight.w800, c: lqInk)),
              ]),
            ),
          ])
        else ...[
          LqBar(value: d.levelXp / math.max(1, d.nextXp!), height: 5),
          const SizedBox(height: 3),
          Text('${d.levelXp}/${d.nextXp} XP to level ${level + 1}'
              '${d.streak.days > 0 ? ' · ${d.streak.days}-day streak' : ''}',
              style: lqT(10.5, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
  }
}

class _HeartPainter extends CustomPainter {
  const _HeartPainter(this.c);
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
      _laserButton(context, d, e, name, b, on),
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
        Row(children: [
          lqLab('Care and play'),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Laser best ${d.laser.best} · ${d.laser.paidToday}/${d.laser.paidMax} paid today',
                textAlign: TextAlign.right, style: lqT(11.5, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ]),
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

  /// Laser chase: starts a round, stops the one running, or says why it can't start.
  Widget _laserButton(BuildContext context, PetData d, PetEngine e, String name,
      Widget Function(String, String, VoidCallback, {bool pressed}) b, bool Function() on) {
    if (e.round != null) return b('Stop', 'laser', e.finishRound, pressed: true);
    final why = d.laser.canStart ? null : laserBlockedText(d.laser.why, name, d.energy);
    if (why != null) {
      return Press(
        onTap: () => toast(context, why),
        child: SizedBox(
          height: 34,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: lqSep)),
            child: Text(why, style: lqT(11.5, w: FontWeight.w600, c: lqMu), maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
          ),
        ),
      );
    }
    return b('Laser chase', 'laser', () async {
      if (!on()) return;
      final err = await e.startRound();
      if (err != null && context.mounted) toast(context, err);
    });
  }
}

/// Why a laser chase round can't start, in the button's place.
String? laserBlockedText(String? why, String name, double energy) => switch (why) {
      'asleep' => '$name is asleep',
      'sulking' => '$name is sulking',
      'tired' => 'Too tired (${energy.round()}%)',
      _ => null,
    };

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
              if (d.debug) _TestTools(d: d),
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

// ------------------------------------------------------------------ shop

/// The shop's categories (a switch at the top of the shop card).
enum PetShopTab { food, toys, furniture, accessories }

class PetShopTabNotifier extends Notifier<PetShopTab> {
  @override
  PetShopTab build() => PetShopTab.food;
  void set(PetShopTab v) => state = v;
}

final petShopTabProvider = NotifierProvider<PetShopTabNotifier, PetShopTab>(PetShopTabNotifier.new);

const _shopHints = {
  PetShopTab.food: 'Kibble is always free. The rest cost coins per bowl, and are more fun.',
  PetShopTab.toys: 'Yours to keep. It plays with them on its own when it feels playful.',
  PetShopTab.furniture: 'Place each one on a widget. It uses them on that page.',
  PetShopTab.accessories: 'One at a time, worn in every pose.',
};

/// Food, toys, furniture and accessories, paid in fish coins. Prices come from the laptop.
class _Shop extends ConsumerWidget {
  const _Shop({required this.d, required this.e});
  final PetData d;
  final PetEngine e;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = d.catalog;
    if ([...c.food, ...c.toys, ...c.furniture, ...c.accessories].isEmpty) {
      return LqCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          lqLab('Shop'),
          const Spacer(),
          Text('The shop opens when your laptop’s DeskPanel agent is updated.', style: lqT(14, w: FontWeight.w600)),
          const Spacer(),
        ]),
      );
    }
    final tab = ref.watch(petShopTabProvider);
    final placed = {for (final p in d.placements['phone'] ?? const <PetPlace>[]) p.item};
    Future<void> buy(PetShopItem i) async {
      await act(context, ref, 'pet.buy', {'item': i.id}, 'Bought the ${i.name.toLowerCase()}');
    }

    _Btn price(PetShopItem i, VoidCallback onTap) => i.price <= 0
        ? _Btn('Free', onTap)
        : d.coins >= i.price
            ? _Btn('${i.price}', onTap, coin: true)
            : _Btn('Need ${i.price - d.coins} more', null);

    final (items, btn) = switch (tab) {
      PetShopTab.food => (c.food, (PetShopItem i) => price(i, () => petFeed(context, ref, i.id))),
      PetShopTab.toys => (
          c.toys,
          (PetShopItem i) => d.owned.contains(i.id) ? const _Btn('Owned', null, done: true) : price(i, () => buy(i)),
        ),
      PetShopTab.furniture => (
          c.furniture,
          (PetShopItem i) {
            if (!d.owned.contains(i.id)) return price(i, () => buy(i));
            final on = placed.contains(i.id);
            return _Btn(on ? 'Move' : 'Place', () {
              // place it among the real widgets: Home, or the page it's already on
              final where = (d.placements['phone'] ?? const <PetPlace>[]).where((p) => p.item == i.id).firstOrNull?.page;
              final page = PageId.values.where((p) => p.name == where).firstOrNull ?? PageId.home;
              e.startPlacing(i.id, move: on, onPage: page.name);
              PageNav.go(context, page);
            }, solid: !on);
          },
        ),
      PetShopTab.accessories => (
          c.accessories,
          (PetShopItem i) {
            if (!d.owned.contains(i.id)) return price(i, () => buy(i));
            final wearing = d.wearing == i.id;
            return _Btn(wearing ? 'Wearing' : 'Wear', () => act(context, ref, 'pet.wear', {'item': wearing ? null : i.id}),
                solid: wearing);
          },
        ),
    };
    return LqCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          LqSeg<PetShopTab>(
            items: const [
              (PetShopTab.food, 'Food'),
              (PetShopTab.toys, 'Toys'),
              (PetShopTab.furniture, 'Furniture'),
              (PetShopTab.accessories, 'Accessories'),
            ],
            value: tab,
            onChanged: ref.read(petShopTabProvider.notifier).set,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(_shopHints[tab]!, style: lqT(11.5, c: lqMu), maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            const cols = 6, gap = 8.0;
            final rows = (items.length / cols).ceil().clamp(1, 99);
            final fit = (box.maxHeight - gap) / 2;
            final rowH = rows <= 2 ? fit : math.max(112.0, fit);
            final colW = (box.maxWidth - gap * (cols - 1)) / cols;
            return GridView.builder(
              padding: EdgeInsets.zero,
              physics: rows <= 2 ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols, mainAxisSpacing: gap, crossAxisSpacing: gap, childAspectRatio: colW / rowH),
              itemCount: items.length,
              itemBuilder: (context, k) => _Tile(item: items[k], btn: btn(items[k]), wear: tab == PetShopTab.accessories,
                  food: tab == PetShopTab.food, lit: d.wearing == items[k].id || placed.contains(items[k].id)),
            );
          }),
        ),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.item, required this.btn, this.wear = false, this.food = false, this.lit = false});
  final PetShopItem item;
  final _Btn btn;
  final bool wear, food, lit;

  @override
  Widget build(BuildContext context) => LqGlass(
        radius: 18,
        shadow: false,
        fill: lit ? const Color(0x33FFFFFF) : null,
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: CustomPaint(painter: _Prop(item.id, wear: wear, food: food))),
          const SizedBox(height: 2),
          Text(item.name,
              textAlign: TextAlign.center, style: lqT(11, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          btn,
        ]),
      );
}

/// A shop button: the price (with a fish coin), Buy/Place/Wear, or "Need N more" (disabled).
class _Btn extends StatelessWidget {
  const _Btn(this.label, this.onTap, {this.coin = false, this.solid = false, this.done = false});
  final String label;
  final VoidCallback? onTap;
  final bool coin, solid, done;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final body = Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: solid ? const Color(0xEBFFFFFF) : const Color(0x24FFFFFF),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: solid ? const Color(0x00FFFFFF) : const Color(0x47FFFFFF)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (coin) ...[const CustomPaint(size: Size(14, 14), painter: _Prop('coin')), const SizedBox(width: 4)],
        if (done) ...[const DpIcon('check', size: 12, color: lqMu, stroke: 2.4), const SizedBox(width: 3)],
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label,
                style: lqT(off && !done ? 11 : 12, w: FontWeight.w700, c: solid ? lqInk : (off ? lqMu : lqTx)),
                maxLines: 1),
          ),
        ),
      ]),
    );
    return off ? body : Press(onTap: onTap, scale: 1.06, child: body);
  }
}

/// Shop art: any item id drawn with the cat's props; accessories on a small cat wearing them,
/// food in its bowl (milk in its saucer).
class _Prop extends CustomPainter {
  const _Prop(this.id, {this.wear = false, this.food = false});
  final String id;
  final bool wear, food;

  @override
  void paint(Canvas canvas, Size size) {
    if (id == 'coin') return paintCoin(canvas, size);
    if (wear) {
      final k = math.min(size.width / 140, size.height / 110);
      canvas.save();
      canvas.translate((size.width - 140 * k) / 2, size.height - 110 * k);
      CatPainter(look: CatLook(pose: CatPose.sit, wear: id), t: 0, shadow: false).paint(canvas, Size(140 * k, 110 * k));
      canvas.restore();
      return;
    }
    final sz = food ? const Size(44, 22) : propSizes[id];
    if (sz == null) return;
    // small toys would look lost at full tile size: never more than 2.6x, big furniture shrinks
    final k = math.min(math.min(size.width / sz.width, size.height / sz.height), 2.6);
    final w = sz.width * k, h = sz.height * k;
    canvas.save();
    canvas.translate((size.width - w) / 2, size.height - h);
    final s = Size(w, h);
    if (food) {
      paintBowl(canvas, s, 1, food: id);
    } else {
      paintProp(canvas, s, id, angle: .4, t: 1);
      paintProp(canvas, s, id, front: true, t: 1);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Prop o) => o.id != id || o.wear != wear || o.food != food;
}

// ------------------------------------------------------------------ quests

/// A quest's kind from its id ("pet5" -> "pet"): feed | treat | pet | play | focus | laser.
String petQuestKind(String id) => id.replaceAll(RegExp(r'\d+$'), '');

const _questIcons = {'feed': 'bowl', 'treat': 'fish', 'pet': 'heart', 'play': 'paw', 'focus': 'timer', 'laser': 'laser'};

String _mss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

/// "2/5", or for play (seconds) "0:40 / 1:00".
String petQuestProgress(String kind, int progress, int goal) {
  final p = math.min(progress, goal);
  return kind == 'play' ? '${_mss(p)} / ${_mss(goal)}' : '$p/$goal';
}

/// "6h 12m" / "12m" until [resetsAt] (ms); null once it has passed (the laptop is about to send new ones).
String? petResetIn(int resetsAt, DateTime now) {
  final left = resetsAt - now.millisecondsSinceEpoch;
  if (left <= 0) return null;
  final m = (left / 60000).ceil();
  return m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '${m}m';
}

class _Quests extends StatelessWidget {
  const _Quests({required this.d});
  final PetData d;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: 135, child: _QuestList(d: d)),
        const SizedBox(width: 12),
        Expanded(flex: 92, child: _Streak(d: d)),
      ]);
}

/// The coin chip on a quest ("+10"), lit once it's paid.
Widget _coinChip(String label, bool lit) => Container(
      height: 24,
      padding: const EdgeInsets.fromLTRB(6, 0, 9, 0),
      decoration: BoxDecoration(
        color: lit ? const Color(0xEBFFFFFF) : const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: lit ? const Color(0x00FFFFFF) : const Color(0x3DFFFFFF)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(size: const Size(14, 14), painter: _Prop('coin')),
        const SizedBox(width: 4),
        Text(label, style: lqT(12, w: FontWeight.w800, c: lit ? lqInk : lqTx)),
      ]),
    );

class _QuestList extends StatelessWidget {
  const _QuestList({required this.d});
  final PetData d;

  @override
  Widget build(BuildContext context) {
    final q = d.quests;
    Widget row(PetQuest x) {
      final kind = petQuestKind(x.id);
      return Row(children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: x.done ? lqMint.withValues(alpha: .9) : const Color(0x24FFFFFF),
            border: Border.all(color: x.done ? const Color(0x00FFFFFF) : const Color(0x3DFFFFFF)),
          ),
          child: Center(
            child: DpIcon(x.done ? 'check' : _questIcons[kind] ?? 'paw', size: 16, color: x.done ? lqInk : lqTx, stroke: 2),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(x.text,
                style: lqT(13.5, w: FontWeight.w600, c: x.done ? lqMu : lqTx), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 5),
            Row(children: [
              Expanded(child: LqBar(value: x.progress / math.max(1, x.goal), height: 5, color: x.done ? lqMint : lqTx)),
              const SizedBox(width: 8),
              Text(petQuestProgress(kind, x.progress, x.goal), style: lqT(11.5, w: FontWeight.w700, c: lqMu)),
            ]),
          ]),
        ),
        const SizedBox(width: 10),
        _coinChip('+10', x.done),
      ]);
    }

    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          lqLab('Today’s quests'),
          const Spacer(),
          if (q.resetsAt > 0)
            Ticker(builder: (context, now) {
              final left = petResetIn(q.resetsAt, now);
              return Text(left == null ? 'New quests soon' : 'New quests in $left', style: lqT(11.5, c: lqMu));
            }),
        ]),
        if (q.items.isEmpty)
          Expanded(
            child: Center(
              child: Text('Today’s quests are on their way from the laptop', style: lqT(13, c: lqMu)),
            ),
          )
        else ...[
          for (final x in q.items) ...[const Spacer(), row(x)],
          const Spacer(),
          Container(height: 1, color: lqSep),
          const SizedBox(height: 8),
          Row(children: [
            DpIcon(q.bonusDone ? 'check' : 'paw', size: 14, color: q.bonusDone ? lqMint : lqMu, stroke: 2),
            const SizedBox(width: 8),
            Expanded(
              child: Text(q.bonusDone ? 'All three done today' : 'Finish all three',
                  style: lqT(12.5, w: FontWeight.w600, c: q.bonusDone ? lqTx : lqMu)),
            ),
            _coinChip('+15', q.bonusDone),
          ]),
        ],
      ]),
    );
  }
}

class _Streak extends StatelessWidget {
  const _Streak({required this.d});
  final PetData d;

  @override
  Widget build(BuildContext context) {
    final st = d.streak;
    Widget check(String label, bool ok) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ok ? lqMint : const Color(0x00FFFFFF),
              border: Border.all(color: ok ? const Color(0x00FFFFFF) : const Color(0x66FFFFFF), width: 1.4),
            ),
            child: ok ? const Center(child: DpIcon('check', size: 12, color: lqInk, stroke: 2.6)) : null,
          ),
          const SizedBox(width: 6),
          Text(label, style: lqT(13, w: FontWeight.w600, c: ok ? lqTx : lqMu)),
        ]);
    return LqCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        lqLab('Care streak'),
        const Spacer(),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          DpIcon('flame', size: 30, color: st.days > 0 ? const Color(0xFFFFB547) : lqFa, stroke: 2),
          const SizedBox(width: 8),
          lqBig('${st.days}', 40, unit: st.days == 1 ? 'day' : 'days'),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          check('Fed', st.todayFed),
          const SizedBox(width: 16),
          check('Played', st.todayPlayed),
        ]),
        const Spacer(),
        if (st.nextDays != null)
          Row(children: [
            Text('Day ${st.nextDays}', style: lqT(13, w: FontWeight.w700)),
            const SizedBox(width: 8),
            _coinChip('+${st.nextCoins ?? 0}', false),
            const SizedBox(width: 8),
            Flexible(
              child: Text('${math.max(0, st.nextDays! - st.days)} to go',
                  style: lqT(12, c: lqMu), maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ])
        else
          Text('30+ days, keep it up', style: lqT(13, w: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('A day counts when you feed and play. Missing a day only resets the count.',
            style: lqT(11.5, c: lqMu), maxLines: 3),
      ]),
    );
  }
}

// ------------------------------------------------------------------ mock mode

/// Only when the laptop runs in mock mode: fire each way of earning, and skip ahead.
class _TestTools extends ConsumerWidget {
  const _TestTools({required this.d});
  final PetData d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void op(String o, [int? n]) => act(context, ref, 'pet.debug', {'op': o, 'n': ?n});
    Widget b(String label, VoidCallback onTap) => Press(
          onTap: onTap,
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0x24FFFFFF),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0x47FFFFFF)),
            ),
            child: Center(widthFactor: 1, child: Text(label, style: lqT(11.5, w: FontWeight.w600))),
          ),
        );
    final level = d.level.clamp(1, 10);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Test tools (mock mode)', style: lqT(12.5, w: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          b('Focus done', () => op('focus')),
          b('Commit', () => op('commit')),
          b('Print finished', () => op('print')),
          b('+50 coins', () => op('coins', 50)),
          b('+1 day', () => op('day')),
          b('Level −', () => op('level', math.max(1, level - 1))),
          b('Level +', () => op('level', math.min(10, level + 1))),
        ]),
      ]),
    );
  }
}
