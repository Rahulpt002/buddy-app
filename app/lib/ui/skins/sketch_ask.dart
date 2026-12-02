// Claude Code waiting on you, on the whiteboard: a yellow sticky note beside the page title
// and an Approvals box on the Claude page (rough boxes, violet-filled choices, a marker
// circle round the icon). Behaviour and payloads are shared (ask_styled.dart).
part of 'sketch_pages.dart';

const _skMono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: _ink);
const _skGreen = Color(0xFF2F9E44);
const _skRed = Color(0xFFE03131);
const _skViolet = Color(0xFF6741D9);

/// The top bar's sticky note ("claude needs you"), slightly askew with a strip of tape;
/// tap opens the Claude page at that card. Hidden on the Claude page.
class SkAskBanner extends ConsumerWidget {
  const SkAskBanner({super.key, required this.current, required this.onOpen});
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
        // the title's side of the bar is narrow: the Claude mark + "needs you", or just the mark
        child: LayoutBuilder(
          builder: (context, box) => Transform.rotate(
            angle: -2.2 * math.pi / 180,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 30,
                  padding: const EdgeInsets.fromLTRB(9, 0, 11, 0),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFEC99),
                    boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 4, offset: Offset(1, 2))],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AskPulse(
                        builder: (context, t) => Transform.rotate(
                          angle: (t - .5) * .35,
                          child: const DpIcon('claude', size: 15, color: _skViolet, stroke: 2.1),
                        ),
                      ),
                      if (box.maxWidth >= 122) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'needs you',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _s(13.5, w: 650, h: 1),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // how many are waiting, as a marker-circled number on the corner
                if (items.length > 1)
                  Positioned(
                    top: -9,
                    right: -9,
                    child: Container(
                      width: 19,
                      height: 19,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFFFFFFF),
                        border: Border.all(color: _skViolet, width: 1.6),
                      ),
                      child: Text('${items.length}', style: _s(11, w: 700, c: _skViolet, h: 1)),
                    ),
                  ),
                // a strip of tape holding it up
                Positioned(
                  top: -5,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Transform.rotate(
                      angle: 4 * math.pi / 180,
                      child: Container(width: 34, height: 10, color: const Color(0x66D0BFFF)),
                    ),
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

/// The Claude page while Claude Code waits: the Approvals box takes the page.
class _ClaudeOrAsk extends ConsumerWidget {
  const _ClaudeOrAsk();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      askWaiting(ref).isNotEmpty ? StyledApprovals(look: _skAsk) : const _Claude();
}

final _skAsk = AskLook(
  frame: (context, count, list) => _bx(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('approvals', style: _hdS),
            const SizedBox(width: 6),
            CustomPaint(
              painter: const _Circled('askcount'),
              child: SizedBox(
                width: 28,
                height: 26,
                child: Center(
                  child: Text('$count', style: _s(13, w: 650, c: _skViolet, h: 1)),
                ),
              ),
            ),
            const Spacer(),
            Text('answering at the desk works too', style: _noteS(12)),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(child: list),
      ],
    ),
    seed: 'approvals',
    pad: const EdgeInsets.fromLTRB(14, 10, 14, 12),
  ),
  card: (context, item, child) => _bx(
    child,
    seed: 'ask${item.id}',
    s: item.isQuestion ? _C.violet : _C.ink,
    pad: const EdgeInsets.fromLTRB(14, 10, 14, 12),
  ),
  heading: (context, item, countdown) => Row(
    children: [
      CustomPaint(
        painter: _Circled('ic${item.id}'),
        child: SizedBox(
          width: 36,
          height: 34,
          child: Center(child: DpIcon(askIcon(item), size: 16, stroke: 1.9, color: const Color(0xFF4A47B1))),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(askTitle(item), style: _s(16, w: 700, h: 1.2), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              [
                if (item.project.isNotEmpty) item.project,
                if (!item.isQuestion && item.tool.isNotEmpty) item.tool,
              ].join(' · '),
              style: _noteS(12),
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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DpIcon('timer', size: 15, stroke: 1.9, color: low ? _skRed : _mut),
        const SizedBox(width: 4),
        Text(askLeftLabel(item, now), style: _s(13, w: 600, c: low ? _skRed : _mut)),
      ],
    );
  },
  code: (context, text) => _bx(
    ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4),
      child: SingleChildScrollView(child: SelectableText(text, style: _skMono)),
    ),
    seed: 'code$text',
    f: _C.gray,
    m: _Mode.solid,
    s: _C.gray,
    pad: const EdgeInsets.fromLTRB(12, 8, 12, 8),
  ),
  detail: (context, text) => Text(text, style: _noteS(13), maxLines: 2, overflow: TextOverflow.ellipsis),
  button: (context, {key, required label, onTap, solid = false}) => KeyedSubtree(
    key: key,
    child: _btn(label, f: solid ? _C.violet : null, onTap: onTap),
  ),
  question: (context, q) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          if (q.header.isNotEmpty) ...[
            _bx(
              Text(q.header.toLowerCase(), style: _s(12, w: 600, h: 1.1)),
              seed: 'hdr${q.header}',
              f: _C.yellow,
              m: _Mode.solid,
              s: _C.yellow,
              pad: const EdgeInsets.fromLTRB(9, 4, 9, 4),
            ),
            const SizedBox(width: 8),
          ],
          if (q.multiSelect) Text('pick any', style: _noteS(12)),
        ],
      ),
      const SizedBox(height: 4),
      Text(q.question, style: _s(14.5, w: 600)),
    ],
  ),
  option: (context, {required key, required option, required on, required multi, onTap}) => Press(
    key: key,
    scale: .985,
    onTap: onTap,
    child: CustomPaint(
      painter: _RoughBox('o${option.label}', fill: on ? _C.violet : null, mode: on ? _Mode.solid : _Mode.none),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            if (multi) ...[
              CustomPaint(
                painter: _RoughBox(
                  'cb${option.label}',
                  fill: on ? _C.violet : null,
                  mode: on ? _Mode.solid : _Mode.none,
                ),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: on ? const Center(child: DpIcon('check', size: 13, color: _ink, stroke: 2.6)) : null,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(option.label, style: _s(14, w: 650, h: 1.25)),
                  if (option.description.isNotEmpty)
                    Text(option.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: _noteS(12)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  ),
  other: (context, onTap) => Press(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: Text('other…', style: _s(13.5, w: 600, c: _skViolet)),
    ),
  ),
  field: (context, {required key, required onChanged, required onSubmit}) => _bx(
    TextField(
      key: key,
      autofocus: true,
      maxLines: 3,
      minLines: 1,
      style: _s(14),
      cursorColor: _skViolet,
      decoration: InputDecoration.collapsed(hintText: 'your answer', hintStyle: _noteS(14)),
      onChanged: onChanged,
      onSubmitted: (_) => onSubmit(),
    ),
    seed: 'field',
    s: _C.violet,
    pad: const EdgeInsets.fromLTRB(12, 8, 12, 8),
  ),
  done: (context, what) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const DpIcon('check', size: 16, color: _skGreen, stroke: 2.4),
      const SizedBox(width: 6),
      Text('${what.toLowerCase()} · waiting for claude', style: _s(13, w: 600, c: _skGreen)),
    ],
  ),
);
