// Sony headphones' noise control (Mac agent, `headphones` topic / `headphones.mode` action),
// shared by every theme's top bar. This file owns the behaviour; each theme only supplies the
// look: [HpSwitch.item] draws one of the three buttons, [HpSwitch.frame] the group around them.
//
// - Hidden (zero size) unless the Mac currently reaches the headphones' controls.
// - Tapping a mode lights it up at once (optimistic), sends it, then toasts the mode's name
//   (the buttons are icons only). The headphones' own button updates it via the topic.
// - Icons: 'ancOn' (sealed cups) · 'ambient' (sound coming in) · 'ancOff' (slashed).
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pages/kit.dart';

/// One noise-control mode as the switch shows it.
typedef HpMode = ({String id, String icon, String label});

const hpModes = <HpMode>[
  (id: 'nc', icon: 'ancOn', label: 'Noise cancelling'),
  (id: 'ambient', icon: 'ambient', label: 'Ambient sound'),
  (id: 'off', icon: 'ancOff', label: 'Noise control off'),
];

class HpSwitch extends ConsumerStatefulWidget {
  const HpSwitch({super.key, required this.item, this.frame, this.gap = 0});

  /// Draws one button. Wrap the result in nothing tappable: the switch adds the tap + semantics.
  final Widget Function(BuildContext context, HpMode mode, bool selected) item;

  /// Optional group decoration around the row of buttons (a capsule, a bracket, a box...).
  final Widget Function(BuildContext context, Widget row)? frame;

  /// Space between buttons.
  final double gap;

  @override
  ConsumerState<HpSwitch> createState() => _HpSwitchState();
}

class _HpSwitchState extends ConsumerState<HpSwitch> {
  String? _pending;

  Future<void> _set(HpMode m, String? current) async {
    if (m.id == current) return;
    setState(() => _pending = m.id);
    final r = await act(context, ref, 'headphones.mode', {'mode': m.id});
    if (!mounted) return;
    setState(() => _pending = null);
    if (r.ok) toast(context, m.label);
  }

  @override
  Widget build(BuildContext context) {
    final hp = topicData<HeadphonesData>(ref, 'headphones');
    if (hp == null || !hp.connected) return const SizedBox.shrink();
    final cur = _pending ?? hp.mode;
    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, m) in hpModes.indexed) ...[
        if (i > 0 && widget.gap > 0) SizedBox(width: widget.gap),
        Semantics(
          button: true,
          selected: m.id == cur,
          label: m.label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _set(m, cur),
            child: widget.item(context, m, m.id == cur),
          ),
        ),
      ],
    ]);
    return widget.frame?.call(context, row) ?? row;
  }
}

/// True while the switch would be visible (for themes that want a separator next to it).
bool hpSwitchVisible(WidgetRef ref) => topicData<HeadphonesData>(ref, 'headphones')?.connected ?? false;
