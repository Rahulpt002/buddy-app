// Claude Code approvals on Ink: black ink on paper, 2 px outlines, the chosen option inverted to
// solid ink, a solid ink strip as the banner; nothing animates (e-paper, concept 4).
import 'package:material_ui/material_ui.dart';

import '../../core/claude_ask.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import '../widgets/ask_themed.dart';
import 'ink.dart';

const inkAsk = _InkAsk();

class _InkAsk extends AskKit {
  const _InkAsk();
  static const _t = InkSkin.t;
  static const _ink = InkSkin.ink, _paper = InkSkin.paper;
  static const _mono = TextStyle(fontFamily: 'Overpass Mono', fontSize: 12.5, height: 1.35, color: InkSkin.ink, fontWeight: FontWeight.w600);

  @override
  TextStyle text(double size, {FontWeight w = FontWeight.w500, Color? c, double? h}) =>
      _t.t(size, w: w == FontWeight.w500 ? FontWeight.w600 : w, c: c ?? _ink, h: h);
  @override
  TextStyle get mono => _mono;
  @override
  Color get fg => _ink;
  @override
  Color get muted => InkSkin.ink2;
  @override
  Color get faint => InkSkin.ink3;
  @override
  bool get animate => false;

  /// In the left menu above the noise switch: a solid ink block (the menu scrolls to make room).
  @override
  Widget banner(BuildContext context, List<ClaudeAskItem> items, double maxWidth) => Container(
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
        decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(9)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(
              width: 18,
              height: 18,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: _paper),
              child: const Center(child: DpIcon('claude', size: 11, color: _ink, stroke: 2.6)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(items.length > 1 ? '${items.length} waiting' : 'Waiting',
                  style: _t.t(11, w: FontWeight.w700, c: const Color(0xFFC9CAC5)), maxLines: 1),
            ),
          ]),
          const SizedBox(height: 4),
          Text('Claude needs you', style: _t.d(13.5, w: FontWeight.w800, c: _paper, h: 1.1)),
          if (items.length == 1) ...[
            const SizedBox(height: 2),
            Text(askTitle(items.first),
                style: _t.t(11, w: FontWeight.w600, c: const Color(0xFFC9CAC5), h: 1.2),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ],
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Open', style: _t.t(12, w: FontWeight.w800, c: _paper)),
            const SizedBox(width: 4),
            const DpIcon('next', size: 10, color: _paper, stroke: 2.4),
          ]),
        ]),
      );

  @override
  Widget section(BuildContext context, {required Widget header, required Widget body}) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: _paper,
          borderRadius: BorderRadius.circular(_t.radius),
          border: Border.all(color: _ink, width: 2),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          Container(height: 2, color: _ink, margin: const EdgeInsets.only(top: 8, bottom: 10)),
          Expanded(child: body),
        ]),
      );

  @override
  Widget card(BuildContext context, ClaudeAskItem item, Widget child) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: _paper,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: item.isQuestion ? _ink : InkSkin.ink2, width: item.isQuestion ? 2 : 1.5),
        ),
        child: child,
      );

  @override
  Widget mark(ClaudeAskItem item) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: item.isQuestion ? _ink : _paper,
          border: Border.all(color: _ink, width: 2),
        ),
        child: Center(child: DpIcon(askIcon(item), size: 15, stroke: 2.2, color: item.isQuestion ? _paper : _ink)),
      );

  @override
  Widget count(int n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(99)),
        child: Text('$n', style: _t.t(12, w: FontWeight.w800, c: _paper)),
      );

  @override
  Widget chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: _ink, width: 1.5)),
        child: Text(text, style: _t.t(11, w: FontWeight.w800, c: _ink)),
      );

  @override
  Widget code(String text) => Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 14),
        decoration: BoxDecoration(
          color: InkSkin.t.surface2,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _ink, width: 1.5),
        ),
        child: SingleChildScrollView(child: SelectableText(text, style: _mono)),
      );

  @override
  Widget button(String label, VoidCallback? onTap, {bool primary = false, Key? key}) => GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: primary ? _ink : _paper,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: _ink, width: 2),
            ),
            child: Text(label, style: _t.t(13.5, w: FontWeight.w800, c: primary ? _paper : _ink, h: 1)),
          ),
        ),
      );

  @override
  Widget option(ClaudeAskOption o, {required bool on, required bool multi, VoidCallback? onTap, Key? key}) =>
      GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: on ? _ink : _paper,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _ink, width: 2),
          ),
          child: Row(children: [
            if (multi) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: on ? _paper : null,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: on ? _paper : _ink, width: 2),
                ),
                child: on ? const Center(child: DpIcon('check', size: 13, color: _ink, stroke: 3)) : null,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.label, style: _t.t(13.5, w: FontWeight.w800, c: on ? _paper : _ink)),
                if (o.description.isNotEmpty)
                  Text(o.description,
                      style: _t.t(12, w: FontWeight.w600, c: on ? const Color(0xFFC9CAC5) : InkSkin.ink2, h: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget field(Widget input) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
        decoration: BoxDecoration(
          color: _paper,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _ink, width: 2),
        ),
        child: input,
      );

  @override
  Widget countdown(double frac, String label, bool low) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: _t.t(12, w: low ? FontWeight.w800 : FontWeight.w700, c: _ink)),
        const SizedBox(width: 6),
        AskRing(frac: frac, color: _ink, track: InkSkin.t.surface2, stroke: 3),
      ]);

  @override
  Widget sent(String what) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        const DpIcon('check', size: 16, color: _ink, stroke: 2.8),
        const SizedBox(width: 6),
        Text('$what · waiting for Claude', style: _t.t(13, w: FontWeight.w700, c: InkSkin.ink2)),
      ]);
}
