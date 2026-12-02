// Mosaic: Claude Code waiting on you. A Claude-orange tile in the rail (with the count) and an
// Approvals tile on the Claude page; cards are dark tiles, the picked option and the main
// button take the page colour. Behaviour: mcbt_ask_kit.dart (same as Liquid's).
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import '../widgets/common.dart';
import 'mcbt_ask_kit.dart';
import 'mosaic.dart';

const _or = Color(0xFFFF6A2B); // --c-claude
const _dark = MosaicSkin.dark;
const _tile = Color(0xFF161618);
const _tile2 = Color(0xFF242427);
const _key = Color(0xFF34343A);
const _red = Color(0xFFFF5A5F);
const _green = Color(0xFF3DD68C);

TextStyle _s(double size, {FontWeight w = FontWeight.w600, Color? c, double h = 1.3, double wdth = 100}) => TextStyle(
  fontFamily: 'Archivo',
  fontSize: size,
  fontWeight: w,
  fontVariations: [FontVariation('wght', w.value.toDouble()), FontVariation('wdth', wdth)],
  color: c ?? MosaicSkin.t.text,
  height: h,
  leadingDistribution: TextLeadingDistribution.even,
);

const _mono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: Color(0xFFF4F4EF));

/// The rail tile: Claude orange, the Claude mark breathing, the count when several wait.
/// Hidden on the Claude page itself.
class MosaicAskTile extends ConsumerWidget {
  const MosaicAskTile({super.key, required this.current, required this.onOpen});
  final PageId current;
  final ValueChanged<PageId> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = askWaiting(ref);
    if (items.isEmpty || current == PageId.claude) return const SizedBox.shrink();
    return Semantics(
      button: true,
      label: 'Claude needs you. ${askBannerText(items)}. Open the Claude page.',
      child: Press(
        key: const ValueKey('ask-banner'),
        onTap: () => askOpenClaude(context, items, onOpen: onOpen),
        child: Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: AskBlink(
            builder: (context, v) => Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _or,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: [BoxShadow(color: _or.withValues(alpha: .25 + .4 * v), spreadRadius: 1 + 2.5 * v)],
                  ),
                  child: const DpIcon('claude', size: 18, stroke: 2.4, color: _dark),
                ),
                if (items.length > 1)
                  Positioned(
                    right: -5,
                    top: -5,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 17),
                      height: 17,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: MosaicSkin.t.text,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: const Color(0xFF000000), width: 2),
                      ),
                      child: Text('${items.length}', style: _s(10, w: FontWeight.w800, c: _dark, h: 1)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Claude page's Approvals tile: a dark tile, Claude-orange accents.
class MosaicApprovals extends ConsumerWidget {
  const MosaicApprovals({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = askWaiting(ref).length;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: _tile, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const DpIcon('claude', size: 13, color: _or),
              const SizedBox(width: 6),
              Text('Approvals', style: _s(12.5, c: MosaicSkin.t.muted)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(color: _or, borderRadius: BorderRadius.circular(99)),
                child: Text('$n', style: _s(11.5, w: FontWeight.w800, c: _dark)),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  'Answering at the desk works too',
                  style: _s(11.5, c: MosaicSkin.t.faint),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(child: AskList(look: mosaicAskLook, spacing: 8)),
        ],
      ),
    );
  }
}

Widget _card(ClaudeAskItem item, Widget child) => Container(
  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
  decoration: BoxDecoration(color: _tile2, borderRadius: BorderRadius.circular(16)),
  child: child,
);

Widget _icon(ClaudeAskItem i) => Container(
  width: 30,
  height: 30,
  alignment: Alignment.center,
  decoration: BoxDecoration(color: i.isQuestion ? _or : _key, borderRadius: BorderRadius.circular(10)),
  child: DpIcon(askIcon(i), size: 16, stroke: 2.1, color: i.isQuestion ? _dark : MosaicSkin.t.text),
);

Widget _code(String text) => Container(
  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
  constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 14),
  decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(12)),
  child: SingleChildScrollView(child: SelectableText(text, style: _mono)),
);

Widget _button(String label, VoidCallback? onTap, {required bool primary}) => Press(
  onTap: onTap,
  child: Opacity(
    opacity: onTap == null ? .5 : 1,
    child: Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: primary ? _or : _key, borderRadius: BorderRadius.circular(99)),
      child: Text(
        label,
        maxLines: 1,
        style: _s(13.5, w: FontWeight.w800, wdth: 110, c: primary ? _dark : MosaicSkin.t.text, h: 1),
      ),
    ),
  ),
);

Widget _option(ClaudeAskOption o, bool on, bool multi) => AnimatedContainer(
  duration: const Duration(milliseconds: 140),
  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
  decoration: BoxDecoration(color: on ? _or : _key, borderRadius: BorderRadius.circular(14)),
  child: Row(
    children: [
      if (multi) ...[
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: on ? _dark : null,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: on ? _dark : MosaicSkin.t.muted, width: 1.6),
          ),
          child: on ? const Center(child: DpIcon('check', size: 13, color: _or, stroke: 2.8)) : null,
        ),
        const SizedBox(width: 10),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.label, style: _s(13.5, w: FontWeight.w800, c: on ? _dark : MosaicSkin.t.text)),
            if (o.description.isNotEmpty)
              Text(
                o.description,
                style: _s(12, w: FontWeight.w500, c: on ? const Color(0xB30D0D0F) : MosaicSkin.t.muted, h: 1.25),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    ],
  ),
);

Widget _chip(String s) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
  decoration: BoxDecoration(border: Border.all(color: _or, width: 1.4), borderRadius: BorderRadius.circular(99)),
  child: Text(s, style: _s(11, w: FontWeight.w700, c: _or)),
);

Widget _field(Widget f) => Container(
  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
  decoration: BoxDecoration(color: _dark, borderRadius: BorderRadius.circular(14), border: Border.all(color: _or, width: 1.4)),
  child: f,
);

Widget _countdown(ClaudeAskItem i, DateTime now, bool low) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Text(askLeftLabel(i, now), style: _s(11.5, c: low ? _red : MosaicSkin.t.muted)),
    const SizedBox(width: 6),
    AskRing(value: askLeftFraction(i, now), color: low ? _red : _or, track: const Color(0x1FFFFFFF), size: 20, stroke: 3),
  ],
);

Widget _done(String what) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    const DpIcon('check', size: 16, color: _green, stroke: 2.4),
    const SizedBox(width: 6),
    Text('$what · waiting for Claude', style: _s(13, c: MosaicSkin.t.muted)),
  ],
);

final mosaicAskLook = AskLook(
  card: _card,
  icon: _icon,
  title: _s(14.5, w: FontWeight.w800),
  sub: _s(11.5, w: FontWeight.w500, c: MosaicSkin.t.muted),
  code: _code,
  detail: _s(12.5, w: FontWeight.w500, c: MosaicSkin.t.muted),
  question: _s(13.5, w: FontWeight.w700, h: 1.3),
  button: _button,
  option: _option,
  chip: _chip,
  pickAny: _s(11, w: FontWeight.w500, c: MosaicSkin.t.faint),
  hint: _s(13.5, w: FontWeight.w500, c: MosaicSkin.t.faint),
  fieldText: _s(13.5, w: FontWeight.w600),
  field: _field,
  countdown: _countdown,
  done: _done,
  otherStyle: _s(12.5, w: FontWeight.w700, c: _or),
);
