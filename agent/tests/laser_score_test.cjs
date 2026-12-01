// Laser chase scoring (deskpanel_agent/web/laser_score.js). Run: node tests/laser_score_test.cjs
const assert = require('assert');
const path = require('path');
const LaserScore = require(path.join(__dirname, '..', 'deskpanel_agent', 'web', 'laser_score.js'));

const s = () => new LaserScore({ hitRadius: 0.45, comboCards: 3, comboMult: 2 });

// a hit is 1 point, a miss 0
let g = s();
assert.strictEqual(g.land(true, 'a'), 1);
assert.strictEqual(g.land(false), 0);
assert.strictEqual(g.score, 1);
assert.strictEqual(g.combo, false);

// three hits on different ledges start the combo; that third hit already doubles
g = s();
g.land(true, 'a'); g.land(true, 'b');
assert.strictEqual(g.combo, false);
assert.strictEqual(g.land(true, 'c'), 2);
assert.strictEqual(g.combo, true);
assert.strictEqual(g.land(true, 'c'), 2, 'stays on, even on the same ledge');
assert.strictEqual(g.score, 1 + 1 + 2 + 2);

// a miss ends it and starts a fresh run
assert.strictEqual(g.land(false), 0);
assert.strictEqual(g.combo, false);
assert.strictEqual(g.land(true, 'a'), 1);
assert.strictEqual(g.land(true, 'b'), 1);
assert.strictEqual(g.land(true, 'a'), 1, 'a, b, a is not three different');
assert.strictEqual(g.combo, false);
assert.strictEqual(g.land(true, 'c'), 2, 'b, a, c: the last three are different, combo on');
assert.strictEqual(g.combo, true);

// hit test: within hitRadius cat widths of the paws
assert.ok(LaserScore.isHit(100, 100, 140, 100, 100, 0.45));
assert.ok(!LaserScore.isHit(100, 100, 150, 100, 100, 0.45));

// counters
g = s(); g.land(true, 'a'); g.land(false); g.land(false);
assert.deepStrictEqual([g.hits, g.misses, g.score], [1, 2, 1]);

// comboCards 1: every hit doubles
g = new LaserScore({ comboCards: 1, comboMult: 3 });
assert.strictEqual(g.land(true, 'a'), 3);
console.log('laser score: ok');
