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

  void _changed() => onChange?.call();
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
class PetLedge extends SingleChildRenderObjectWidget {
  const PetLedge({super.key, super.child, this.warm = false, this.bar = false});
  final bool warm, bar;

  @override
  RenderPetLedge createRenderObject(BuildContext context) =>
      RenderPetLedge(PetScope.of(context), warm: warm, bar: bar);

  @override
  void updateRenderObject(BuildContext context, RenderPetLedge renderObject) => renderObject
    ..registry = PetScope.of(context)
    ..warm = warm
    ..bar = bar;
}

class RenderPetLedge extends RenderProxyBox {
  RenderPetLedge(this._registry, {required this.warm, required this.bar});
  PetLedgeRegistry? _registry;
  bool warm, bar;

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
