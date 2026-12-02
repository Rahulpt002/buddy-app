// Terminal: Claude Code waiting on you. A prompt-line alert (`[!] claude needs you: …`, the `!`
// blinking like a bell) on every page's prompt line, and an `approvals` pane on the Claude page:
// TUI cards, the command after a `$`, `[ allow ]` / `[ deny ]` keys, a `>` menu of options with
// `[x]` toggles. Behaviour: mcbt_ask_kit.dart.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show SelectableText;

import '../../core/claude_ask.dart';
import '../../core/proto/models.dart';
import '../icons.dart';
import 'mcbt_ask_kit.dart';
import 'terminal.dart';

const _bg = TerminalSkin.bg, _bg2 = TerminalSkin.bg2, _fg = TerminalSkin.fg, _dim = TerminalSkin.dim;
const _box = TerminalSkin.box, _or = TerminalSkin.or, _yl = TerminalSkin.yl, _gr = TerminalSkin.gr;
const _tl = TerminalSkin.tl, _bl = TerminalSkin.bl, _rs = TerminalSkin.rs;

TextStyle _ts({double size = 12.5, Color c = _fg, bool b = false, double h = 1.5}) => TerminalSkin.s(size: size, c: c, b: b, h: h);

/// The prompt-line alert. Shows on every page but the Claude one (whose prompt line leaves it
/// out); tapping it opens the Claude page at the oldest card.
class TerminalAskPrompt extends ConsumerWidget {
  const TerminalAskPrompt({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = askWaiting(ref);
    if (items.isEmpty) return const SizedBox.shrink();
    return Flexible(
      flex: 8, // the prompt line's Spacer (flex 1) shouldn't squeeze it
      child: Semantics(
        button: true,
        label: 'Claude needs you. ${askBannerText(items)}. Open the Claude page.',
        child: GestureDetector(
          key: const ValueKey('ask-banner'),
          behavior: HitTestBehavior.opaque,
          onTap: () => askOpenClaude(context, items),
          child: Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AskBlink(
                  period: const Duration(milliseconds: 600),
                  builder: (context, v) => Container(
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: v > .5 ? _yl : null, borderRadius: BorderRadius.circular(3)),
                    child: Text('[!]', style: _ts(c: v > .5 ? _bg : _yl, b: true, h: 1.2)),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: 'claude needs you: ', style: _ts(c: _or, b: true)),
                        TextSpan(text: askBannerText(items), style: _ts(c: _fg)),
                      ],
                    ),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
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

Widget _card(ClaudeAskItem i, Widget child) => Container(
  padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
  decoration: BoxDecoration(
    color: _bg2,
    borderRadius: BorderRadius.circular(5),
    border: Border.all(color: i.isQuestion ? _or : _box),
  ),
  child: child,
);

Widget _icon(ClaudeAskItem i) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Text('[', style: _ts(c: _dim)),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: DpIcon(askIcon(i), size: 14, stroke: 2, color: i.isQuestion ? _or : _bl),
    ),
    Text(']', style: _ts(c: _dim)),
  ],
);

Widget _code(String text) => Container(
  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
  constraints: const BoxConstraints(maxHeight: 18.75 * 4 + 8),
  decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(3)),
  child: SingleChildScrollView(
    child: SelectableText.rich(
      TextSpan(
        children: [
          TextSpan(text: r'$ ', style: _ts(c: _bl, b: true)),
          TextSpan(text: text, style: _ts()),
        ],
      ),
    ),
  ),
);

/// `[ allow ]`: the primary key inverted green, the other bracketed in its colour.
Widget _button(String label, VoidCallback? onTap, {required bool primary}) {
  final col = primary ? _gr : _rs;
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Opacity(
      opacity: onTap == null ? .45 : 1,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? col : null,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: col),
        ),
        child: Text('[ $label ]', maxLines: 1, style: _ts(c: primary ? _bg : col, b: true, h: 1.2)),
      ),
    ),
  );
}

Widget _option(ClaudeAskOption o, bool on, bool multi) => AnimatedContainer(
  duration: const Duration(milliseconds: 100),
  padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
  decoration: BoxDecoration(color: on ? _or : null, borderRadius: BorderRadius.circular(3)),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(multi ? (on ? '[x] ' : '[ ] ') : (on ? '> ' : '  '), style: _ts(c: on ? _bg : _dim, b: true)),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(o.label, style: _ts(c: on ? _bg : _fg, b: true)),
            if (o.description.isNotEmpty)
              Text(
                o.description,
                style: _ts(size: 11.5, c: on ? const Color(0xCC1F1B16) : _dim, h: 1.35),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    ],
  ),
);

Widget _chip(String s) => Text('[$s]', style: _ts(c: _tl, b: true));

Widget _field(Widget f) => Container(
  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
  decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(3), border: Border.all(color: _or)),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('> ', style: _ts(c: _or, b: true)),
      Expanded(child: f),
    ],
  ),
);

Widget _countdown(ClaudeAskItem i, DateTime now, bool low) {
  final col = low ? _rs : _dim;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(askLeftLabel(i, now), style: _ts(c: col)),
      const SizedBox(width: 6),
      AskRing(value: askLeftFraction(i, now), color: low ? _rs : _or, track: _box, size: 16, stroke: 2.5),
    ],
  );
}

Widget _done(String what) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    const DpIcon('check', size: 14, color: _gr, stroke: 2.4),
    const SizedBox(width: 6),
    Text('${what.toLowerCase()} · waiting for claude', style: _ts(c: _gr)),
  ],
);

final terminalAskLook = AskLook(
  card: _card,
  icon: _icon,
  title: _ts(b: true),
  sub: _ts(size: 11.5, c: _dim, h: 1.35),
  code: _code,
  detail: _ts(c: _dim),
  question: _ts(c: _fg, b: true, h: 1.4),
  button: _button,
  option: _option,
  chip: _chip,
  pickAny: _ts(size: 11.5, c: _dim),
  hint: _ts(c: _dim),
  fieldText: _ts(),
  field: _field,
  countdown: _countdown,
  done: _done,
  other: 'other…',
  otherStyle: _ts(c: _or, b: true),
  allow: 'allow',
  deny: 'deny',
  send: 'send',
  sending: 'sending…',
  gap: 6,
);
