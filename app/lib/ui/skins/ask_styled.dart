// Claude Code waiting on you, for the themes that draw it their own way (Departures, Expressive,
// Sketch, Diorama). The behaviour is Liquid's (liquid_claude_ask.dart) — same cards, same
// `claude.answer` payloads from core/claude_ask.dart, same keys for tests — and every visual
// piece comes from the theme's [AskLook].
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../pages/kit.dart';
import '../widgets/common.dart';

/// What Claude Code is waiting on (oldest first).
List<ClaudeAskItem> askWaiting(WidgetRef ref) => topicData<ClaudeAskData>(ref, 'claude.ask')?.items ?? const [];

/// The banner's tap: open the Claude page at the oldest card.
void askOpenClaude(List<ClaudeAskItem> items, ValueChanged<PageId> onOpen) {
  if (items.isNotEmpty) askFocus.value = items.first.id;
  onOpen(PageId.claude);
}

typedef AskButton = Widget Function(BuildContext context, {Key? key, required String label, VoidCallback? onTap, bool solid});
typedef AskOptionTile = Widget Function(BuildContext context,
    {required Key key, required ClaudeAskOption option, required bool on, required bool multi, VoidCallback? onTap});
typedef AskField = Widget Function(BuildContext context,
    {required Key key, required ValueChanged<String> onChanged, required VoidCallback onSubmit});

/// How one theme draws the approvals.
class AskLook {
  const AskLook({
    required this.frame,
    required this.card,
    required this.heading,
    required this.countdown,
    required this.code,
    required this.detail,
    required this.button,
    required this.question,
    required this.option,
    required this.other,
    required this.field,
    required this.done,
    this.gap = 10,
  });

  /// The section around the list: "Approvals" + [count], then [list] filling the rest.
  final Widget Function(BuildContext context, int count, Widget list) frame;

  /// One card's surface.
  final Widget Function(BuildContext context, ClaudeAskItem item, Widget child) card;

  /// The card's top row: icon, title, project · tool, then [countdown].
  final Widget Function(BuildContext context, ClaudeAskItem item, Widget countdown) heading;
  final Widget Function(BuildContext context, ClaudeAskItem item, DateTime now) countdown;

  /// The command / file / URL (mono, scrolls past ~4 lines).
  final Widget Function(BuildContext context, String text) code;
  final Widget Function(BuildContext context, String text) detail;
  final AskButton button;

  /// A question's header chip ("Pick any" for multi-select) and its text.
  final Widget Function(BuildContext context, ClaudeAskQuestion q) question;
  final AskOptionTile option;

  /// The "Other…" link that opens [field].
  final Widget Function(BuildContext context, VoidCallback onTap) other;
  final AskField field;

  /// "Allowed · waiting for Claude".
  final Widget Function(BuildContext context, String what) done;
  final double gap;
}

/// The Claude page's Approvals section: one card per prompt, oldest first, scrolling; the
/// banner's card is brought into view.
class StyledApprovals extends ConsumerStatefulWidget {
  const StyledApprovals({super.key, required this.look});
  final AskLook look;

  @override
  ConsumerState<StyledApprovals> createState() => _StyledApprovalsState();
}

class _StyledApprovalsState extends ConsumerState<StyledApprovals> {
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
    final look = widget.look;
    _keys.removeWhere((k, _) => !items.any((i) => i.id == k));
    return look.frame(
      context,
      items.length,
      Ticker(
        period: const Duration(seconds: 1),
        builder: (context, now) => ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: items.length,
          separatorBuilder: (_, _) => SizedBox(height: look.gap),
          itemBuilder: (context, i) {
            final it = items[i];
            return KeyedSubtree(
              key: _keys.putIfAbsent(it.id, GlobalKey.new),
              child: StyledAskCard(key: ValueKey(it.id), item: it, now: now, look: look),
            );
          },
        ),
      ),
    );
  }
}

