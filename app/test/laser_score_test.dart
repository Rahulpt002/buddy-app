// Laser chase scoring: hits, misses, combos (ui/pet/laser_score.dart).

import 'package:deskpanel/ui/pet/laser_score.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a hit is the dot within reach of the paws', () {
    final s = LaserScore(hitRadius: .45);
    expect(s.isHit(const Offset(100, 100), const Offset(120, 110), 78), isTrue); // 22 px < 35
    expect(s.isHit(const Offset(100, 100), const Offset(140, 100), 78), isFalse); // 40 px > 35
  });

  test('hits score 1 each until a combo', () {
    final s = LaserScore();
    expect(s.pounce(hit: true, ledge: 'a'), 1);
    expect(s.pounce(hit: true, ledge: 'a'), 1);
    expect(s.combo, isFalse);
    expect(s.score, 2);
    expect(s.hits, 2);
  });

  test('three different widgets in a row start a combo that doubles until a miss', () {
    final s = LaserScore(comboCards: 3, mult: 2);
    expect([for (final l in ['a', 'b', 'c']) s.pounce(hit: true, ledge: l)], [1, 1, 1]);
    expect(s.combo, isTrue);
    expect(s.toCombo, 0);
    expect(s.pounce(hit: true, ledge: 'c'), 2); // same widget is fine once it's on
    expect(s.pounce(hit: true, ledge: 'a'), 2);
    expect(s.score, 7);
    expect(s.pounce(hit: false, ledge: 'a'), 0); // a miss ends it
    expect(s.combo, isFalse);
    expect(s.misses, 1);
    expect(s.pounce(hit: true, ledge: 'b'), 1);
    expect(s.score, 8);
  });

  test('a repeat breaks the run of different widgets', () {
    final s = LaserScore(comboCards: 3);
    s.pounce(hit: true, ledge: 'a');
    s.pounce(hit: true, ledge: 'b');
    expect(s.toCombo, 1);
    s.pounce(hit: true, ledge: 'b'); // b again: run of different ones is just "b"
    expect(s.combo, isFalse);
    expect(s.toCombo, 2);
    s.pounce(hit: true, ledge: 'c');
    s.pounce(hit: true, ledge: 'd');
    expect(s.combo, isTrue); // b, c, d
  });

  test('a miss before the combo resets the run', () {
    final s = LaserScore(comboCards: 3);
    s.pounce(hit: true, ledge: 'a');
    s.pounce(hit: true, ledge: 'b');
    s.pounce(hit: false, ledge: 'c');
    s.pounce(hit: true, ledge: 'c');
    expect(s.combo, isFalse);
    expect(s.toCombo, 2);
  });
}
