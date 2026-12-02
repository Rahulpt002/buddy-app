// Claude Code waiting on you, for themes other than Liquid: the same banner + Approvals behaviour
// as ui/skins/liquid_claude_ask.dart (same `claude.answer` payloads from core/claude_ask.dart, same
// widget keys), drawn by a per-theme [AskKit] so each theme keeps its own look.
//
//   AskBannerSlot  - the "Claude needs you" banner in the theme's chrome (hidden on the Claude page)
//   AskClaudeGate  - the theme's Claude page, replaced by the Approvals list while items wait
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../pages/kit.dart';
import 'common.dart';

List<ClaudeAskItem> askItemsOf(WidgetRef ref) => topicData<ClaudeAskData>(ref, 'claude.ask')?.items ?? const [];

/// How one theme draws the approvals. Behaviour lives in the widgets below.
abstract class AskKit {
  const AskKit();

  /// Body text in the theme's font.
  TextStyle text(double size, {FontWeight w = FontWeight.w500, Color? c, double? h});

  /// The command / file / URL box's text.
  TextStyle get mono;
  Color get fg;
  Color get muted;
  Color get faint;

  /// Animate the banner in and out (e-paper themes don't).
  bool get animate => true;

  /// The banner itself (the slot adds the tap, semantics and visibility).
  Widget banner(BuildContext context, List<ClaudeAskItem> items, double maxWidth);

  /// The Approvals section's frame.
  Widget section(BuildContext context, {required Widget header, required Widget body});

  /// One prompt / question.
  Widget card(BuildContext context, ClaudeAskItem item, Widget child);

  /// The small round mark left of a card's title.
  Widget mark(ClaudeAskItem item);

  /// "2" next to the Approvals title.
  Widget count(int n);

  /// A question's header chip ("Layout").
  Widget chip(String text);

  Widget code(String text);

  /// Deny / Allow / Send. [primary] = the main action. Null [onTap] = disabled.
  Widget button(String label, VoidCallback? onTap, {bool primary = false, Key? key});

  /// One of a question's options.
  Widget option(ClaudeAskOption o, {required bool on, required bool multi, VoidCallback? onTap, Key? key});

  /// The "Other…" text field's frame.
  Widget field(Widget input);

  /// Time left: [frac] 1 → 0, [label] "1:05", [low] under 20 s.
  Widget countdown(double frac, String label, bool low);

  /// "Allowed · waiting for Claude".
  Widget sent(String what);
}

// ------------------------------------------------------------------ banner

/// The banner's place in a theme's chrome: nothing while no item waits (or on the Claude page);
/// tapping it opens the Claude page at the oldest card.
class AskBannerSlot extends ConsumerWidget {
  const AskBannerSlot({super.key, required this.kit, required this.current, required this.onOpen,
      this.padding = EdgeInsets.zero, this.inline = false});
  final AskKit kit;
  final PageId current;
  final ValueChanged<PageId> onOpen;

  /// Space around the banner while it shows (none while hidden, so the chrome doesn't move).
  final EdgeInsets padding;

  /// In a row or a narrow menu (not a full-width strip): takes no space while hidden.
  final bool inline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = askItemsOf(ref);
    final show = items.isNotEmpty && current != PageId.claude;
    final Widget body = !show
        ? (inline ? const SizedBox.shrink(key: ValueKey('none')) : const SizedBox(width: double.infinity, key: ValueKey('none')))
        : Padding(
            key: const ValueKey('ask-banner'),
            padding: padding,
            child: Semantics(
              button: true,
              label: 'Claude needs you. ${askBannerText(items)}. Open the Claude page.',
              child: Press(
                scale: kit.animate ? .97 : 1,
                onTap: () {
                  askFocus.value = items.first.id;
                  onOpen(PageId.claude);
                },
                child: LayoutBuilder(builder: (context, box) => kit.banner(context, items, box.maxWidth)),
              ),
            ),
          );
    if (!kit.animate) return body;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      alignment: inline ? Alignment.centerLeft : Alignment.topCenter,
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: body),
    );
  }
}

