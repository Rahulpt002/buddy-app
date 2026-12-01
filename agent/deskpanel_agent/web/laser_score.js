/* Laser chase scoring (desk pet mini-game). Pure logic, no DOM: the pet engine reports each
   pounce landing (hit or miss, and the ledge it was on); this keeps the score and the combo.

   - A hit scores 1 point, or `comboMult` while a combo is on.
   - Hits on `comboCards` DIFFERENT ledges in a row start the combo (the hit that completes the
     set already counts double). It stays on until a miss.
   - A miss ends the combo and starts a fresh run.
   Also loaded by agent/tests/laser_score_test.cjs under node. */
(function (root) {
  class LaserScore {
    constructor({ hitRadius = 0.45, comboCards = 3, comboMult = 2 } = {}) {
      this.hitRadius = hitRadius; this.comboCards = Math.max(1, comboCards | 0); this.comboMult = comboMult;
      this.score = 0; this.hits = 0; this.misses = 0; this.combo = false; this.run = [];
    }
    /* is the dot close enough to the cat's paws? distances in px, cw = the cat's width */
    static isHit(px, py, dx, dy, cw, hitRadius) { return Math.hypot(px - dx, py - dy) <= hitRadius * cw; }
    /* a pounce landed: returns the points it scored (0 for a miss) */
    land(hit, ledge) {
      if (!hit) { this.misses++; this.combo = false; this.run = []; return 0; }
      this.hits++; this.run.push(String(ledge));
      if (!this.combo && this.run.length >= this.comboCards) {
        const last = this.run.slice(-this.comboCards);
        if (new Set(last).size === this.comboCards) this.combo = true;
      }
      const pts = this.combo ? this.comboMult : 1;
      this.score += pts;
      return pts;
    }
  }
  if (typeof module !== 'undefined' && module.exports) module.exports = LaserScore;
  else root.LaserScore = LaserScore;
})(typeof window !== 'undefined' ? window : globalThis);
