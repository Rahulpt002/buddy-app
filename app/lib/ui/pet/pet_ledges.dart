// Ledges for the desk pet: the top edge of every glass card (and the tab bar) is somewhere
// the cat can stand, walk, jump to and climb. Cards report themselves here; the pet layer
// reads their rects in its own coordinates whenever the layout changes.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The cards inside one pet host. Only cards under a [PetScope] register, so cards on
/// pushed routes (Settings...) never become ledges for a cat hidden under them.
class PetLedgeRegistry {
  final boxes = <RenderPetLedge>{};
  VoidCallback? onChange;

  /// The top bar's coin pill: coin toasts appear under it and the cat walks towards them.
  RenderBox? coinPill;

  /// Controls the cat must not cover (top-bar buttons): it won't settle over them, and taps
  /// there reach the button, not the cat.
  final avoid = <RenderBox>{};

  /// The Music page's controls the cat dances on (see [PetStage]).
  final stages = <RenderPetStage>{};

  void _changed() => onChange?.call();
}

/// Card keys for furniture: the index of each card in reading order (rows top to bottom,
/// left to right within a row; cards whose tops are within [rowTol] share a row).
/// Returns, for each rect in [rects], its reading-order index.
List<int> readingOrder(List<Rect> rects, {double rowTol = 12}) {
  final idx = List.generate(rects.length, (i) => i);
  idx.sort((a, b) {
    final ra = rects[a], rb = rects[b];
    if ((ra.top - rb.top).abs() > rowTol) return ra.top.compareTo(rb.top);
    return ra.left.compareTo(rb.left);
  });
  final out = List.filled(rects.length, 0);
  for (var k = 0; k < idx.length; k++) {
    out[idx[k]] = k;
  }
  return out;
}

/// Marks a control the cat keeps clear of (see [PetLedgeRegistry.avoid]).
class PetAvoid extends SingleChildRenderObjectWidget {
  const PetAvoid({super.key, super.child});

  @override
  RenderPetAvoid createRenderObject(BuildContext context) => RenderPetAvoid(PetScope.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderPetAvoid renderObject) => renderObject.registry = PetScope.of(context);
}

class RenderPetAvoid extends RenderProxyBox {
  RenderPetAvoid(this._registry);
  PetLedgeRegistry? _registry;

  set registry(PetLedgeRegistry? r) {
    if (r == _registry) return;
    if (attached) _registry?.avoid.remove(this);
    _registry = r;
    if (attached) _registry?.avoid.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registry?.avoid.add(this);
  }

  @override
  void detach() {
    _registry?.avoid.remove(this);
    super.detach();
  }
}

/// Marks a Music page control as a stage the cat dances on: [kind] button (a round button: it
/// stands on its top) | track (the seek bar: it rides the playhead, [marker] 0..1) | volume (the
/// volume bar: by its knob, [marker]). [enabled] false = not there right now (a hidden bar).
/// The control keeps its taps: the cat only covers what's above its feet.
class PetStage extends SingleChildRenderObjectWidget {
  const PetStage({super.key, required this.kind, this.marker, this.enabled = true, super.child});
  final String kind;
  final double? marker;
  final bool enabled;

  @override
  RenderPetStage createRenderObject(BuildContext context) =>
      RenderPetStage(PetScope.of(context), kind: kind, marker: marker, enabled: enabled);

  @override
  void updateRenderObject(BuildContext context, RenderPetStage renderObject) => renderObject
    ..registry = PetScope.of(context)
    ..update(kind, marker, enabled);
}

class RenderPetStage extends RenderProxyBox {
  RenderPetStage(this._registry, {required this.kind, this.marker, this.enabled = true});
  PetLedgeRegistry? _registry;
  String kind;
  double? marker;
  bool enabled;

  set registry(PetLedgeRegistry? r) {
    if (r == _registry) return;
    if (attached) _registry?.stages.remove(this);
    _registry = r;
    if (attached) _registry?.stages.add(this);
  }

  void update(String k, double? m, bool on) {
    final moved = k != kind || on != enabled || (m != null && marker != null ? (m - marker!).abs() > .002 : m != marker);
    kind = k;
    marker = m;
    enabled = on;
    if (moved) _registry?._changed();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registry?.stages.add(this);
    _registry?._changed();
  }

  @override
  void detach() {
    _registry?.stages.remove(this);
    _registry?._changed();
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _registry?._changed();
  }

  /// Its rect in [ancestor]'s coordinates (null when hidden or not laid out).
  Rect? rectIn(RenderBox ancestor) {
    if (!enabled || !attached || !hasSize || size.isEmpty) return null;
    try {
      return MatrixUtils.transformRect(getTransformTo(ancestor), Offset.zero & size);
    } catch (_) {
      return null;
    }
  }
}

/// Marks the coin pill so the pet layer knows where coin toasts go.
class PetCoinAnchor extends SingleChildRenderObjectWidget {
  const PetCoinAnchor({super.key, super.child});

  @override
  RenderPetCoinAnchor createRenderObject(BuildContext context) => RenderPetCoinAnchor(PetScope.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderPetCoinAnchor renderObject) =>
      renderObject.registry = PetScope.of(context);
}

class RenderPetCoinAnchor extends RenderProxyBox {
  RenderPetCoinAnchor(this.registry);
  PetLedgeRegistry? registry;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    registry?.coinPill = this;
  }

  @override
  void detach() {
    if (registry?.coinPill == this) registry?.coinPill = null;
    super.detach();
  }
}

class PetScope extends InheritedWidget {
  const PetScope({super.key, required this.registry, required super.child});
  final PetLedgeRegistry registry;

  static PetLedgeRegistry? of(BuildContext c) => c.getInheritedWidgetOfExactType<PetScope>()?.registry;

  @override
  bool updateShouldNotify(PetScope old) => old.registry != registry;
}

/// Marks [child] as a ledge. [warm]: the laptop-load card (the cat likes to nap on it).
/// [bar]: the tab bar (the cat walks on it but never naps or eats there).
/// [music]: the now-playing card (a nap spot from bond level 5).
class PetLedge extends SingleChildRenderObjectWidget {
  const PetLedge({super.key, super.child, this.warm = false, this.bar = false, this.music = false});
  final bool warm, bar, music;

  @override
  RenderPetLedge createRenderObject(BuildContext context) =>
      RenderPetLedge(PetScope.of(context), warm: warm, bar: bar, music: music);

  @override
  void updateRenderObject(BuildContext context, RenderPetLedge renderObject) => renderObject
    ..registry = PetScope.of(context)
    ..warm = warm
    ..bar = bar
    ..music = music;
}

class RenderPetLedge extends RenderProxyBox {
  RenderPetLedge(this._registry, {required this.warm, required this.bar, required this.music});
  PetLedgeRegistry? _registry;
  bool warm, bar, music;

  set registry(PetLedgeRegistry? r) {
    if (r == _registry) return;
    if (attached) _registry?.boxes.remove(this);
    _registry = r;
    if (attached) _registry?.boxes.add(this);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registry?.boxes.add(this);
    _registry?._changed();
  }

  @override
  void detach() {
    _registry?.boxes.remove(this);
    _registry?._changed();
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _registry?._changed();
  }

  /// This card's rect in [ancestor]'s coordinates, or null if it isn't laid out / visible.
  Rect? rectIn(RenderBox ancestor) {
    if (!attached || !hasSize || size.isEmpty) return null;
    try {
      final m = getTransformTo(ancestor);
      return MatrixUtils.transformRect(m, Offset.zero & size);
    } catch (_) {
      return null;
    }
  }
}