/// One prompt or question. Permission: the command / file / URL and Deny / Allow. Question:
/// its options (multi-select: toggle, then Send) and "Other…" for a typed reply.
class StyledAskCard extends ConsumerStatefulWidget {
  const StyledAskCard({super.key, required this.item, required this.now, required this.look});
  final ClaudeAskItem item;
  final DateTime now;
  final AskLook look;

  @override
  ConsumerState<StyledAskCard> createState() => _StyledAskCardState();
}

class _StyledAskCardState extends ConsumerState<StyledAskCard> {
  bool _sending = false;
  String? _sent; // "Allowed", "Denied", "Sent"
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
    final i = _i;
    return _l.card(
      context,
      i,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _l.heading(context, i, _l.countdown(context, i, widget.now)),
          const SizedBox(height: 8),
          if (i.isQuestion) ..._questions(context) else ..._permissionBody(context),
        ],
      ),
    );
  }

  List<Widget> _permissionBody(BuildContext context) {
    final i = _i;
    return [
      if (i.summary.isNotEmpty) _l.code(context, i.summary),
      if (i.detail.isNotEmpty) ...[const SizedBox(height: 6), _l.detail(context, i.detail)],
      const SizedBox(height: 10),
      if (_sent != null)
        _l.done(context, _sent!)
      else
        Row(
          children: [
            Expanded(
              child: _l.button(context,
                  key: ValueKey('deny-${i.id}'), label: 'Deny', onTap: _sending ? null : () => _permission(false)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _l.button(context,
                  key: ValueKey('allow-${i.id}'),
                  label: _sending ? 'Sending…' : 'Allow',
                  solid: true,
                  onTap: _sending ? null : () => _permission(true)),
            ),
          ],
        ),
    ];
  }

  List<Widget> _questions(BuildContext context) {
    final out = <Widget>[];
    for (final q in _i.questions) {
      final picked = _picked[q.question] ?? const <String>[];
      final typing = _otherOpen.contains(q.question);
      out.addAll([
        _l.question(context, q),
        const SizedBox(height: 8),
        for (final o in q.options) ...[
          Semantics(
            button: true,
            selected: picked.contains(o.label),
            label: o.label,
            child: _l.option(context,
                key: ValueKey('opt-${_i.id}-${q.question}-${o.label}'),
                option: o,
                on: picked.contains(o.label),
                multi: q.multiSelect,
                onTap: _sending || _sent != null ? null : () => _pick(q, o.label)),
          ),
          const SizedBox(height: 6),
        ],
        if (typing)
          _l.field(context,
              key: ValueKey('other-${_i.id}-${q.question}'),
              onChanged: (v) => setState(() => _other[q.question] = v),
              onSubmit: _submit)
        else if (_sent == null)
          Align(
            alignment: Alignment.centerLeft,
            child: _l.other(
                context,
                () => setState(() {
                      _otherOpen.add(q.question);
                      _picked.remove(q.question);
                    })),
          ),
        const SizedBox(height: 6),
      ]);
    }
    final needsSend = _i.questions.length > 1 || _i.questions.any((q) => q.multiSelect) || _otherOpen.isNotEmpty;
    if (_sent != null) {
      out.add(_l.done(context, _sent!));
    } else if (needsSend) {
      out.add(Align(
        alignment: Alignment.centerRight,
        child: _l.button(context,
            key: ValueKey('send-${_i.id}'),
            label: _sending ? 'Sending…' : 'Send',
            solid: true,
            onTap: askComplete(_i, _picked, _other) && !_sending ? _submit : null),
      ));
    }
    return out;
  }
}

/// Something that breathes (0 → 1 → 0 every [period]), for the banners' attention dots.
class AskPulse extends StatefulWidget {
  const AskPulse({super.key, required this.builder, this.period = const Duration(milliseconds: 1400)});
  final Widget Function(BuildContext context, double t) builder;
  final Duration period;

  @override
  State<AskPulse> createState() => _AskPulseState();
}

class _AskPulseState extends State<AskPulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: widget.period)..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (context, _) => widget.builder(context, _c.value));
}
