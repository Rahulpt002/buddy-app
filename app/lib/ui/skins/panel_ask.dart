// Claude Code approvals on Panel: a recessed LCD window with the requests in it, physical keys for
// Deny / Allow / the options (a lit LED on the key that's chosen), an annunciator strip as the
// banner (concept 3).
import 'package:material_ui/material_ui.dart';

import '../../core/claude_ask.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import '../widgets/ask_themed.dart';
import 'panel.dart';

const panelAsk = _PanelAsk();

class _PanelAsk extends AskKit {
  const _PanelAsk();
  static const _t = PanelSkin.t;
  static const _mono = TextStyle(fontFamily: 'B612 Mono', fontSize: 12.5, height: 1.35, color: PanelSkin.a);

  @override
  TextStyle text(double size, {FontWeight w = FontWeight.w500, Color? c, double? h}) =>
      _t.t(size, w: w, c: c ?? PanelSkin.wink, h: h);
  @override
  TextStyle get mono => _mono;
  @override
  Color get fg => PanelSkin.wink;
  @override
  Color get muted => PanelSkin.wdim;
  @override
  Color get faint => const Color(0xFF5A625D);

  @override
  Widget banner(BuildContext context, List<ClaudeAskItem> items, double maxWidth) => Container(
        height: 38,
        padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
        decoration: BoxDecoration(
          color: PanelSkin.win,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF000000)),
          boxShadow: const [BoxShadow(color: Color(0xBFFFFFFF), offset: Offset(0, 1))],
        ),
        child: Row(children: [
          const _Blink(),
          const SizedBox(width: 10),
          Text('CLAUDE NEEDS YOU', style: _t.d(16, w: FontWeight.w700, c: PanelSkin.a, ls: .6)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(askBannerText(items),
                style: _t.t(12.5, c: PanelSkin.wink), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (items.length == 1 && items.first.project.isNotEmpty && maxWidth >= 480) ...[
            const SizedBox(width: 8),
            Text(items.first.project, style: _t.t(11, w: FontWeight.w600, c: PanelSkin.wdim), maxLines: 1),
          ],
          const SizedBox(width: 10),
          // a little OPEN key at the end of the strip
          const _KeyCap(height: 28, padding: EdgeInsets.symmetric(horizontal: 12), child: Text('OPEN')),
        ]),
      );

  @override
  Widget section(BuildContext context, {required Widget header, required Widget body}) => PanelSkin.window(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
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
          color: const Color(0xFF181B1E),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: item.isQuestion ? PanelSkin.a.withValues(alpha: .5) : PanelSkin.wline),
        ),
        child: child,
      );

  @override
  Widget mark(ClaudeAskItem item) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: PanelSkin.off,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: PanelSkin.wline),
        ),
        child: Stack(children: [
          Center(child: DpIcon(askIcon(item), size: 16, stroke: 1.8, color: item.isQuestion ? PanelSkin.a : PanelSkin.wink)),
          Positioned(top: 3, right: 3, child: PanelSkin.led(item.isQuestion ? PanelSkin.a : PanelSkin.sig, size: 4)),
        ]),
      );

  @override
  Widget count(int n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: PanelSkin.off, borderRadius: BorderRadius.circular(4)),
        child: Text('$n', style: _t.d(14, w: FontWeight.w700, c: PanelSkin.a)),
      );

  @override
  Widget chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(border: Border.all(color: PanelSkin.wdim), borderRadius: BorderRadius.circular(3)),
        child: Text(text.toUpperCase(), style: _t.t(10.5, w: FontWeight.w700, c: PanelSkin.wdim)),
      );

  @override
  Widget code(String text) => Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 14),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0B0C),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: PanelSkin.wline),
        ),
        child: SingleChildScrollView(
          child: SelectableText(text, style: _mono.copyWith(shadows: const [Shadow(color: Color(0x59FFB21E), blurRadius: 8)])),
        ),
      );

  @override
  Widget button(String label, VoidCallback? onTap, {bool primary = false, Key? key}) =>
      _Key(key: key, onTap: onTap, lit: primary, child: Text(label));

  @override
  Widget option(ClaudeAskOption o, {required bool on, required bool multi, VoidCallback? onTap, Key? key}) => _Key(
        key: key,
        onTap: onTap,
        down: on,
        lit: on,
        height: o.description.isEmpty ? 40 : 52,
        align: MainAxisAlignment.start,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.label, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (o.description.isNotEmpty)
              Text(o.description,
                  style: _t.t(11.5, c: PanelSkin.lab, h: 1.2), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      );

  @override
  Widget field(Widget input) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF0A0B0C),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: PanelSkin.a.withValues(alpha: .6)),
        ),
        child: input,
      );

  @override
  Widget countdown(double frac, String label, bool low) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: _t.d(15, w: FontWeight.w600, c: low ? PanelSkin.r : PanelSkin.a)),
        const SizedBox(width: 6),
        AskRing(frac: frac, color: low ? PanelSkin.r : PanelSkin.a, track: PanelSkin.off),
      ]);

  @override
  Widget sent(String what) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        PanelSkin.led(PanelSkin.g),
        const SizedBox(width: 8),
        Text('${what.toUpperCase()} · WAITING FOR CLAUDE', style: _t.t(12, w: FontWeight.w700, c: PanelSkin.wdim)),
      ]);
}

