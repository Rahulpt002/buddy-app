// Blueprint: Claude Code waiting on you. A red revision-cloud note in the title block ("Claude
// needs you" and what), and an Approvals drawing on the Claude page: cards framed in line work,
// the command in Overpass Mono on a darker plate, drafting buttons, the picked option filled in
// line colour; Claude's own questions marked up in red. Behaviour: mcbt_ask_kit.dart.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import '../widgets/common.dart';
import 'blueprint.dart';
import 'mcbt_ask_kit.dart';

const _ln = BlueprintSkin.ln, _ln2 = BlueprintSkin.ln2, _ln3 = BlueprintSkin.ln3;
const _cy = BlueprintSkin.cy, _red = BlueprintSkin.red, _bp = BlueprintSkin.bp;
const _plate = Color(0xFF0B2F55);

TextStyle _sans(double size, {FontWeight w = FontWeight.w500, Color c = _ln, double? h}) =>
    TextStyle(fontFamily: BlueprintSkin.sans, fontSize: size, fontWeight: w, color: c, height: h);
TextStyle _m(double size, {FontWeight w = FontWeight.w500, Color c = _ln, double? h}) => BlueprintSkin.m(size, w: w, c: c, h: h);

/// A revision cloud along the rectangle inset by [m] (like the sheets' `.cloudw`).
Path _cloudPath(Size s, {double r = 6, double m = 3}) {
  final w = s.width, h = s.height;
  final pts = [Offset(m, m), Offset(w - m, m), Offset(w - m, h - m), Offset(m, h - m), Offset(m, m)];
  final d = Path()..moveTo(m, m);
  for (var k = 0; k < 4; k++) {
    final a = pts[k], b = pts[k + 1];
    final len = (b - a).distance;
    final n = math.max(1, (len / (2 * r)).round());
    final rr = len / n / 2 + .5;
    for (var i = 1; i <= n; i++) {
      d.arcToPoint(Offset.lerp(a, b, i / n)!, radius: Radius.circular(rr));
    }
  }
  return d;
}

class _CloudPainter extends CustomPainter {
  const _CloudPainter(this.c, this.width);
  final Color c;
  final double width;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    _cloudPath(size),
    Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = width,
  );
  @override
  bool shouldRepaint(_CloudPainter o) => o.c != c || o.width != width;
}

/// A revision triangle (the markup that flags a change).
class _Tri extends CustomPainter {
  const _Tri();
  @override
  void paint(Canvas c, Size s) => c.drawPath(
    Path()
      ..moveTo(s.width / 2, 1)
      ..lineTo(s.width - 1, s.height - 1)
      ..lineTo(1, s.height - 1)
      ..close(),
    Paint()
      ..color = _red
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4,
  );
  @override
  bool shouldRepaint(_Tri o) => false;
}

Widget _tri(String n) => SizedBox(
  width: 16,
  height: 14,
  child: CustomPaint(
    painter: const _Tri(),
    child: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(n, textAlign: TextAlign.center, style: _m(8.5, w: FontWeight.w700, c: _red, h: 1.2)),
    ),
  ),
);

/// The title block's note: a red revision cloud with "Claude needs you" and what's waiting.
/// [compact]: the bottom strip's cell (triangle with the count and the Claude mark only).
/// Hidden on the Claude page itself.
class BlueprintAskNote extends ConsumerWidget {
  const BlueprintAskNote({super.key, required this.current, required this.onOpen, this.compact = false});
  final PageId current;
  final ValueChanged<PageId> onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = askWaiting(ref);
    if (items.isEmpty || current == PageId.claude) return const SizedBox.shrink();
    final body = compact
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _tri('${items.length}'),
                const SizedBox(width: 5),
                const DpIcon('claude', size: 15, stroke: 2, color: _red),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(11, 8, 10, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Claude needs you',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _sans(11.5, w: FontWeight.w800, c: _red, h: 1.3),
                ),
                const SizedBox(height: 3),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _tri('${items.length}'),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        askBannerText(items),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _m(9.5, c: _ln, h: 1.3),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
    return Semantics(
      button: true,
      label: 'Claude needs you. ${askBannerText(items)}. Open the Claude sheet.',
      child: Press(
        key: const ValueKey('ask-banner'),
        scale: .98,
        onTap: () => askOpenClaude(context, items, onOpen: onOpen),
        child: AskBlink(
          period: const Duration(milliseconds: 1600),
          builder: (context, v) => CustomPaint(
            painter: _CloudPainter(Color.lerp(_red.withValues(alpha: .55), _red, v)!, 1.2 + .6 * v),
            child: body,
          ),
        ),
      ),
    );
  }
}

/// The Claude sheet's Approvals drawing (title with the drafting underline, then the cards).
class BlueprintApprovals extends ConsumerWidget {
  const BlueprintApprovals({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = askWaiting(ref).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BpTitle('Approvals', sub: '$n waiting · answering at the desk works too', color: _ln),
        const SizedBox(height: 4),
        Expanded(child: AskList(look: blueprintAskLook, spacing: 10)),
      ],
    );
  }
}

