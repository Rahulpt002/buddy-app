// Claude Code approvals in Glow: text floating over the ambient light, soft lit panels, cream
// pills, a glowing Claude dot (concept 2). Fraunces for the headline, Manrope for the rest.
import 'package:material_ui/material_ui.dart';

import '../../core/claude_ask.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import '../widgets/ask_themed.dart';
import '../widgets/common.dart';
import 'glow.dart';

const glowAsk = _GlowAsk();

class _GlowAsk extends AskKit {
  const _GlowAsk();
  static const _t = GlowSkin.t;
  static const _tx = GlowSkin.tx;
  static const _base = GlowSkin.base;
  static const _mono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: _tx);

  @override
  TextStyle text(double size, {FontWeight w = FontWeight.w500, Color? c, double? h}) => _t.t(size, w: w, c: c, h: h);
  @override
  TextStyle get mono => _mono;
  @override
  Color get fg => _tx;
  @override
  Color get muted => _t.muted;
  @override
  Color get faint => _t.faint;

  static Widget _lit(Color c, {double size = 8}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: c, boxShadow: [BoxShadow(color: c, blurRadius: 10)]),
      );

  /// In the bottom strip next to the page names: a short lit pill (the nav scrolls to make room).
  @override
  Widget banner(BuildContext context, List<ClaudeAskItem> items, double maxWidth) => Container(
        height: 34,
        padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
        decoration: BoxDecoration(
          color: const Color(0x24F4EFE6),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: _t.claude.withValues(alpha: .6)),
          boxShadow: [BoxShadow(color: _t.claude.withValues(alpha: .25), blurRadius: 16)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _lit(_t.claude),
          const SizedBox(width: 9),
          Text('Claude needs you', style: _t.d(14, w: FontWeight.w600)),
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 190),
            child: Text(
              items.length > 1 ? '· ${items.length} waiting' : '· ${askTitle(items.first)}',
              style: _t.t(12.5, c: _t.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ]),
      );

  @override
  Widget section(BuildContext context, {required Widget header, required Widget body}) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        header,
        const SizedBox(height: 12),
        Expanded(child: body),
      ]);

  @override
  Widget card(BuildContext context, ClaudeAskItem item, Widget child) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: const Color(0x14F4EFE6),
          borderRadius: BorderRadius.circular(_t.radius),
          border: Border.all(color: item.isQuestion ? _t.claude.withValues(alpha: .4) : _t.line),
        ),
        child: child,
      );

  @override
  Widget mark(ClaudeAskItem item) => SizedBox(
        width: 30,
        height: 30,
        child: Center(
          child: item.isQuestion
              ? Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _t.claude,
                    boxShadow: [BoxShadow(color: _t.claude.withValues(alpha: .6), blurRadius: 12)],
                  ),
                  child: const Center(child: DpIcon('claude', size: 14, color: _base, stroke: 2.2)),
                )
              : DpIcon(askIcon(item), size: 19, stroke: 1.8, color: _tx),
        ),
      );

  @override
  Widget count(int n) => Row(mainAxisSize: MainAxisSize.min, children: [
        _lit(_t.claude, size: 6),
        const SizedBox(width: 6),
        Text('$n waiting', style: _t.t(12, w: FontWeight.w700, c: _t.claude)),
      ]);

  @override
  Widget chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: const Color(0x4DF4EFE6)),
        ),
        child: Text(text, style: _t.t(11, w: FontWeight.w700, c: _tx)),
      );

  @override
  Widget code(String text) => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 16),
        decoration: BoxDecoration(color: const Color(0x52000000), borderRadius: BorderRadius.circular(12)),
        child: SingleChildScrollView(child: SelectableText(text, style: _mono)),
      );

  @override
  Widget button(String label, VoidCallback? onTap, {bool primary = false, Key? key}) => Press(
        key: key,
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .55 : 1,
          child: Container(
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: primary ? _tx : const Color(0x00000000),
              borderRadius: BorderRadius.circular(99),
              border: primary ? null : Border.all(color: const Color(0x4DF4EFE6)),
            ),
            child: Text(label, style: _t.t(13.5, w: FontWeight.w700, c: primary ? _base : _tx)),
          ),
        ),
      );

  @override
  Widget option(ClaudeAskOption o, {required bool on, required bool multi, VoidCallback? onTap, Key? key}) => Press(
        key: key,
        scale: .98,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          decoration: BoxDecoration(
            color: on ? _tx : const Color(0x0FF4EFE6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? _tx : const Color(0x33F4EFE6)),
          ),
          child: Row(children: [
            if (multi) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? _base : _t.muted, width: 1.6)),
                child: on ? const Center(child: DpIcon('check', size: 12, color: _base, stroke: 2.6)) : null,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.label, style: _t.t(13.5, w: FontWeight.w700, c: on ? _base : _tx)),
                if (o.description.isNotEmpty)
                  Text(o.description,
                      style: _t.t(12, c: on ? const Color(0xB30A0D1C) : _t.muted, h: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget field(Widget input) => Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
        decoration: BoxDecoration(
          color: const Color(0x33000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x4DF4EFE6)),
        ),
        child: input,
      );

  @override
  Widget countdown(double frac, String label, bool low) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: _t.t(11.5, w: FontWeight.w600, c: low ? _t.warn : _t.muted)),
        const SizedBox(width: 6),
        AskRing(frac: frac, color: low ? _t.warn : _t.claude, track: const Color(0x26F4EFE6)),
      ]);

  @override
  Widget sent(String what) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _lit(_t.ok, size: 7),
        const SizedBox(width: 8),
        Text('$what · waiting for Claude', style: _t.t(13, w: FontWeight.w600, c: _t.muted)),
      ]);
}
