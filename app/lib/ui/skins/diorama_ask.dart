// Claude Code waiting on you, in the diorama: a coral keycap pill in the top bar and an
// Approvals card on the Claude page (soft trays, keycap options and buttons that press down),
// in the light and dark rooms alike. Behaviour and payloads are shared (ask_styled.dart).
part of 'diorama_pages.dart';

const _dioMono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: Color(0xFFF1F2F8));

/// The top bar's "Claude needs you" keycap: coral, with the Claude mark bobbing on a white
/// cap; tap opens the Claude page at that card. Hidden on the Claude page.
class DioAskBanner extends ConsumerWidget {
  const DioAskBanner({super.key, required this.current, required this.onOpen});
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
        onTap: () => askOpenClaude(items, onOpen),
        child: LayoutBuilder(
          // the bar's free space varies: the whole line, "Claude needs you", or just the cap
          builder: (context, box) {
            final d = Dio.of(context);
            final words = box.maxWidth >= 150, detail = box.maxWidth >= 260;
            return Container(
              height: 30,
              padding: EdgeInsets.fromLTRB(4, 0, words ? 13 : 4, 0),
              decoration: BoxDecoration(
                color: Dio.coral,
                borderRadius: BorderRadius.circular(99),
                boxShadow: const [BoxShadow(color: Dio.coralSh, offset: Offset(0, 3))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AskPulse(
                    builder: (context, t) => Transform.translate(
                      offset: Offset(0, -1.5 * t),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Dio.white,
                          boxShadow: [BoxShadow(color: Dio.coralSh, offset: Offset(0, 1 + 1.5 * t))],
                        ),
                        child: const Center(child: DpIcon('claude', size: 13, color: Dio.claude, stroke: 2.2)),
                      ),
                    ),
                  ),
                  if (words) ...[
                    const SizedBox(width: 8),
                    Text(
                      'Claude needs you',
                      style: d.t(13, w: FontWeight.w600, c: Dio.white, h: 1),
                    ),
                  ],
                  if (detail)
                    Flexible(
                      child: Text(
                        ' · ${askBannerText(items)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: d.t(12.5, c: const Color(0xE6FFFFFF), h: 1),
                      ),
                    )
                  else if (words && items.length > 1)
                    Text(' · ${items.length}', style: d.t(12.5, c: const Color(0xE6FFFFFF), h: 1)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The Claude page while Claude Code waits: the Approvals card takes the page.
class _ClaudeOrAsk extends ConsumerWidget {
  const _ClaudeOrAsk();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      askWaiting(ref).isNotEmpty ? StyledApprovals(look: _dioAsk) : const _Claude();
}

/// A keycap: [on] sinks 2 px onto a thinner shadow (the hotbar's look).
BoxDecoration _cap(Dio d, {required bool on, required bool coral, double r = 14}) => BoxDecoration(
  color: coral ? Dio.coral : d.hot,
  borderRadius: BorderRadius.circular(r),
  boxShadow: [BoxShadow(color: coral ? Dio.coralSh : d.hotsh, offset: Offset(0, on ? 1 : 3))],
);

final _dioAsk = AskLook(
  frame: (context, count, list) {
    final d = Dio.of(context);
    return _card(
      d,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Approvals', style: d.t(16, w: FontWeight.w600, h: 1.2)),
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 24),
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                alignment: Alignment.center,
                decoration: _cap(d, on: false, coral: true, r: 8),
                child: Text(
                  '$count',
                  style: d.t(12.5, w: FontWeight.w600, c: Dio.white, h: 1),
                ),
              ),
              const Spacer(),
              _lab(d, 'Answering at the desk works too'),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(child: list),
        ],
      ),
      pad: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    );
  },
  card: (context, item, child) {
    final d = Dio.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(color: d.soft, borderRadius: BorderRadius.circular(16)),
      child: child,
    );
  },
  heading: (context, item, countdown) {
    final d = Dio.of(context);
    return Row(
      children: [
        Container(
          width: 34,
          height: 31,
          decoration: _cap(d, on: false, coral: item.isQuestion, r: 10),
          child: Center(child: DpIcon(askIcon(item), size: 16, stroke: 2, color: item.isQuestion ? Dio.white : d.ink)),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                askTitle(item),
                style: d.t(15, w: FontWeight.w600, h: 1.25),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              _lab(
                d,
                [
                  if (item.project.isNotEmpty) item.project,
                  if (!item.isQuestion && item.tool.isNotEmpty) item.tool,
                ].join(' · '),
              ),
            ],
          ),
        ),
        countdown,
      ],
    );
  },
  countdown: (context, item, now) {
    final d = Dio.of(context);
    final low = askLeft(item, now).inSeconds < 20;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          askLeftLabel(item, now),
          style: d.t(12.5, w: FontWeight.w600, c: low ? Dio.coral : d.mu),
        ),
        const SizedBox(width: 7),
        SizedBox(
          width: 22,
          height: 22,
          child: CustomPaint(painter: _DioRing(askLeftFraction(item, now), low ? Dio.coral : Dio.teal, d.track)),
        ),
      ],
    );
  },
  code: (context, text) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 16),
    decoration: BoxDecoration(
      // an ink slab; deeper than the card in the dark room so it keeps its edge
      color: Dio.of(context).dark ? const Color(0xFF10121C) : const Color(0xFF2B2D42),
      borderRadius: BorderRadius.circular(12),
    ),
    child: SingleChildScrollView(child: SelectableText(text, style: _dioMono)),
  ),
  detail: (context, text) => _lab(Dio.of(context), text, lines: 2, size: 12.5),
  button: (context, {key, required label, onTap, solid = false}) => KeyedSubtree(
    key: key,
    child: _Btn(label: label, onTap: onTap, kind: solid ? _K.coral : _K.soft, h: 38),
  ),
  question: (context, q) {
    final d = Dio.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (q.header.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(color: Dio.mustard, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  q.header,
                  style: d.t(11.5, w: FontWeight.w600, c: const Color(0xFF2B2D42), h: 1.3),
                ),
              ),
            if (q.multiSelect) _lab(d, 'Pick any'),
          ],
        ),
        const SizedBox(height: 4),
        Text(q.question, style: d.t(14.5, w: FontWeight.w600, h: 1.3)),
      ],
    );
  },
  option: (context, {required key, required option, required on, required multi, onTap}) {
    final d = Dio.of(context);
    final fg = on ? Dio.white : d.ink;
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        transform: Matrix4.translationValues(0, on ? 2 : 0, 0),
        decoration: _cap(d, on: on, coral: on),
        child: Row(
          children: [
            if (multi) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: on ? Dio.white : d.mu, width: 1.6),
                ),
                child: on ? const Center(child: DpIcon('check', size: 12, color: Dio.white, stroke: 2.6)) : null,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.label,
                    style: d.t(14, w: FontWeight.w600, c: fg, h: 1.25),
                  ),
                  if (option.description.isNotEmpty)
                    Text(
                      option.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: d.t(12, c: on ? const Color(0xD9FFFFFF) : d.mu, h: 1.25),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  },
  other: (context, onTap) => Press(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: Text(
        'Other…',
        style: Dio.of(context).t(13, w: FontWeight.w600, c: Dio.coral),
      ),
    ),
  ),
  field: (context, {required key, required onChanged, required onSubmit}) {
    final d = Dio.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: d.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Dio.coral, width: 1.5),
      ),
      child: TextField(
        key: key,
        autofocus: true,
        maxLines: 3,
        minLines: 1,
        style: d.t(14),
        cursorColor: Dio.coral,
        decoration: InputDecoration.collapsed(
          hintText: 'Your answer',
          hintStyle: d.t(14, c: d.mu),
        ),
        onChanged: onChanged,
        onSubmitted: (_) => onSubmit(),
      ),
    );
  },
  done: (context, what) {
    final d = Dio.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const DpIcon('check', size: 16, color: Dio.leaf, stroke: 2.4),
        const SizedBox(width: 6),
        Text(
          '$what · waiting for Claude',
          style: d.t(13, w: FontWeight.w600, c: d.mu),
        ),
      ],
    );
  },
);

/// The countdown: a ring on the track colour that empties as the wait runs out.
class _DioRing extends CustomPainter {
  const _DioRing(this.v, this.c, this.track);
  final double v;
  final Color c, track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    canvas.drawArc(
      r,
      0,
      2 * math.pi,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
    canvas.drawArc(
      r,
      -math.pi / 2,
      2 * math.pi * v,
      false,
      Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.5,
    );
  }

  @override
  bool shouldRepaint(_DioRing o) => o.v != v || o.c != c || o.track != track;
}
