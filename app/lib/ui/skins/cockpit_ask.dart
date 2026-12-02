// Cockpit: Claude Code waiting on you. A master-caution annunciator ("CLAUDE") flashing amber in
// the bottom bezel, and an Approvals frame on the Claude page: framed cards, the command on a
// black display in green mono, outlined keys (ALLOW green, DENY amber), the picked option boxed
// cyan (avionics "selected"), Claude's own items in magenta. Behaviour: mcbt_ask_kit.dart.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import 'cockpit.dart';
import 'mcbt_ask_kit.dart';

const _w = CockpitSkin.w, _gy = CockpitSkin.gy, _g = CockpitSkin.g, _c = CockpitSkin.c, _m = CockpitSkin.m;
const _a = CockpitSkin.a, _fr = CockpitSkin.fr, _bg = CockpitSkin.bg;

TextStyle _sans(double size, {Color c = _w, bool b = false, double ls = 0, double h = 1.3}) => TextStyle(
  fontFamily: CockpitSkin.sans,
  fontSize: size,
  fontWeight: b ? FontWeight.w700 : FontWeight.w400,
  color: c,
  letterSpacing: ls,
  height: h,
);

TextStyle _mono(double size, {Color c = _w, bool b = false, double h = 1.3}) => TextStyle(
  fontFamily: CockpitSkin.mono,
  fontSize: size,
  fontWeight: b ? FontWeight.w700 : FontWeight.w400,
  color: c,
  height: h,
  fontFeatures: const [FontFeature.tabularFigures()],
);

TextStyle _caps([Color c = _gy]) => _sans(10.5, b: true, ls: .84, c: c);

/// The master-caution lamp: "CLAUDE" (and the count) flashing amber while Claude Code waits,
/// left of the noise keys. Hidden on the Claude page itself.
class CockpitAskLamp extends ConsumerWidget {
  const CockpitAskLamp({super.key, required this.current, required this.onOpen});
  final PageId current;
  final ValueChanged<PageId> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = askWaiting(ref);
    if (items.isEmpty || current == PageId.claude) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label: 'Claude needs you. ${askBannerText(items)}. Open the Claude page.',
      child: GestureDetector(
        key: const ValueKey('ask-banner'),
        behavior: HitTestBehavior.opaque,
        onTap: () => askOpenClaude(context, items, onOpen: onOpen),
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: AskBlink(
            period: const Duration(milliseconds: 700),
            builder: (context, v) {
              final lit = v > .5;
              return Container(
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: lit ? _a : const Color(0x1AFFB020),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: _a, width: 1.5),
                ),
                child: Text(
                  items.length > 1 ? 'CLAUDE ${items.length}' : 'CLAUDE',
                  maxLines: 1,
                  softWrap: false,
                  style: _sans(11, b: true, ls: 1.1, c: lit ? _bg : _a, h: 1),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The lamp is showing (the bezel's status block widens for it).
bool cockpitAskLit(WidgetRef ref, PageId current) => askWaiting(ref).isNotEmpty && current != PageId.claude;

Widget _card(ClaudeAskItem i, Widget child) => Container(
  padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
  decoration: BoxDecoration(
    color: const Color(0xFF070D14),
    borderRadius: BorderRadius.circular(4),
    border: Border.all(color: i.isQuestion ? const Color(0x99FF5BE0) : _fr),
  ),
  child: child,
);

Widget _icon(ClaudeAskItem i) {
  final col = i.isQuestion ? _m : _c;
  return Container(
    width: 28,
    height: 28,
    alignment: Alignment.center,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), border: Border.all(color: col, width: 1.5)),
    child: DpIcon(askIcon(i), size: 15, stroke: 2, color: col),
  );
}

Widget _code(String text) => Container(
  padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
  constraints: const BoxConstraints(maxHeight: 12 * 1.35 * 4 + 12),
  decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(3), border: Border.all(color: _fr)),
  child: SingleChildScrollView(child: SelectableText(text, style: _mono(12, c: _g, h: 1.35))),
);

Widget _button(String label, VoidCallback? onTap, {required bool primary}) {
  final col = primary ? _g : _a;
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Opacity(
      opacity: onTap == null ? .45 : 1,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? const Color(0x1A3BE27A) : null,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: col, width: primary ? 2 : 1.5),
        ),
        child: Text(label, maxLines: 1, style: _sans(12, b: true, ls: 1, c: col, h: 1)),
      ),
    ),
  );
}

Widget _option(ClaudeAskOption o, bool on, bool multi) => AnimatedContainer(
  duration: const Duration(milliseconds: 120),
  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
  decoration: BoxDecoration(
    color: on ? const Color(0x2637D6FF) : null,
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: on ? _c : _fr, width: on ? 2 : 1),
  ),
  child: Row(
    children: [
      if (multi) ...[
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(color: on ? _c : null, border: Border.all(color: on ? _c : _gy, width: 1.5)),
          child: on ? const Center(child: DpIcon('check', size: 12, color: _bg, stroke: 2.8)) : null,
        ),
        const SizedBox(width: 9),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.label, style: _sans(13, b: true, c: on ? _c : _w)),
            if (o.description.isNotEmpty)
              Text(o.description, style: _sans(11.5, c: _gy, h: 1.25), maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    ],
  ),
);

Widget _chip(String s) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
  decoration: BoxDecoration(border: Border.all(color: _m), borderRadius: BorderRadius.circular(2)),
  child: Text(s.toUpperCase(), style: _sans(10, b: true, ls: .9, c: _m)),
);

Widget _field(Widget f) => Container(
  padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
  decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(3), border: Border.all(color: _c, width: 1.5)),
  child: f,
);

Widget _countdown(ClaudeAskItem i, DateTime now, bool low) {
  final col = low ? _a : _c;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(askLeftLabel(i, now).toUpperCase(), style: _mono(12, b: true, c: col)),
      const SizedBox(width: 6),
      AskRing(value: askLeftFraction(i, now), color: col, track: _fr, size: 18, stroke: 2.5, square: true),
    ],
  );
}

Widget _done(String what) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    const DpIcon('check', size: 15, color: _g, stroke: 2.4),
    const SizedBox(width: 6),
    Text('${what.toUpperCase()} · WAITING FOR CLAUDE', style: _caps(_g)),
  ],
);

final cockpitAskLook = AskLook(
  card: _card,
  icon: _icon,
  title: _sans(13.5, b: true),
  sub: _caps(),
  code: _code,
  detail: _sans(12, c: _gy),
  question: _sans(13, b: true, h: 1.3),
  button: _button,
  option: _option,
  chip: _chip,
  pickAny: _caps(),
  hint: _mono(12.5, c: _gy),
  fieldText: _mono(12.5, c: _c),
  field: _field,
  countdown: _countdown,
  done: _done,
  other: 'OTHER…',
  otherStyle: _caps(_c),
  allow: 'ALLOW',
  deny: 'DENY',
  send: 'SEND',
  sending: 'SENDING…',
);
