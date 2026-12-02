// Claude Code waiting on you, for the Mosaic, Cockpit, Blueprint and Terminal themes: the
// behaviour of Liquid's Approvals (ui/skins/liquid_claude_ask.dart) without its look. Each theme
// supplies an [AskLook] (how a card, a button, an option... are drawn) and its own banner; the
// cards here pick, send and confirm exactly like Liquid's (same `claude.answer` payloads, built by
// core/claude_ask.dart, and the same widget keys).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' show InputDecoration, TextField;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../pages/kit.dart';
import '../widgets/common.dart';

/// What's waiting (oldest first, as the laptop sends them).
List<ClaudeAskItem> askWaiting(WidgetRef ref) => topicData<ClaudeAskData>(ref, 'claude.ask')?.items ?? const [];

/// The banner's tap: open the Claude page at the oldest card.
void askOpenClaude(BuildContext context, List<ClaudeAskItem> items, {ValueChanged<PageId>? onOpen}) {
  if (items.isNotEmpty) askFocus.value = items.first.id;
  if (onOpen != null) {
    onOpen(PageId.claude);
  } else {
    PageNav.go(context, PageId.claude);
  }
}

/// A looping 0→1→0 value for blinking lamps and breathing dots.
class AskBlink extends StatefulWidget {
  const AskBlink({super.key, required this.builder, this.period = const Duration(milliseconds: 1400)});
  final Widget Function(BuildContext context, double v) builder;
  final Duration period;
  @override
  State<AskBlink> createState() => _AskBlinkState();
}

class _AskBlinkState extends State<AskBlink> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.period)..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (context, _) => widget.builder(context, _c.value));
}

/// How a theme draws the Approvals.
class AskLook {
  const AskLook({
    required this.card,
    required this.icon,
    required this.title,
    required this.sub,
    required this.code,
    required this.detail,
    required this.button,
    required this.option,
    required this.chip,
    required this.question,
    required this.hint,
    required this.field,
    required this.fieldText,
    required this.countdown,
    required this.done,
    this.pickAny,
    this.other = 'Other…',
    this.otherStyle,
    this.allow = 'Allow',
    this.deny = 'Deny',
    this.send = 'Send',
    this.sending = 'Sending…',
    this.gap = 8,
  });

  /// A card around one prompt or question.
  final Widget Function(ClaudeAskItem item, Widget child) card;

  /// The badge left of the title.
  final Widget Function(ClaudeAskItem item) icon;

  /// Title and project line styles.
  final TextStyle title, sub;

  /// The command / file / URL box (selectable, scrolling past about 4 lines).
  final Widget Function(String text) code;

  /// The detail line under the code and the question text.
  final TextStyle detail, question;

  /// A button: [primary] = the solid one (Allow / Send).
  final Widget Function(String label, VoidCallback? onTap, {required bool primary}) button;

  /// One answer option ([on] = picked; [multi] = a toggle).
  final Widget Function(ClaudeAskOption o, bool on, bool multi) option;

  /// The question's header chip.
  final Widget Function(String header) chip;

  /// "Pick any" next to a multi-select header.
  final TextStyle? pickAny;

  /// The "Your answer" text field: [hint] style, the box around it, the typed text style.
  final TextStyle hint, fieldText;
  final Widget Function(Widget field) field;

  /// Time left ([low] under 20 s).
  final Widget Function(ClaudeAskItem item, DateTime now, bool low) countdown;

  /// "Allowed · waiting for Claude".
  final Widget Function(String what) done;

  final String other, allow, deny, send, sending;
  final TextStyle? otherStyle;
  final double gap;
}

/// The Approvals list: one card per prompt or question, oldest first, scrolling; the banner's
/// card is brought into view.
class AskList extends ConsumerStatefulWidget {
  const AskList({super.key, required this.look, this.spacing = 10});
  final AskLook look;
  final double spacing;
  @override
  ConsumerState<AskList> createState() => _AskListState();
}

