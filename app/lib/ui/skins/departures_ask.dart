// Claude Code waiting on you, on the departure board: a flashing "CLAUDE" flap row in the
// header (like a gate that's boarding) and an Approvals board on the Claude page. Behaviour
// and payloads are shared (ask_styled.dart); this is only the look.
part of 'departures_pages.dart';

const _askMono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: DeparturesSkin.wh);
const _askMu = Color(0xFFA8A398);

/// The header's "Claude needs you" row: a blinking lamp, CLAUDE on yellow flaps and the
/// request flashing between board yellow and white. Tap: open the Claude page at that card.
class DepAskBanner extends ConsumerWidget {
  const DepAskBanner({super.key, required this.current, required this.onOpen});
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
          // the header's free space changes per page (System has its tabs): the full row, the
          // lamp and CLAUDE, or just the blinking lamp
          builder: (context, box) {
            final w = box.maxWidth - 24;
            if (w < 10) return const SizedBox.shrink();
            final flaps = w >= 150, word = !flaps && w >= 70;
            return Padding(
              padding: const EdgeInsets.only(left: 14, right: 10),
              child: AskPulse(
                period: const Duration(milliseconds: 900),
                builder: (context, t) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color.lerp(const Color(0xFF5A4A16), DeparturesSkin.yl, t),
                        boxShadow: [BoxShadow(color: DeparturesSkin.yl.withValues(alpha: .7 * t), blurRadius: 8)],
                      ),
                    ),
                    if (word) ...[
                      const SizedBox(width: 6),
                      Text(
                        'CLAUDE',
                        style: depText(12, c: t > .5 ? DeparturesSkin.yl : DeparturesSkin.wh, ls: 1.3, h: 1),
                      ),
                    ],
                    if (flaps) ...[
                      const SizedBox(width: 7),
                      const DepFlaps('CLAUDE', 6, size: FlapSize.sm, color: DeparturesSkin.yl, mount: false),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          // the header is tight: the gate number, not the whole announcement
                          (items.length > 1 ? '${items.length} WAITING' : askTitle(items.first)).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: depText(12, c: t > .5 ? DeparturesSkin.yl : DeparturesSkin.wh, ls: 1.1, h: 1),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The Claude page while Claude Code waits: the Approvals board takes the page.
class _ClaudeOrAsk extends ConsumerWidget {
  const _ClaudeOrAsk();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      askWaiting(ref).isNotEmpty ? StyledApprovals(look: _depAsk) : const _Claude();
}

final _depAsk = AskLook(
  frame: (context, count, list) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    decoration: BoxDecoration(
      color: const Color(0xFF222326),
      borderRadius: BorderRadius.circular(6),
      boxShadow: const [BoxShadow(color: Color(0xFF0B0B0C), offset: Offset(0, 2))],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const DepFlaps('APPROVALS', 9, size: FlapSize.sm, color: DeparturesSkin.yl, mount: false),
            const SizedBox(width: 8),
            DepFlaps('$count', 2, size: FlapSize.sm, right: true, mount: false),
            const Spacer(),
            Text('ANSWERING AT THE DESK WORKS TOO', style: depText(10.5, c: _askMu, ls: 1.2)),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(child: list),
      ],
    ),
  ),
  card: (context, item, child) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    decoration: BoxDecoration(
      color: const Color(0xFF1C1D20),
      borderRadius: BorderRadius.circular(4),
      border: Border(left: BorderSide(color: item.isQuestion ? DeparturesSkin.yl : DeparturesSkin.wh, width: 3)),
    ),
    child: child,
  ),
  heading: (context, item, countdown) => Row(
    children: [
      Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(3),
          color: item.isQuestion ? DeparturesSkin.yl : null,
          gradient: item.isQuestion
              ? null
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [DeparturesSkin.flapT, DeparturesSkin.flapT, DeparturesSkin.flapB, DeparturesSkin.flapB],
                  stops: [0, .5, .5, 1],
                ),
        ),
        child: Center(
          child: DpIcon(
            askIcon(item),
            size: 15,
            stroke: 2,
            color: item.isQuestion ? DeparturesSkin.caseC : DeparturesSkin.wh,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              askTitle(item).toUpperCase(),
              style: depText(15, w: FontWeight.w600, ls: .6, h: 1.2),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              [
                if (item.project.isNotEmpty) item.project,
                if (!item.isQuestion && item.tool.isNotEmpty) item.tool,
              ].join(' · ').toUpperCase(),
              style: depText(11, c: _askMu, ls: 1.1, h: 1.2),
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
    final s = askLeft(item, now).inSeconds;
    return DepFlaps(
      s >= 60 ? askLeftLabel(item, now) : '${s}S',
      4,
      size: FlapSize.sm,
      right: true,
      color: low ? DeparturesSkin.rd : DeparturesSkin.yl,
      mount: false,
    );
  },
  code: (context, text) => Container(
    padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
    constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 14),
    decoration: BoxDecoration(color: const Color(0xFF131416), borderRadius: BorderRadius.circular(3)),
    child: SingleChildScrollView(child: SelectableText(text, style: _askMono)),
  ),
  detail: (context, text) => Text(
    text,
    style: depText(12.5, c: _askMu),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  ),
  button: (context, {key, required label, onTap, solid = false}) => DepBtn(
    key: key,
    label: label,
    onTap: onTap,
    height: 34,
    bg: solid ? DeparturesSkin.yl : null,
    fg: solid ? DeparturesSkin.caseC : null,
  ),
  question: (context, q) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          if (q.header.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: DeparturesSkin.yl, borderRadius: BorderRadius.circular(2)),
              child: Text(q.header.toUpperCase(), style: depText(11, c: DeparturesSkin.caseC, ls: 1, h: 1.2)),
            ),
          if (q.multiSelect) Text('PICK ANY', style: depText(11, c: _askMu, ls: 1.1)),
        ],
      ),
      const SizedBox(height: 4),
      Text(q.question, style: depText(14.5, h: 1.3)),
    ],
  ),
  option: (context, {required key, required option, required on, required multi, onTap}) => GestureDetector(
    key: key,
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        color: on ? DeparturesSkin.yl : null,
        gradient: on
            ? null
            : const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [DeparturesSkin.flapT, DeparturesSkin.flapT, DeparturesSkin.flapB, DeparturesSkin.flapB],
                stops: [0, .5, .5, 1],
              ),
        boxShadow: on ? null : const [BoxShadow(color: Color(0xFF0B0B0C), offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          if (multi) ...[
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                border: Border.all(color: on ? DeparturesSkin.caseC : _askMu, width: 1.6),
              ),
              child: on
                  ? const Center(child: DpIcon('check', size: 12, color: DeparturesSkin.caseC, stroke: 2.6))
                  : null,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  option.label.toUpperCase(),
                  style: depText(
                    14,
                    w: FontWeight.w600,
                    ls: .8,
                    c: on ? DeparturesSkin.caseC : DeparturesSkin.wh,
                    h: 1.25,
                  ),
                ),
                if (option.description.isNotEmpty)
                  Text(
                    option.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: depText(11.5, c: on ? const Color(0xCC1A1B1D) : _askMu, h: 1.25),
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
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: Text('OTHER…', style: depText(12.5, c: DeparturesSkin.yl, ls: 1.1)),
    ),
  ),
  field: (context, {required key, required onChanged, required onSubmit}) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
    decoration: BoxDecoration(
      color: const Color(0xFF131416),
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: DeparturesSkin.yl, width: 1),
    ),
    child: TextField(
      key: key,
      autofocus: true,
      maxLines: 3,
      minLines: 1,
      style: depText(14),
      cursorColor: DeparturesSkin.yl,
      decoration: InputDecoration.collapsed(
        hintText: 'YOUR ANSWER',
        hintStyle: depText(14, c: _askMu, ls: 1),
      ),
      onChanged: onChanged,
      onSubmitted: (_) => onSubmit(),
    ),
  ),
  done: (context, what) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const DpIcon('check', size: 16, color: DeparturesSkin.gr, stroke: 2.4),
      const SizedBox(width: 6),
      Text('${what.toUpperCase()} · WAITING FOR CLAUDE', style: depText(12.5, c: DeparturesSkin.gr, ls: 1.1)),
    ],
  ),
);
