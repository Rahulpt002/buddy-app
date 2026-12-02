// Claude Code waiting on you, in Liquid Glass: a banner on every page and an Approvals section
// on the Claude tab (see core/claude_ask.dart for what the laptop sends and what we send back).
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/claude_ask.dart';
import '../../core/pages.dart';
import '../icons.dart';
import '../pages/kit.dart';
import '../pet/pet_ledges.dart' show PetAvoid;
import '../widgets/common.dart';
import 'liquid_kit.dart';

const _mono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 12.5, height: 1.35, color: lqTx);
const _amber = Color(0xFFFFB547);

List<ClaudeAskItem> askItems(WidgetRef ref) => topicData<ClaudeAskData>(ref, 'claude.ask')?.items ?? const [];

/// "Claude needs you": a solid glass pill under the top bar on every page except the Claude
/// tab, while Claude Code waits on you. Tapping it opens the Claude tab at that card.
class LqAskBanner extends ConsumerWidget {
  const LqAskBanner({super.key, required this.current, required this.onOpen});
  final PageId current;
  final ValueChanged<PageId> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = askItems(ref);
    final show = items.isNotEmpty && current != PageId.claude;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      transitionBuilder: (c, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -.4), end: Offset.zero).animate(a),
          child: c,
        ),
      ),
      child: !show
          ? const SizedBox.shrink(key: ValueKey('none'))
          : PetAvoid(
              key: const ValueKey('banner'),
              child: Semantics(
                button: true,
                label: 'Claude needs you. ${askBannerText(items)}. Open the Claude tab.',
                child: Press(
                  scale: .97,
                  onTap: () {
                    askFocus.value = items.first.id;
                    onOpen(PageId.claude);
                  },
                  child: LayoutBuilder(
                    // tight on space (the Pet tab): the request wins over the project's name
                    builder: (context, box) => ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: LqGlass(
                        radius: 99,
                        fill: const Color(0xE61C1E2E), // solid: readable over any card
                        padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _Pulse(),
                            const SizedBox(width: 10),
                            Text('Claude needs you', style: lqT(13.5, w: FontWeight.w700)),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '· ${askBannerText(items)}',
                                style: lqT(13, c: lqMu),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (items.length == 1 && items.first.project.isNotEmpty && box.maxWidth >= 460) ...[
                              const SizedBox(width: 8),
                              Text(items.first.project, style: lqT(12, c: lqFa), maxLines: 1),
                            ],
                            const SizedBox(width: 8),
                            const DpIcon('next', size: 12, color: lqMu),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// The Claude mark in an amber dot that breathes, so the banner catches the eye.
class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _amber,
        boxShadow: [
          BoxShadow(
            color: _amber.withValues(alpha: .25 + .35 * _c.value),
            blurRadius: 6 + 8 * _c.value,
          ),
        ],
      ),
      child: const Center(child: DpIcon('claude', size: 14, color: lqInk, stroke: 2.2)),
    ),
  );
}

/// The Claude tab's Approvals section: one card per prompt or question, oldest first,
/// scrolling; the banner's card is brought into view.
class LqApprovals extends ConsumerStatefulWidget {
  const LqApprovals({super.key});
  @override
  ConsumerState<LqApprovals> createState() => _LqApprovalsState();
}

class _LqApprovalsState extends ConsumerState<LqApprovals> {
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
    final items = askItems(ref);
    _keys.removeWhere((k, _) => !items.any((i) => i.id == k));
    return LqCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              lqLab('Approvals'),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(color: _amber, borderRadius: BorderRadius.circular(99)),
                child: Text(
                  '${items.length}',
                  style: lqT(11.5, w: FontWeight.w800, c: lqInk),
                ),
              ),
              const Spacer(),
              Text('Answering at the desk works too', style: lqT(11.5, c: lqFa)),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Ticker(
              period: const Duration(seconds: 1),
              builder: (context, now) => ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final it = items[i];
                  return KeyedSubtree(
                    key: _keys.putIfAbsent(it.id, GlobalKey.new),
                    child: AskCard(key: ValueKey(it.id), item: it, now: now),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One prompt or question. Permission: the command / file / URL and Deny / Allow. Question:
/// its options as glass buttons (multi-select: toggle, then Send) and "Other…" for a typed reply.
class AskCard extends ConsumerStatefulWidget {
  const AskCard({super.key, required this.item, required this.now});
  final ClaudeAskItem item;
  final DateTime now;

  @override
  ConsumerState<AskCard> createState() => _AskCardState();
}

class _AskCardState extends ConsumerState<AskCard> {
  bool _sending = false;
  String? _sent; // what was sent ("Allowed", "Denied", "Sent")
  final _picked = <String, List<String>>{};
  final _other = <String, String>{};
  final _otherOpen = <String>{};

  ClaudeAskItem get _i => widget.item;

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
    final i = _i, now = widget.now;
    return LqGlass(
      radius: 20,
      fill: const Color(0x1FFFFFFF),
      shadow: false,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i.isQuestion ? _amber : const Color(0x33FFFFFF),
                ),
                child: Center(child: DpIcon(askIcon(i), size: 16, color: i.isQuestion ? lqInk : lqTx, stroke: 2)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      askTitle(i),
                      style: lqT(14.5, w: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      [if (i.project.isNotEmpty) i.project, if (!i.isQuestion && i.tool.isNotEmpty) i.tool].join(' · '),
                      style: lqT(11.5, c: lqMu),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              _Countdown(item: i, now: now),
            ],
          ),
          const SizedBox(height: 8),
          if (i.isQuestion) ..._questions() else ..._permissionBody(),
        ],
      ),
    );
  }

  List<Widget> _permissionBody() {
    final i = _i;
    return [
      if (i.summary.isNotEmpty)
        Container(
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
          decoration: BoxDecoration(color: const Color(0x59000000), borderRadius: BorderRadius.circular(12)),
          constraints: const BoxConstraints(maxHeight: 12.5 * 1.35 * 4 + 14),
          child: SingleChildScrollView(child: SelectableText(i.summary, style: _mono)),
        ),
      if (i.detail.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(
          i.detail,
          style: lqT(12.5, c: lqMu),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
      const SizedBox(height: 10),
      if (_sent != null)
        _done(_sent!)
      else
        Row(
          children: [
            Expanded(
              child: LqButton(
                key: ValueKey('deny-${i.id}'),
                onTap: _sending ? null : () => _permission(false),
                child: const Text('Deny'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LqButton(
                key: ValueKey('allow-${i.id}'),
                solid: true,
                onTap: _sending ? null : () => _permission(true),
                child: Text(_sending ? 'Sending…' : 'Allow'),
              ),
            ),
          ],
        ),
    ];
  }

  List<Widget> _questions() {
    final out = <Widget>[];
    for (final q in _i.questions) {
      final picked = _picked[q.question] ?? const <String>[];
      final typing = _otherOpen.contains(q.question);
      out.addAll([
        Row(
          children: [
            if (q.header.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(99)),
                child: Text(q.header, style: lqT(11, w: FontWeight.w700)),
              ),
            if (q.multiSelect) Text('Pick any', style: lqT(11, c: lqFa)),
          ],
        ),
        const SizedBox(height: 4),
        Text(q.question, style: lqT(13.5, w: FontWeight.w600, h: 1.3)),
        const SizedBox(height: 8),
        for (final o in q.options) ...[_option(q, o, picked.contains(o.label)), const SizedBox(height: 6)],
        if (typing)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
            decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: ValueKey('other-${_i.id}-${q.question}'),
                    autofocus: true,
                    maxLines: 3,
                    minLines: 1,
                    style: lqT(13.5),
                    cursorColor: lqTx,
                    decoration: InputDecoration.collapsed(
                      hintText: 'Your answer',
                      hintStyle: lqT(13.5, c: lqFa),
                    ),
                    onChanged: (v) => setState(() => _other[q.question] = v),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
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
                child: Text(
                  'Other…',
                  style: lqT(12.5, w: FontWeight.w600, c: lqMu),
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
      ]);
    }
    final needsSend = _i.questions.length > 1 || _i.questions.any((q) => q.multiSelect) || _otherOpen.isNotEmpty;
    if (_sent != null) {
      out.add(_done(_sent!));
    } else if (needsSend) {
      out.add(
        Align(
          alignment: Alignment.centerRight,
          child: LqButton(
            key: ValueKey('send-${_i.id}'),
            solid: true,
            onTap: askComplete(_i, _picked, _other) && !_sending ? _submit : null,
            child: Text(_sending ? 'Sending…' : 'Send'),
          ),
        ),
      );
    }
    return out;
  }

  Widget _option(ClaudeAskQuestion q, ClaudeAskOption o, bool on) => Semantics(
    button: true,
    selected: on,
    label: o.label,
    child: Press(
      scale: .98,
      onTap: _sending || _sent != null ? null : () => _pick(q, o.label),
      child: LqGlass(
        key: ValueKey('opt-${_i.id}-${q.question}-${o.label}'),
        radius: 14,
        shadow: false,
        fill: on ? const Color(0xEBFFFFFF) : const Color(0x24FFFFFF),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            if (q.multiSelect) ...[
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: on ? lqInk : lqMu, width: 1.6),
                ),
                child: on ? const Center(child: DpIcon('check', size: 13, color: lqInk, stroke: 2.6)) : null,
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    o.label,
                    style: lqT(13.5, w: FontWeight.w700, c: on ? lqInk : lqTx),
                  ),
                  if (o.description.isNotEmpty)
                    Text(
                      o.description,
                      style: lqT(12, c: on ? const Color(0xB3111111) : lqMu, h: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _done(String what) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      const DpIcon('check', size: 16, color: lqMint, stroke: 2.4),
      const SizedBox(width: 6),
      Text(
        '$what · waiting for Claude',
        style: lqT(13, w: FontWeight.w600, c: lqMu),
      ),
    ],
  );
}

/// A small ring that empties as the laptop's wait runs out, with the time left.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.item, required this.now});
  final ClaudeAskItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final f = askLeftFraction(item, now);
    final low = askLeft(item, now).inSeconds < 20;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          askLeftLabel(item, now),
          style: lqT(11.5, w: FontWeight.w600, c: low ? _amber : lqMu),
        ),
        const SizedBox(width: 6),
        LqRing(value: f, size: 22, stroke: 3, color: low ? _amber : lqTx),
      ],
    );
  }
}