class _AskListState extends ConsumerState<AskList> {
  final _keys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    askFocus.addListener(_focus);
    SchedulerBinding.instance.addPostFrameCallback((_) => _focus());
  }

  @override
  void dispose() {
    askFocus.removeListener(_focus);
    super.dispose();
  }

  void _focus() {
    final id = askFocus.value;
    if (id == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx == null || !mounted) return;
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: .05);
      askFocus.value = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = askWaiting(ref);
    _keys.removeWhere((k, _) => !items.any((i) => i.id == k));
    return Ticker(
      period: const Duration(seconds: 1),
      builder: (context, now) => ListView.separated(
        padding: EdgeInsets.zero,
        itemCount: items.length,
        separatorBuilder: (_, _) => SizedBox(height: widget.spacing),
        itemBuilder: (context, i) {
          final it = items[i];
          return KeyedSubtree(
            key: _keys.putIfAbsent(it.id, GlobalKey.new),
            child: AskThemedCard(key: ValueKey(it.id), item: it, now: now, look: widget.look),
          );
        },
      ),
    );
  }
}

/// One prompt or question. Permission: the command / file / URL and Deny / Allow. Question: its
/// options (multi-select: toggle, then Send) and "Other…" for a typed reply.
class AskThemedCard extends ConsumerStatefulWidget {
  const AskThemedCard({super.key, required this.item, required this.now, required this.look});
  final ClaudeAskItem item;
  final DateTime now;
  final AskLook look;

  @override
  ConsumerState<AskThemedCard> createState() => _AskThemedCardState();
}

class _AskThemedCardState extends ConsumerState<AskThemedCard> {
  bool _sending = false;
  String? _sent; // what was sent ("Allowed", "Denied", "Sent")
  final _picked = <String, List<String>>{};
  final _other = <String, String>{};
  final _otherOpen = <String>{};

  ClaudeAskItem get _i => widget.item;
  AskLook get _l => widget.look;