/// The page with the banner strip above it. With [shrink], the page keeps its full-size layout
/// and is scaled down to fit under the banner (for themes whose pages are laid out to the exact
/// screen height); otherwise it just gets the height that's left.
class AskBannerColumn extends StatelessWidget {
  const AskBannerColumn({super.key, required this.kit, required this.current, required this.onOpen, required this.child,
      this.gap = 10, this.shrink = false});
  final AskKit kit;
  final PageId current;
  final ValueChanged<PageId> onOpen;
  final Widget child;
  final double gap;
  final bool shrink;

  @override
  Widget build(BuildContext context) {
    final slot = AskBannerSlot(kit: kit, current: current, onOpen: onOpen, padding: EdgeInsets.only(bottom: gap));
    if (!shrink) return Column(children: [slot, Expanded(child: child)]);
    return LayoutBuilder(
      builder: (context, full) => Column(children: [
        slot,
        Expanded(
          // the same tree whether or not the banner shows, so the page keeps its state
          child: LayoutBuilder(builder: (context, left) {
            final k = full.maxHeight <= 0 ? 1.0 : (left.maxHeight / full.maxHeight).clamp(.5, 1.0);
            return ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: full.maxWidth,
                maxWidth: full.maxWidth,
                minHeight: full.maxHeight,
                maxHeight: full.maxHeight,
                child: Transform.scale(scale: k, alignment: Alignment.topCenter, child: child),
              ),
            );
          }),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ the Claude page

/// The theme's Claude page, or the Approvals list while Claude Code waits on you.
class AskClaudeGate extends ConsumerWidget {
  const AskClaudeGate({super.key, required this.kit, required this.child});
  final AskKit kit;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      askItemsOf(ref).isEmpty ? child : ThemedApprovals(kit: kit);
}

/// One card per prompt or question, oldest first, scrolling; the banner's card comes into view.
class ThemedApprovals extends ConsumerStatefulWidget {
  const ThemedApprovals({super.key, required this.kit});
  final AskKit kit;
  @override
  ConsumerState<ThemedApprovals> createState() => _ThemedApprovalsState();
}

class _ThemedApprovalsState extends ConsumerState<ThemedApprovals> {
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
    final k = widget.kit;
    final items = askItemsOf(ref);
    _keys.removeWhere((id, _) => !items.any((i) => i.id == id));
    final five = topicData<ClaudeData>(ref, 'claude')?.fiveHour;
    final now = DateTime.now();
    return k.section(
      context,
      header: Row(
        children: [
          Text('Approvals', style: k.text(15, w: FontWeight.w700)),
          const SizedBox(width: 8),
          k.count(items.length),
          const Spacer(),
          Flexible(
            child: Text(
              [
                'Answering at the desk works too',
                if (five != null) '5-hour ${limitPct(five, now).round()}%',
              ].join('  ·  '),
              style: k.text(11.5, c: k.faint),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      body: Ticker(
        period: const Duration(seconds: 1),
        builder: (context, now) => ListView.separated(
          padding: EdgeInsets.zero,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final it = items[i];
            return KeyedSubtree(
              key: _keys.putIfAbsent(it.id, GlobalKey.new),
              child: ThemedAskCard(key: ValueKey(it.id), kit: k, item: it, now: now),
            );
          },
        ),
      ),
    );
  }
}

/// One prompt or question; behaves exactly like Liquid's AskCard.
class ThemedAskCard extends ConsumerStatefulWidget {
  const ThemedAskCard({super.key, required this.kit, required this.item, required this.now});
  final AskKit kit;
  final ClaudeAskItem item;
  final DateTime now;

  @override
  ConsumerState<ThemedAskCard> createState() => _ThemedAskCardState();
}

class _ThemedAskCardState extends ConsumerState<ThemedAskCard> {
  bool _sending = false;
  String? _sent;
  final _picked = <String, List<String>>{};
  final _other = <String, String>{};
  final _otherOpen = <String>{};

  ClaudeAskItem get _i => widget.item;
  AskKit get _k => widget.kit;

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
    if (!q.multiSelect && _i.questions.length == 1) _submit();
  }

  @override
  Widget build(BuildContext context) {
    final i = _i, k = _k, now = widget.now;
    return k.card(
      context,
      i,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              k.mark(i),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(askTitle(i), style: k.text(14.5, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      [if (i.project.isNotEmpty) i.project, if (!i.isQuestion && i.tool.isNotEmpty) i.tool].join(' · '),
                      style: k.text(11.5, c: k.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              k.countdown(askLeftFraction(i, now), askLeftLabel(i, now), askLeft(i, now).inSeconds < 20),
            ],
          ),
          const SizedBox(height: 8),
          if (i.isQuestion) ..._questions() else ..._permissionBody(),
        ],
      ),
    );
  }

  List<Widget> _permissionBody() {
    final i = _i, k = _k;
    return [
      if (i.summary.isNotEmpty) k.code(i.summary),
      if (i.detail.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(i.detail, style: k.text(12.5, c: k.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
      ],
      const SizedBox(height: 10),
      if (_sent != null)
        k.sent(_sent!)
      else
        Row(
          children: [
            Expanded(child: k.button('Deny', _sending ? null : () => _permission(false), key: ValueKey('deny-${i.id}'))),
            const SizedBox(width: 10),
            Expanded(
              child: k.button(_sending ? 'Sending…' : 'Allow', _sending ? null : () => _permission(true),
                  primary: true, key: ValueKey('allow-${i.id}')),
            ),
          ],
        ),
    ];
  }

  List<Widget> _questions() {
    final k = _k, out = <Widget>[];
    for (final q in _i.questions) {
      final picked = _picked[q.question] ?? const <String>[];
      final typing = _otherOpen.contains(q.question);
      out.addAll([
        Row(
          children: [
            if (q.header.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8), child: k.chip(q.header)),
            if (q.multiSelect) Text('Pick any', style: k.text(11, c: k.faint)),
          ],
        ),
        const SizedBox(height: 4),
        Text(q.question, style: k.text(13.5, w: FontWeight.w600, h: 1.3)),
        const SizedBox(height: 8),
        for (final o in q.options) ...[
          k.option(
            o,
            on: picked.contains(o.label),
            multi: q.multiSelect,
            key: ValueKey('opt-${_i.id}-${q.question}-${o.label}'),
            onTap: _sending || _sent != null ? null : () => _pick(q, o.label),
          ),
          const SizedBox(height: 6),
        ],
        if (typing)
          k.field(
            TextField(
              key: ValueKey('other-${_i.id}-${q.question}'),
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              style: k.text(13.5),
              cursorColor: k.fg,
              decoration: InputDecoration.collapsed(hintText: 'Your answer', hintStyle: k.text(13.5, c: k.faint)),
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
                child: Text('Other…', style: k.text(12.5, w: FontWeight.w600, c: k.muted)),
              ),
            ),
          ),
        const SizedBox(height: 6),
      ]);
    }
    final needsSend = _i.questions.length > 1 || _i.questions.any((q) => q.multiSelect) || _otherOpen.isNotEmpty;
    if (_sent != null) {
      out.add(k.sent(_sent!));
    } else if (needsSend) {
      out.add(
        Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: 140,
            child: k.button(_sending ? 'Sending…' : 'Send', askComplete(_i, _picked, _other) && !_sending ? _submit : null,
                primary: true, key: ValueKey('send-${_i.id}')),
          ),
        ),
      );
    }
    return out;
  }
}

/// A ring that empties as the wait runs out (themes pass their own colours).
class AskRing extends StatelessWidget {
  const AskRing({super.key, required this.frac, required this.color, required this.track, this.size = 20, this.stroke = 2.6});
  final double frac, size, stroke;
  final Color color, track;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _Ring(frac, color, track, stroke));
}

class _Ring extends CustomPainter {
  _Ring(this.f, this.c, this.track, this.w);
  final double f, w;
  final Color c, track;
  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromLTWH(w / 2, w / 2, s.width - w, s.height - w);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, 6.2832, false, p..color = track);
    if (f > 0) canvas.drawArc(r, -1.5708, 6.2832 * f, false, p..color = c);
  }

  @override
  bool shouldRepaint(_Ring o) => o.f != f || o.c != c || o.track != track;
}
