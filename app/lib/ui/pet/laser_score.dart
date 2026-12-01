// Laser chase scoring (Pet tab mini-game). Pure: the engine reports each pounce that lands,
// this decides the points.
//
// - A hit (the dot within reach where the pounce lands) scores 1.
// - Hits on [comboCards] DIFFERENT ledges in a row start a combo; while it's on, each hit scores
//   [mult]. A miss ends the combo and starts the run over.
import 'dart:math' as math;
import 'dart:ui' show Offset;

class LaserScore {
  LaserScore({this.comboCards = 3, this.mult = 2, this.hitRadius = .45});

  /// Different ledges in a row that start a combo.
  final int comboCards;

  /// Points per hit while the combo is on.
  final int mult;

  /// Reach, in cat widths.
  final double hitRadius;

  int score = 0, hits = 0, misses = 0;
  bool combo = false;
  final List<Object> _run = [];

  /// Did a pounce whose paws come down at [strike] catch the dot at [dot]? ([catWidth] in px.)
  bool isHit(Offset strike, Offset dot, double catWidth) => (strike - dot).distance <= hitRadius * catWidth;

  /// A pounce landed. [ledge] identifies the widget it happened over. Returns the points won.
  int pounce({required bool hit, required Object ledge}) {
    if (!hit) {
      misses++;
      combo = false;
      _run.clear();
      return 0;
    }
    hits++;
    final pts = combo ? mult : 1;
    score += pts;
    _run.add(ledge);
    if (!combo && _run.length >= comboCards) {
      final last = _run.sublist(_run.length - comboCards);
      combo = last.toSet().length == comboCards;
    }
    return pts;
  }

  /// How many more different ledges until the combo (0 when it's on).
  int get toCombo {
    if (combo) return 0;
    var n = 0;
    final seen = <Object>{};
    for (final l in _run.reversed) {
      if (!seen.add(l)) break;
      n++;
    }
    return math.max(0, comboCards - n);
  }
}