  Future<void> _send(Map<String, dynamic> params, String done) async {
    if (_sending || _sent != null) return;
    setState(() => _sending = true);
    final r = await act(context, ref, 'claude.answer', params);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (r.ok) _sent = done;
    });
  }

  void _permission(bool allow) => _send(askPermissionAnswer(_i.id, allow: allow), allow ? 'Allowed' : 'Denied');

  void _submit() {
    if (!askComplete(_i, _picked, _other)) return;
    _send(askQuestionAnswer(_i.id, _picked, other: _other), 'Sent');
  }

  void _pick(ClaudeAskQuestion q, String label) {
    if (_sent != null) return;
    setState(() {
      _other.remove(q.question);
      _otherOpen.remove(q.question);
      final cur = _picked[q.question] ?? <String>[];
      if (q.multiSelect) {
        cur.contains(label) ? cur.remove(label) : cur.add(label);
        _picked[q.question] = cur;
      } else {
        _picked[q.question] = [label];
      }
    });
    // one single-choice question: the tap is the answer
    if (!q.multiSelect && _i.questions.length == 1) _submit();
  }

  @override
  Widget build(BuildContext context) {
    final i = _i, l = _l, now = widget.now;
    final low = askLeft(i, now).inSeconds < 20;
    return l.card(
      i,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              l.icon(i),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(askTitle(i), style: l.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (i.project.isNotEmpty || (!i.isQuestion && i.tool.isNotEmpty))
                      Text(
                        [if (i.project.isNotEmpty) i.project, if (!i.isQuestion && i.tool.isNotEmpty) i.tool].join(' · '),
                        style: l.sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              l.countdown(i, now, low),
            ],
          ),
          SizedBox(height: l.gap),
          if (i.isQuestion) ..._questions() else ..._permissionBody(),
        ],
      ),
    );
  }

  List<Widget> _permissionBody() {
    final i = _i, l = _l;
    return [
      if (i.summary.isNotEmpty) l.code(i.summary),
      if (i.detail.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(i.detail, style: l.detail, maxLines: 2, overflow: TextOverflow.ellipsis),
      ],
      SizedBox(height: l.gap + 2),
      if (_sent != null)
        l.done(_sent!)
      else
        Row(
          children: [
            Expanded(
              child: KeyedSubtree(
                key: ValueKey('deny-${i.id}'),
                child: l.button(l.deny, _sending ? null : () => _permission(false), primary: false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey('allow-${i.id}'),
                child: l.button(_sending ? l.sending : l.allow, _sending ? null : () => _permission(true), primary: true),
              ),
            ),
          ],
        ),
    ];
  }

  List<Widget> _questions() {
    final l = _l;
    final out = <Widget>[];
    for (final q in _i.questions) {
      final picked = _picked[q.question] ?? const <String>[];
      final typing = _otherOpen.contains(q.question);
      out.addAll([
        if (q.header.isNotEmpty || q.multiSelect)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                if (q.header.isNotEmpty) ...[l.chip(q.header), const SizedBox(width: 8)],
                if (q.multiSelect) Text('Pick any', style: l.pickAny ?? l.sub),
              ],
            ),
          ),
        Text(q.question, style: l.question),
        const SizedBox(height: 8),
        for (final o in q.options) ...[
          Semantics(
            button: true,
            selected: picked.contains(o.label),
            label: o.label,
            child: Press(
              scale: .98,
              onTap: _sending || _sent != null ? null : () => _pick(q, o.label),
              child: KeyedSubtree(
                key: ValueKey('opt-${_i.id}-${q.question}-${o.label}'),
                child: l.option(o, picked.contains(o.label), q.multiSelect),
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (typing)
          l.field(
            TextField(
              key: ValueKey('other-${_i.id}-${q.question}'),
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              style: l.fieldText,
              cursorColor: l.fieldText.color,
              decoration: InputDecoration.collapsed(hintText: 'Your answer', hintStyle: l.hint),
              onChanged: (v) => setState(() => _other[q.question] = v),
              onSubmitted: (_) => _submit(),
            ),
          )
        else if (_sent == null)
          Align(
            alignment: Alignment.centerLeft,
            child: Press(
              onTap: () => setState(() {
                _otherOpen.add(q.question);
                _picked.remove(q.question);
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Text(l.other, style: l.otherStyle ?? l.sub),
              ),
            ),
          ),
        const SizedBox(height: 6),
      ]);
    }
    final needsSend = _i.questions.length > 1 || _i.questions.any((q) => q.multiSelect) || _otherOpen.isNotEmpty;
    if (_sent != null) {
      out.add(l.done(_sent!));
    } else if (needsSend) {
      final ready = askComplete(_i, _picked, _other) && !_sending;
      out.add(
        Align(
          alignment: Alignment.centerRight,
          child: KeyedSubtree(
            key: ValueKey('send-${_i.id}'),
            child: l.button(_sending ? l.sending : l.send, ready ? _submit : null, primary: true),
          ),
        ),
      );
    }
    return out;
  }
}

/// A thin countdown ring (fraction of the wait left), for themes that want one.
class AskRing extends StatelessWidget {
  const AskRing({super.key, required this.value, required this.color, this.track, this.size = 20, this.stroke = 2.5, this.square = false});
  final double value, size, stroke;
  final Color color;
  final Color? track;
  final bool square;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size, height: size, child: CustomPaint(painter: _RingPainter(value, color, track, stroke, square)));
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.c, this.track, this.stroke, this.square);
  final double v, stroke;
  final Color c;
  final Color? track;
  final bool square;

  @override
  void paint(Canvas canvas, Size s) {
    final r = (Offset.zero & s).deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = square ? StrokeCap.butt : StrokeCap.round;
    if (track != null) canvas.drawArc(r, 0, math.pi * 2, false, p..color = track!);
    if (v > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v.clamp(0.0, 1.0), false, p..color = c);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.c != c || o.track != track;
}