/// The banner's light: blinks like an annunciator lamp.
class _Blink extends StatefulWidget {
  const _Blink();
  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .35, end: 1.0).animate(_c),
        child: PanelSkin.led(PanelSkin.sig, size: 9),
      );
}

/// A light key cap (`.key`), drawn without the tap.
class _KeyCap extends StatelessWidget {
  const _KeyCap({required this.child, this.height = 38, this.padding = const EdgeInsets.symmetric(horizontal: 16),
      this.down = false, this.lit = false, this.align = MainAxisAlignment.center});
  final Widget child;
  final double height;
  final EdgeInsets padding;
  final bool down, lit;
  final MainAxisAlignment align;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        height: height,
        padding: padding,
        alignment: align == MainAxisAlignment.start ? Alignment.centerLeft : Alignment.center,
        transform: Matrix4.translationValues(0, down ? 2 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: down ? const [Color(0xFFD6D9DC), Color(0xFFE3E5E8)] : const [Color(0xFFF1F2F4), Color(0xFFDCDFE2)],
          ),
          border: down ? const Border(top: BorderSide(color: Color(0x2E000000), width: 1.5)) : null,
          boxShadow: down
              ? const [BoxShadow(color: Color(0xFF9DA2A8), offset: Offset(0, .5))]
              : const [
                  BoxShadow(color: Color(0xFF9DA2A8), offset: Offset(0, 2.5)),
                  BoxShadow(color: Color(0x33000000), offset: Offset(0, 4), blurRadius: 6),
                ],
        ),
        child: DefaultTextStyle(
          style: PanelSkin.t.t(13, w: FontWeight.w700, c: PanelSkin.ink, h: 1.1),
          child: Row(mainAxisAlignment: align, mainAxisSize: MainAxisSize.min, children: [
            if (lit) ...[PanelSkin.led(PanelSkin.sig, size: 7), const SizedBox(width: 8)],
            Flexible(child: child),
          ]),
        ),
      );
}

/// A physical key that goes down while pressed; [down] latches it (a chosen option).
class _Key extends StatefulWidget {
  const _Key({super.key, required this.child, this.onTap, this.down = false, this.lit = false, this.height = 40,
      this.padding = const EdgeInsets.symmetric(horizontal: 16), this.align = MainAxisAlignment.center});
  final Widget child;
  final VoidCallback? onTap;
  final bool down, lit;
  final double height;
  final EdgeInsets padding;
  final MainAxisAlignment align;
  @override
  State<_Key> createState() => _KeyState();
}

class _KeyState extends State<_Key> {
  bool _press = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => _press = true),
        onTapUp: (_) => setState(() => _press = false),
        onTapCancel: () => setState(() => _press = false),
        onTap: widget.onTap,
        child: Opacity(
          opacity: widget.onTap == null && !widget.down ? .55 : 1,
          child: _KeyCap(
            height: widget.height,
            padding: widget.padding,
            down: widget.down || _press,
            lit: widget.lit,
            align: widget.align,
            child: widget.child,
          ),
        ),
      );
}
