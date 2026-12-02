// Claude Code approvals in Slate: dark surfaces, hairline borders, amber pills (concept 1).
import 'package:material_ui/material_ui.dart';

import '../../core/claude_ask.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import '../widgets/ask_themed.dart';
import '../widgets/common.dart';
import 'slate.dart';

const slateAsk = _SlateAsk();

class _SlateAsk extends AskKit {
  const _SlateAsk();
  static const _t = SlateSkin.t;
  static const _mono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: Color(0xFFE9EDF2));

  @override
  TextStyle text(double size, {FontWeight w = FontWeight.w500, Color? c, double? h}) => _t.t(size, w: w, c: c, h: h);
  @override
  TextStyle get mono => _mono;
  @override
  Color get fg => _t.text;
  @override
  Color get muted => _t.muted;
  @override
  Color get faint => _t.faint;

  @override
  Widget banner(BuildContext context, List<ClaudeAskItem> items, double maxWidth) => Container(
        height: 40,
        padding: const EdgeInsets.fromLTRB(8, 0, 14, 0),
        decoration: BoxDecoration(
          color: _t.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _t.claude.withValues(alpha: .55)),
        ),
        child: Row(children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _t.claude),
            child: const Center(child: DpIcon('claude', size: 15, color: Color(0xFF1B1408), stroke: 2.2)),
          ),
          const SizedBox(width: 10),
          Text('Claude needs you', style: _t.t(13.5, w: FontWeight.w700)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('· ${askBannerText(items)}',
                style: _t.t(13, c: _t.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (items.length == 1 && items.first.project.isNotEmpty && maxWidth >= 480) ...[
            const SizedBox(width: 8),
            Text(items.first.project, style: _t.t(12, c: _t.faint), maxLines: 1),
          ],
          const SizedBox(width: 10),
          Text('Open', style: _t.t(12.5, w: FontWeight.w700, c: _t.accent)),
          const SizedBox(width: 4),
          DpIcon('next', size: 11, color: _t.accent),
        ]),
      );

  @override
  Widget section(BuildContext context, {required Widget header, required Widget body}) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: _t.surface,
          borderRadius: BorderRadius.circular(_t.radius),
          border: Border.all(color: _t.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          header,
          const SizedBox(height: 10),
          Expanded(child: body),
        ]),
      );

  @override
  Widget card(BuildContext context, ClaudeAskItem item, Widget child) => Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: _t.surface2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: item.isQuestion ? _t.claude.withValues(alpha: .45) : _t.line),
        ),
        child: child,
      );

  @override
  Widget mark(ClaudeAskItem item) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(shape: BoxShape.circle, color: item.isQuestion ? _t.claude : _t.surface),
        child: Center(
          child: DpIcon(askIcon(item), size: 16, stroke: 2, color: item.isQuestion ? const Color(0xFF1B1408) : _t.text),
        ),
      );

  @override
  Widget count(int n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: _t.accent, borderRadius: BorderRadius.circular(99)),
        child: Text('$n', style: _t.t(11.5, w: FontWeight.w800, c: _t.onAccent)),
      );

  @override
  Widget chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(color: _t.accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: _t.t(11, w: FontWeight.w700, c: _t.accent)),
      );

  @override
  Widget code(String text) => Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 14),
        decoration: BoxDecoration(
          color: SlateSkin.railBg,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: _t.line),
        ),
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
              color: primary ? _t.accent : _t.surface,
              borderRadius: BorderRadius.circular(99),
              border: primary ? null : Border.all(color: _t.line),
            ),
            child: Text(label, style: _t.t(13.5, w: FontWeight.w700, c: primary ? _t.onAccent : _t.text)),
          ),
        ),
      );

  @override
  Widget option(ClaudeAskOption o, {required bool on, required bool multi, VoidCallback? onTap, Key? key}) => Press(
        key: key,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: on ? _t.accent : _t.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? _t.accent : _t.line),
          ),
          child: Row(children: [
            if (multi) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: on ? _t.onAccent : _t.muted, width: 1.6),
                ),
                child: on ? Center(child: DpIcon('check', size: 13, color: _t.onAccent, stroke: 2.6)) : null,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.label, style: _t.t(13.5, w: FontWeight.w700, c: on ? _t.onAccent : _t.text)),
                if (o.description.isNotEmpty)
                  Text(o.description,
                      style: _t.t(12, c: on ? const Color(0xB31B1408) : _t.muted, h: 1.25),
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
          color: SlateSkin.railBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _t.accent.withValues(alpha: .6)),
        ),
        child: input,
      );

  @override
  Widget countdown(double frac, String label, bool low) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: _t.t(11.5, w: FontWeight.w600, c: low ? _t.bad : _t.muted)),
        const SizedBox(width: 6),
        AskRing(frac: frac, color: low ? _t.bad : _t.accent, track: _t.line),
      ]);

  @override
  Widget sent(String what) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        DpIcon('check', size: 16, color: _t.ok, stroke: 2.4),
        const SizedBox(width: 6),
        Text('$what · waiting for Claude', style: _t.t(13, w: FontWeight.w600, c: _t.muted)),
      ]);
}
