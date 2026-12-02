// Claude Code waiting on you, in Material 3 Expressive: a tonal "Claude needs you" chip
// beside the page title and an Approvals card on the Claude page (filled / tonal buttons,
// outlined option cards). Behaviour and payloads are shared (ask_styled.dart).
part of 'expressive_pages.dart';

const _xMono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: XC.on);

/// The app bar's chip: a tertiary-container pill with a breathing dot; tap opens the
/// Claude page at that card. Hidden on the Claude page.
class XAskBanner extends ConsumerWidget {
  const XAskBanner({super.key, required this.current, required this.onOpen});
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
        child: Container(
          height: 28,
          padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
          decoration: BoxDecoration(color: XC.terc, borderRadius: BorderRadius.circular(99)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AskPulse(
                builder: (context, t) => Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: XC.ter,
                    boxShadow: [
                      BoxShadow(
                        color: XC.ter.withValues(alpha: .15 + .35 * t),
                        blurRadius: 4 + 6 * t,
                      ),
                    ],
                  ),
                  child: const Center(child: DpIcon('claude', size: 12, color: XC.white, stroke: 2.2)),
                ),
              ),
              const SizedBox(width: 8),
              Text('Claude needs you', style: xt(13, w: 600, c: XC.onterc)),
              Flexible(
                child: Text(
                  ' · ${askBannerText(items)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: xt(12.5, w: 450, c: XC.onterc.withValues(alpha: .75)),
                ),
              ),
            ],
          ),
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
      askWaiting(ref).isNotEmpty ? StyledApprovals(look: _xAsk) : const _Claude();
}

/// M3 buttons: filled (primary) or tonal (secondary container), 40 tall, full pill.
Widget _xBtn(BuildContext context, {Key? key, required String label, VoidCallback? onTap, bool solid = false}) => Press(
  key: key,
  onTap: onTap,
  child: Opacity(
    opacity: onTap == null ? .38 : 1,
    child: Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: solid ? XC.pri : XC.secc, borderRadius: BorderRadius.circular(99)),
      child: Text(label, style: xt(14, w: 600, c: solid ? XC.onpri : XC.onsecc)),
    ),
  ),
);

final _xAsk = AskLook(
  gap: 8,
  frame: (context, count, list) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(color: XC.sc, borderRadius: BorderRadius.circular(26)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Approvals', style: xttl()),
            const SizedBox(width: 8),
            Container(
              constraints: const BoxConstraints(minWidth: 22),
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: XC.ter, borderRadius: BorderRadius.circular(99)),
              child: Text('$count', style: xt(12, w: 700, c: XC.white)),
            ),
            const Spacer(),
            Text('Answering at the desk works too', style: xlab()),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(child: list),
      ],
    ),
  ),
  card: (context, item, child) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(color: XC.surface, borderRadius: BorderRadius.circular(20)),
    child: child,
  ),
  heading: (context, item, countdown) => Row(
    children: [
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(shape: BoxShape.circle, color: item.isQuestion ? XC.terc : XC.secc),
        child: Center(
          child: DpIcon(askIcon(item), size: 17, stroke: 2, color: item.isQuestion ? XC.onterc : XC.onsecc),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(askTitle(item), style: xt(15.5, w: 600, opsz: 24), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              [
                if (item.project.isNotEmpty) item.project,
                if (!item.isQuestion && item.tool.isNotEmpty) item.tool,
              ].join(' · '),
              style: xlab(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      countdown,
    ],
  ),
  countdown: (context, item, now) {
    final low = askLeft(item, now).inSeconds < 20;
    final c = low ? XC.err : XC.pri;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(askLeftLabel(item, now), style: xt(12.5, w: 600, c: low ? XC.err : XC.onv)),
        const SizedBox(width: 8),
        SizedBox(width: 24, height: 24, child: CustomPaint(painter: _XRing(askLeftFraction(item, now), c))),
      ],
    );
  },
  code: (context, text) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 16),
    decoration: BoxDecoration(color: XC.sch, borderRadius: BorderRadius.circular(12)),
    child: SingleChildScrollView(child: SelectableText(text, style: _xMono)),
  ),
  detail: (context, text) => Text(
    text,
    style: xt(13, c: XC.onv),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  ),
  button: _xBtn,
  question: (context, q) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          if (q.header.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: XC.secc, borderRadius: BorderRadius.circular(8)),
              child: Text(q.header, style: xt(12, w: 600, c: XC.onsecc)),
            ),
          if (q.multiSelect) Text('Pick any', style: xlab()),
        ],
      ),
      const SizedBox(height: 6),
      Text(q.question, style: xt(14.5, w: 550, h: 1.3)),
    ],
  ),
  option: (context, {required key, required option, required on, required multi, onTap}) => Press(
    key: key,
    scale: .985,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: on ? XC.pric : null,
        borderRadius: BorderRadius.circular(on ? 22 : 16),
        border: Border.all(color: on ? XC.pric : XC.outv),
      ),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: multi ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: multi ? BorderRadius.circular(5) : null,
              color: on ? XC.pri : null,
              border: Border.all(color: on ? XC.pri : XC.outl, width: 2),
            ),
            child: on
                ? Center(
                    child: multi
                        ? const DpIcon('check', size: 13, color: XC.onpri, stroke: 2.8)
                        : Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: XC.onpri),
                          ),
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(option.label, style: xt(14, w: 600, c: on ? XC.onpric : XC.on)),
                if (option.description.isNotEmpty)
                  Text(
                    option.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: xt(12, c: on ? XC.onpric : XC.onv, h: 1.25),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
  other: (context, onTap) => Press(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Text('Other…', style: xt(13.5, w: 600, c: XC.pri)),
    ),
  ),
  field: (context, {required key, required onChanged, required onSubmit}) => Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    decoration: const BoxDecoration(
      color: XC.sch,
      borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
      border: Border(bottom: BorderSide(color: XC.pri, width: 2)),
    ),
    child: TextField(
      key: key,
      autofocus: true,
      maxLines: 3,
      minLines: 1,
      style: xt(14),
      cursorColor: XC.pri,
      decoration: InputDecoration.collapsed(
        hintText: 'Your answer',
        hintStyle: xt(14, c: XC.onv),
      ),
      onChanged: onChanged,
      onSubmitted: (_) => onSubmit(),
    ),
  ),
  done: (context, what) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const DpIcon('check', size: 16, color: XC.pri, stroke: 2.4),
      const SizedBox(width: 6),
      Text('$what · waiting for Claude', style: xt(13, w: 550, c: XC.onv)),
    ],
  ),
);

/// An M3 circular progress ring (track in surface-container-highest).
class _XRing extends CustomPainter {
  const _XRing(this.v, this.c);
  final double v;
  final Color c;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    canvas.drawArc(
      r,
      0,
      2 * math.pi,
      false,
      Paint()
        ..color = XC.schh
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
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
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_XRing o) => o.v != v || o.c != c;
}