Widget _card(ClaudeAskItem i, Widget child) {
  final body = Container(
    padding: const EdgeInsets.fromLTRB(11, 9, 11, 11),
    decoration: BoxDecoration(border: Border.all(color: i.isQuestion ? _red : _ln, width: 1.2)),
    child: child,
  );
  return body;
}

Widget _icon(ClaudeAskItem i) {
  final col = i.isQuestion ? _red : _ln;
  return Container(
    width: 28,
    height: 28,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: col, width: 1.5)),
    child: DpIcon(askIcon(i), size: 15, stroke: 1.8, color: col),
  );
}

Widget _code(String text) => Container(
  padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
  constraints: const BoxConstraints(maxHeight: 12 * 1.4 * 4 + 12),
  decoration: BoxDecoration(color: _plate, border: Border.all(color: _ln3)),
  child: SingleChildScrollView(child: SelectableText(text, style: _m(12, h: 1.4))),
);

/// Drafting button: outline in line weight with cyan construction corners; the primary one
/// is filled in line colour.
Widget _button(String label, VoidCallback? onTap, {required bool primary}) => Press(
  onTap: onTap,
  child: Opacity(
    opacity: onTap == null ? .55 : 1,
    child: CustomPaint(
      foregroundPainter: const _Corners(),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? _ln : const Color(0x00000000),
          border: Border.all(color: _ln, width: 1.5),
        ),
        child: Text(label, maxLines: 1, style: _sans(12.5, w: FontWeight.w700, c: primary ? _bp : _ln)),
      ),
    ),
  ),
);

class _Corners extends CustomPainter {
  const _Corners();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = _cy
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    c.drawPath(
      Path()
        ..moveTo(-4.25, 1)
        ..lineTo(-4.25, -4.25)
        ..lineTo(1, -4.25),
      p,
    );
    c.drawPath(
      Path()
        ..moveTo(s.width + 4.25, s.height - 1)
        ..lineTo(s.width + 4.25, s.height + 4.25)
        ..lineTo(s.width - 1, s.height + 4.25),
      p,
    );
  }

  @override
  bool shouldRepaint(_Corners o) => false;
}

Widget _option(ClaudeAskOption o, bool on, bool multi) => AnimatedContainer(
  duration: const Duration(milliseconds: 120),
  padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
  decoration: BoxDecoration(color: on ? _ln : null, border: Border.all(color: on ? _ln : _ln2, width: on ? 1.5 : 1)),
  child: Row(
    children: [
      if (multi) ...[
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(border: Border.all(color: on ? _bp : _ln2, width: 1.4)),
          child: on ? const Center(child: DpIcon('check', size: 12, color: _bp, stroke: 2.6)) : null,
        ),
        const SizedBox(width: 9),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.label, style: _sans(13, w: FontWeight.w700, c: on ? _bp : _ln)),
            if (o.description.isNotEmpty)
              Text(
                o.description,
                style: _m(10.5, c: on ? const Color(0xCC0F3A66) : _ln2, h: 1.3),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    ],
  ),
);

Widget _chip(String s) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    _tri('Q'),
    const SizedBox(width: 4),
    Text(s, style: _m(10.5, w: FontWeight.w700, c: _red)),
  ],
);

Widget _field(Widget f) => Container(
  padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
  decoration: BoxDecoration(color: _plate, border: Border.all(color: _cy, width: 1.2)),
  child: f,
);

Widget _countdown(ClaudeAskItem i, DateTime now, bool low) {
  final col = low ? _red : _cy;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(askLeftLabel(i, now), style: _m(11, w: FontWeight.w600, c: col)),
      const SizedBox(width: 6),
      AskRing(value: askLeftFraction(i, now), color: col, track: _ln3, size: 18, stroke: 1.6, square: true),
    ],
  );
}

Widget _done(String what) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    const DpIcon('check', size: 15, color: _cy, stroke: 2.2),
    const SizedBox(width: 6),
    Text('$what · waiting for Claude', style: _m(11.5, c: _ln2)),
  ],
);

final blueprintAskLook = AskLook(
  card: _card,
  icon: _icon,
  title: _sans(13.5, w: FontWeight.w700),
  sub: _m(10, c: _ln2),
  code: _code,
  detail: _sans(12, c: _ln2),
  question: _sans(13, w: FontWeight.w600, h: 1.3),
  button: _button,
  option: _option,
  chip: _chip,
  pickAny: _m(10, c: _ln2),
  hint: _m(12, c: _ln2),
  fieldText: _m(12),
  field: _field,
  countdown: _countdown,
  done: _done,
  otherStyle: _sans(12, w: FontWeight.w700, c: _cy),
);
