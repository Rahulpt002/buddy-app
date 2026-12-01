/* DeskPanel desk page: the desk pet (concept 16 Liquid, screens sample/deskpanel-concept-16-liquid copy.html, pet.js).
   The cat's needs, bond, name, settings, food, coins, items and diary live on the laptop agent (topic `pet`),
   so the phone and this page show the same cat; this file only draws it and decides what it does on this screen. */

/* ============================================================
   Desk pet, part 2: behaviour.
   The cat lives in a layer above the whole page, so it stays put when pages change.
   It treats the top edge of every glass card as a ledge it can walk along, jump between
   and climb. Its needs (food, energy, fun), bond XP, coins, items, name, settings, food
   bowl, treats and diary are kept by the laptop agent (topic `pet`) and drift in real time
   there; this file reads them, decides what the cat does on this screen, and tells the
   agent what happened (pet.event / pet.ate ...). Movement and animation run at the
   concept's speed.
   ============================================================ */
window.PET = (() => {
const { S, B, PB, A, icon, clamp, esc } = DP;
const ART = PET_ART, R = Math.random, rand = (a, b) => a + R() * (b - a), pick = a => a[Math.floor(R() * a.length)], now = () => performance.now();

/* Copies of the agent's state, refreshed by sync(). Settings changed here are shown at once
   (pendingCfg) until the agent echoes them back. */
const cfg = { name: 'Mochi', show: true, follow: true, climb: true, focusNap: true, music: true, sound: false, size: 'm', activity: 'normal' };
const st = { hunger: 26, energy: 82, fun: 64, bond: 46, annoy: 0 };
const CFG_KEYS = { show: 'show', follow: 'follow', climb: 'climb', focusNap: 'focus_nap', music: 'music', sound: 'sound', size: 'size', activity: 'activity', name: 'name' };
const pendingCfg = {};
const MOODS = { happy: 'Happy', playful: 'Playful', content: 'Content', hungry: 'Hungry', sleepy: 'Sleepy', sad: 'Sad', angry: 'Angry' };
const LINES = { happy: 'is purring', playful: 'wants to play', content: 'is doing fine', hungry: 'is asking for food', sleepy: 'is sleepy', sad: 'feels ignored', angry: 'is not speaking to you' };
const BOND = ['Stranger', 'Wary', 'Curious', 'Warming up', 'Friendly', 'Trusting', 'Attached', 'Lap cat', 'Shadow', 'Best friends'];
const EXPR = { happy: 'happy', playful: 'wide', content: 'neutral', hungry: 'neutral', sleepy: 'neutral', sad: 'sad', angry: 'angry' };
const UNLOCK_TEXT = { blink: 'Slow-blinks when you pet it', come: 'Always comes when called', gift: 'Brings you a gift every day', music_nap: 'Naps on the Music widget',
  highfive: 'High five: tap its raised paw', greet: 'Greets you when the app opens', follow: 'Follows your pointer between widgets', golden: 'Brings a golden gift every week', best_friends: 'Best friends!' };
const SURF = 'desk';
/* prop sizes (viewBox px, drawn at the cat's scale u, anchored bottom-centre on a ledge) */
const PROP = { yarn: [22, 22], mouse: [26, 16], box: [110, 64], bed: [120, 38], post: [40, 118], perch: [120, 84] };
const PERCH_SEAT = 14;   /* the perch's shelf, above the card's top edge (viewBox px) */
const BED_LIFT = 7;      /* a cat in its bed lies this much above the card's edge */

let scr, view, layer, el, catEl, hitEl, bubbleEl, fxEl, laserEl, toastsEl, hintEl, catchEl, barEl, resEl, desk = false, W = 0, H = 0, cw = 100, ch = 79, u = .72, plats = [], floorP = null, started = false;
const pet = { x: 300, y: 300, dir: 1, plat: null, steps: [], cur: null, mood: 'content', held: false, asleep: false, tilt: 0, pets: [], picks: [], wake: 0, begSince: 0, cls: '', sticky: null, lastPlay: 0, zoomAt: 0, carry: false, lift: 0 };
const ptr = { x: -1, y: -1, t: 0, inside: false, vx: 0, vy: 0 };
const items = { bowl: null, treats: [] };
const laser = { on: false, until: 0 };
const watch = { sessions: null, conn: null };
const gone = new Set();          // bowl/treat ids eaten here, until the agent forgets them
const furn = new Map();          // item -> placed furniture on the current page {el, front, x, y, plat, top}
let toy = null;                  // the toy being played with right now
let round = null;                // the laser chase round being played on this screen
let placing = null;              // furniture following the pointer, waiting to be put on a card
let seen = false, sleepAck = false, shown = null, playAcc = 0, playSecs = 0, treatAt = null, lastPS = '', greeted = false, giftTried = -1e9, furnKey = '';
let seenEv = DP.store.get('pet.seenEvent', null), tab = DP.store.get('pet.tab', 'care');
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ---------- the agent ---------- */
const ag = () => { const p = DP.T.pet; return p && p.status === 'ok' ? p : null; };
const live = () => S.conn === 'live';
function ev(kind, extra = {}) { if (live()) DP.req('pet.event', { kind, ...extra }, { quiet: true }).catch(() => {}); }
function ask(action, params = {}) { return live() ? DP.req(action, params, { quiet: true }).catch(() => null) : Promise.resolve(null); }
/* shop actions: errors ("Need 20 more coins") show as a toast */
function shop(action, params = {}) { return DP.req(action, params).catch(() => null); }
function setCfg(k, v) { cfg[k] = v; pendingCfg[k] = { v, t: Date.now() }; return ask('pet.settings', { [CFG_KEYS[k]]: v }); }
setInterval(() => {
  if (playAcc < .5 && playSecs < 1) return;
  const n = Math.min(30, Math.round(playAcc * 10) / 10), secs = Math.round(playSecs); playAcc = 0; playSecs = 0;
  ev('play', { fun: n, secs });
}, 5000);

/* ---------- helpers ---------- */
const level = () => { const a = ag(); return a && a.level ? clamp(a.level, 1, 10) : clamp(Math.floor(st.bond / 10) + 1, 1, 10); };
/* a bond unlock: the agent's list, else its level table */
const unl = n => { const a = ag(); if (!a) return false; if (Array.isArray(a.unlocked)) return a.unlocked.includes(n); const lv = a.rules && a.rules.unlocks && a.rules.unlocks[n]; return lv != null && level() >= lv; };
const owned = () => (ag() && ag().owned) || [];
const owns = id => owned().includes(id);
const wearing = () => (ag() && ag().wearing) || null;
const coins = () => { const a = ag(); return a && typeof a.coins === 'number' ? a.coins : null; };
const catalog = () => (ag() && ag().catalog) || {};
const KINDS = [['food', 'Food'], ['toys', 'Toys'], ['furniture', 'Furniture'], ['accessories', 'Accessories']];
const itemOf = id => { for (const [k] of KINDS) { const x = (catalog()[k] || []).find(i => i.id === id); if (x) return { ...x, kind: k }; } return null; };
const myPlaces = () => { const a = ag(); return (a && a.placements && a.placements[SURF]) || []; };
const placeOf = id => myPlaces().find(p => p.item === id) || null;
const coinSvg = () => ART.coinIcon || icon('coin');
const tRun = () => !!DP.TM.endsAt && DP.TM.mode === 'focus';  /* the focus timer is running */
const activity = () => reduced ? 'calm' : cfg.activity;
function toLocal(e) { const b = scr.getBoundingClientRect(), k = b.width / scr.offsetWidth; return [(e.clientX - b.left) / k, (e.clientY - b.top) / k]; }
function rectLocal(r) { const b = scr.getBoundingClientRect(), k = b.width / scr.offsetWidth; return { left: (r.left - b.left) / k, right: (r.right - b.left) / k, top: (r.top - b.top) / k, bottom: (r.bottom - b.top) / k }; }
const speed = run => (run ? 2.1 : .55) * cw * (pet.mood === 'sad' && !run ? .55 : 1) * (activity() === 'zoomy' ? 1.15 : activity() === 'calm' ? .85 : 1);

function setLook(pose, expr, flags = '') {
  const w = wearing();
  const c = `cat pose-${pose} x-${expr || EXPR[pet.mood]} mood-${pet.mood} ${flags}${pet.carry ? ' carry' : ''}${w ? ' wear-' + w : ''}`;
  if (c !== pet.cls) { pet.cls = c; catEl.setAttribute('class', c); }
}
/* a short chirp for "Meow sounds" (synthesised, nothing is downloaded) */
function meow() {
  if (!cfg.sound) return;
  try {
    const ac = meow.ac || (meow.ac = new AudioContext()), t = ac.currentTime, o = ac.createOscillator(), g = ac.createGain();
    o.type = 'triangle'; o.frequency.setValueAtTime(520, t); o.frequency.exponentialRampToValueAtTime(880, t + .12); o.frequency.exponentialRampToValueAtTime(430, t + .38);
    g.gain.setValueAtTime(.0001, t); g.gain.exponentialRampToValueAtTime(.12, t + .04); g.gain.exponentialRampToValueAtTime(.0001, t + .42);
    o.connect(g).connect(ac.destination); o.start(t); o.stop(t + .45);
  } catch { /* no audio */ }
}
function say(html, o = {}) {
  bubbleEl.innerHTML = `${o.icon ? icon(o.icon) : ''}<span>${html}</span>${o.btn ? `<button data-act="${o.act}">${o.btn}</button>` : ''}`;
  bubbleEl.classList.remove('on'); void bubbleEl.offsetWidth; bubbleEl.classList.add('on');
  clearTimeout(say.t); pet.sticky = o.sticky || null;
  if (!o.sticky) say.t = setTimeout(() => bubbleEl.classList.remove('on'), (o.dur || 2.4) * 1000);
  if (/^M/.test(html)) meow();
}
function hush() { clearTimeout(say.t); bubbleEl.classList.remove('on'); pet.sticky = null; }
function emote(kind, n = 1) {
  for (let i = 0; i < n; i++) setTimeout(() => {
    const d = document.createElement('div');
    d.style.setProperty('--x', rand(-.2, .3) * cw + 'px'); d.style.setProperty('--y', rand(0, 14) + 'px'); d.style.setProperty('--dx', rand(-14, 14) + 'px');
    d.innerHTML = kind === 'heart' ? ART.heart('#FF7A9C') : kind === 'anger' ? ART.anger : kind === 'note' ? ART.note : kind;
    fxEl.appendChild(d); setTimeout(() => d.remove(), 1500);
  }, i * (n > 4 ? 90 : 180));
}

/* ---------- props: toys and furniture, drawn at the cat's scale ---------- */
function propSvg(kind, front) {
  const f = ART[kind]; if (typeof f !== 'function') return '';
  return kind === 'box' || kind === 'bed' ? f(!!front) : kind === 'yarn' ? f(0) : f();
}
function sizeProp(n, kind) { const [w, h] = PROP[kind] || [40, 40]; n.style.setProperty('--pw', w * u + 'px'); n.style.setProperty('--ph', h * u + 'px'); }
function propEl(kind, front, cls = '') {
  const n = document.createElement('div'); n.className = `pet-item pet-prop prop-${kind} ${cls}`; n.innerHTML = propSvg(kind, front); sizeProp(n, kind);
  if (front) layer.appendChild(n); else layer.insertBefore(n, el);
  return n;
}
const placeAt = (n, x, y) => { n.style.transform = `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px)`; };

/* ---------- ledges: the top edge of every card ---------- */
/* the page's cards in reading order (top, then left): placements refer to them by index */
function cardsInOrder() {
  return [...scr.querySelectorAll('#view .glass.card')].map(n => ({ n, r: n.getBoundingClientRect() })).filter(c => c.r.width > 0)
    .sort((a, b) => (Math.round(a.r.top) - Math.round(b.r.top)) || (a.r.left - b.r.left));
}
function scan() {
  if (!scr) return;
  const b = scr.getBoundingClientRect(), k = b.width / scr.offsetWidth; W = scr.offsetWidth; H = scr.offsetHeight;
  const base = (desk ? .86 : .56) * ({ s: .8, m: 1, l: 1.25 }[cfg.size] || 1);
  u = base; cw = 140 * u; ch = 110 * u; el.style.setProperty('--cw', cw + 'px'); el.style.setProperty('--ch', ch + 'px');
  const vr = view ? view.getBoundingClientRect() : null, out = [];
  scr.querySelectorAll(desk ? '#view .glass.card' : '.view .glass.card, .tabbar .tabs').forEach(n => {
    const r = n.getBoundingClientRect(); if (!r.width) return;
    if (vr && (r.top < vr.top - 1 || r.top > vr.bottom - 6)) return;  /* scrolled out of the page area */
    const x1 = (r.left - b.left) / k, x2 = (r.right - b.left) / k, y = (r.top - b.top) / k, bot = (r.bottom - b.top) / k, inset = Math.min(16, (x2 - x1) * .1);
    if (x2 - x1 < cw * .95 || y < ch * .8 || y > H - 6) return;
    out.push({ x1: x1 + inset, x2: x2 - inset, y, left: x1, right: x2, bottom: bot, node: n, bar: n.classList.contains('tabs'),
      warm: !!n.querySelector('[data-c="cpugpu"],[data-b="cpuTemp"]'), music: n.matches('[data-v="music"]') || !!n.querySelector('[data-b="trTitle"]') });
  });
  floorP = { x1: cw * .4, x2: W - cw * .4, y: H - 3, left: 0, right: W, bottom: H, floor: true };
  out.push(floorP); plats = out;
  layoutFurn();
  if (toy) sizeProp(toy.el, toy.kind), toy.front && sizeProp(toy.front, toy.kind);
}
/* Placed furniture for this screen and page: draw it on its card and add its ledges
   (the post's top platform, the perch's shelf). */
function layoutFurn() {
  const want = myPlaces().filter(p => p.page === S.page && PROP[p.item]), cards = want.length ? cardsInOrder() : [];
  for (const [id, f] of furn) if (!want.some(p => p.item === id)) { f.el.remove(); f.front && f.front.remove(); furn.delete(id); }
  for (const p of want) {
    const c = cards[p.card]; if (!c) { const f = furn.get(p.item); if (f) { f.el.remove(); f.front && f.front.remove(); furn.delete(p.item); } continue; }
    const r = rectLocal(c.r), x = r.left + clamp(p.fx, 0, 1) * (r.right - r.left), y = r.top;
    let f = furn.get(p.item);
    if (!f) {
      f = { item: p.item, el: propEl(p.item, false, 'placed'), front: p.item === 'bed' ? propEl('bed', true, 'front') : null };
      f.el.dataset.item = p.item; f.el.title = `${(itemOf(p.item) || {}).name || p.item}: drag to move`;
      furn.set(p.item, f);
    }
    sizeProp(f.el, p.item); f.front && sizeProp(f.front, p.item);
    f.x = x; f.y = y; f.plat = plats.find(q => q.node === c.n) || null;
    placeAt(f.el, x, y); f.front && placeAt(f.front, x, y);
    f.top = null;
    if (p.item === 'post' && y - PROP.post[1] * u >= ch * .8) { const h = PROP.post[1] * u; f.top = { x1: x - 2, x2: x + 2, y: y - h, left: x - 20 * u, right: x + 20 * u, bottom: y, post: true }; plats.push(f.top); }
    if (p.item === 'perch') { const s = PERCH_SEAT * u; f.top = { x1: x - 34 * u, x2: x + 34 * u, y: y - s, left: x - 60 * u, right: x + 60 * u, bottom: y, perch: true }; plats.push(f.top); }
  }
}
const same = (p, x, y) => Math.abs(p.y - y) < 3 && x >= p.x1 - 14 && x <= p.x2 + 14;
function platUnder(x, y) {
  let best = null;
  for (const p of plats) if (x >= p.x1 - 10 && x <= p.x2 + 10 && p.y >= y - ch * .3 && (!best || p.y < best.y)) best = p;
  if (best) return best;
  let d = 1e9; for (const p of plats) { if (p.y < y - ch * .3) continue; const dx = x < p.x1 ? p.x1 - x : x > p.x2 ? x - p.x2 : 0; if (dx < d) { d = dx; best = p; } }
  return best || floorP;
}
/* the highest ledge near x (the top row), for walking over to a toast */
function topPlatNear(x) {
  const cards = plats.filter(p => !p.floor && !p.bar && !p.post && !p.perch); if (!cards.length) return floorP;
  const top = Math.min(...cards.map(p => p.y)), row = cards.filter(p => p.y < top + ch * .5);
  return row.reduce((a, p) => { const d = q => x < q.x1 ? q.x1 - x : x > q.x2 ? x - q.x2 : 0; return d(p) < d(a) ? p : a; });
}
let sig = '';
function relayout() {
  scan(); const s2 = plats.map(p => `${Math.round(p.x1)},${Math.round(p.x2)},${Math.round(p.y)}`).join('|') + cw;
  /* same layout (scrolling, re-renders): keep going, even mid-jump or mid-climb, off any ledge */
  if (s2 === sig) { const q = pet.plat ? plats.find(p => same(p, pet.x, pet.y)) : null; if (!pet.plat || q) { remap(q || null); return; } }
  sig = s2;
  [items.bowl, ...items.treats].forEach(it => { if (it && it.rest) { const p = platUnder(it.x, it.y - 4); it.y = p.y; it.x = clamp(it.x, p.x1, p.x2); it.plat = p; place(it); } });
  if (toy) endToy(true);
  if (pet.held || !started) return;
  const c = pet.cur;
  if (c && (c.type === 'jump' || c.type === 'climb' || c.type === 'fall')) { pet.steps = []; if (c.type !== 'fall') { pet.cur = null; pet.plat = null; pet.steps = [{ type: 'fall' }]; } return; }
  const p = plats.find(q => same(q, pet.x, pet.y));
  if (c && c.cleanup) c.cleanup();
  pet.steps = []; pet.cur = null; pet.lift = 0;
  if (p) { pet.plat = p; pet.x = clamp(pet.x, p.x1, p.x2); pet.y = p.y; }
  else { pet.plat = null; pet.asleep = false; pet.steps = [{ type: 'fall', startled: true }]; }
}
/* same layout, new objects: keep going, but point queued steps at the fresh ledges */
function remap(q) {
  const find = o => plats.find(p => Math.abs(p.y - o.y) < 3 && Math.abs(p.x1 - o.x1) < 3) || o;
  pet.plat = q; const fix = c => { if (c && c.plat) c.plat = find(c.plat); };
  fix(pet.cur); pet.steps.forEach(fix); [items.bowl, ...items.treats].forEach(it => { if (it && it.plat) it.plat = find(it.plat); });
}

/* ---------- getting from one ledge to another ---------- */
function route(tp, tx, run) {
  const sp = pet.plat || floorP, m = 4, steps = [];
  tx = clamp(tx, tp.x1 + m > tp.x2 - m ? (tp.x1 + tp.x2) / 2 : tp.x1 + m, tp.x1 + m > tp.x2 - m ? (tp.x1 + tp.x2) / 2 : tp.x2 - m);
  if (sp === tp) return [{ type: 'walk', x: tx, run }];
  const ox = clamp(tx, sp.x1 + m, sp.x2 - m), lx = clamp(ox, tp.x1, tp.x2), up = sp.y - tp.y, far = Math.hypot(lx - ox, up);
  steps.push({ type: 'walk', x: ox, run });
  if (far > cw * 1.1) steps.push({ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .32, face: Math.sign(lx - ox) || pet.dir });
  if (cfg.climb && !tp.floor && !tp.bar && !tp.post && !tp.perch && up > ch * 1.3 && tp.bottom - tp.y > ch * 1.2 && R() < .65) {
    const leftSide = Math.abs(ox - tp.left) < Math.abs(ox - tp.right), ex = leftSide ? tp.left - 1 : tp.right + 1;
    const ey = Math.max(tp.y + ch * .55, Math.min(sp.y - ch * .3, tp.bottom - 8));
    steps.push({ type: 'jump', x: ex, y: ey, grab: leftSide ? 1 : -1 }, { type: 'climb', y: tp.y + ch * .12, face: leftSide ? 1 : -1 },
      { type: 'jump', x: leftSide ? tp.x1 + cw * .2 : tp.x2 - cw * .2, y: tp.y, plat: tp, hop: true });
  } else steps.push({ type: 'jump', x: lx, y: tp.y, plat: tp });
  steps.push({ type: 'walk', x: tx, run });
  return steps;
}
const go = (tp, tx, run) => pet.steps.push(...route(tp, tx, run));
function choosePlat(far) {
  const list = plats.filter(p => p !== pet.plat && !p.post && (!p.floor || desk || R() < .25));
  if (!list.length) return pet.plat || floorP;
  if (far) return list.reduce((a, p) => Math.abs((p.x1 + p.x2) / 2 - ptr.x) + Math.abs(p.y - ptr.y) > Math.abs((a.x1 + a.x2) / 2 - ptr.x) + Math.abs(a.y - ptr.y) ? p : a);
  return pick(list);
}

/* ---------- things it does ---------- */
const sit = (dur, extra = {}) => ({ type: 'pose', pose: 'sit', dur, ...extra });
const hop = () => pet.plat && plats.includes(pet.plat) ? [{ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'happy', dur: .2 }, { type: 'jump', x: pet.x, y: pet.y, plat: pet.plat, hop: true }] : [];
function idle() {
  const r = R(), music = cfg.music && DP.media()?.playing && live(), mood = pet.mood;
  const fine = mood === 'content' || mood === 'happy';
  if (fine && unl('best_friends') && r < .06) return pet.steps.push({ type: 'pose', pose: 'stand', flags: 'spin', expr: 'happy', dur: 1.4, on: () => emote('heart', 2) });
  if (fine && unl('highfive') && r < .14) return pet.steps.push(sit(4, { flags: 'paw', expr: 'wide', paw: true }));
  const post = furn.get('post'), perch = furn.get('perch');
  if (post && post.plat && r < .3 && R() < .5) return usePost(post);
  if (perch && perch.top && r < .4 && R() < .5) { go(perch.top, perch.x); return pet.steps.push(sit(rand(4, 7), { expr: R() < .5 ? 'happy' : null })); }
  if (music && r < .45) return pet.steps.push(sit(rand(3, 5), { flags: 'bop', on: () => emote('note', 2) }));
  if (r < .5) return pet.steps.push(sit(rand(2.5, 5)));
  if (r < .62) return pet.steps.push(sit(rand(2.5, 4), { flags: 'groom', expr: 'happy' }));
  if (r < .7) return pet.steps.push({ type: 'pose', pose: 'stand', flags: 'stretch', dur: 1.6 });
  if (r < .78 && mood === 'happy') return pet.steps.push({ type: 'pose', pose: 'stand', flags: 'knead', expr: 'happy', dur: 3, on: () => emote('heart', 2) });
  const tp = choosePlat(); go(tp, rand(tp.x1, tp.x2)); pet.steps.push(sit(rand(1.5, 3.5)));
}
/* the scratching post: scratch it from the side, or climb onto its top and sit */
function usePost(f) {
  if (f.top && R() < .4) { go(f.top, f.x); pet.steps.push(sit(rand(3, 5), { expr: 'happy' })); return; }
  const side = pet.x < f.x ? -1 : 1;
  go(f.plat, f.x + side * cw * .42);
  pet.steps.push({ type: 'pose', pose: 'stand', flags: 'scratch', expr: 'happy', dur: rand(2, 3), face: -side, tick: dt => { playSecs += dt; } });
}
function zoomies() {
  const n = activity() === 'zoomy' ? 6 : activity() === 'calm' ? 2 : 4;
  for (let i = 0; i < n; i++) pet.steps.push({ type: 'fn', fn: () => { const p = R() < .6 ? choosePlat() : pet.plat || floorP; pet.steps.unshift(...route(p, R() < .5 ? p.x1 : p.x2, true)); } });
  const t0 = now();
  pet.steps.push({ type: 'pose', pose: 'stand', expr: 'wide', dur: .5 }, { type: 'fn', fn: () => { ev('play', { fun: pet.mood === 'playful' ? 26 : 8, secs: Math.round((now() - t0) / 1000) }); pet.lastPlay = now(); } });
}
function napSpot() {
  const bed = furn.get('bed');
  if (bed && bed.plat && R() < .85) return { tp: bed.plat, tx: bed.x, bed: true };
  const spots = plats.filter(p => p.warm || (p.music && unl('music_nap')));
  const tp = spots.length && R() < .7 ? pick(spots) : choosePlat();
  return { tp, tx: rand(tp.x1, tp.x2), bed: false };
}
function nap() {
  const { tp, tx, bed } = napSpot();
  go(tp, tx);
  pet.steps.push({ type: 'pose', pose: 'stand', flags: 'knead', dur: 1.6 }, {
    type: 'pose', pose: 'loaf', expr: 'sleep', flags: 'breathe', dur: 1e9, lock: true,
    on: () => { pet.asleep = true; pet.wake = 0; sleepAck = false; hush(); if (bed) pet.lift = BED_LIFT * u; if (!ag()?.asleep) ev('sleep', { warm: !!tp.warm }); },
    tick: (dt, c) => { c.z = (c.z || 0) + dt; if (c.z > 1.7) { c.z = 0; emote('z'); } },
    until: () => st.energy >= 94 && !(cfg.focusNap && tRun()),
    cleanup: () => { pet.lift = 0; if (pet.asleep) { pet.asleep = false; ev('wake'); } }
  }, { type: 'pose', pose: 'stand', flags: 'stretch', dur: 1.6 });
}
function beg() {
  const fresh = ptr.inside && now() - ptr.t < 9000, tp = fresh ? platUnder(ptr.x, ptr.y) : pet.plat || floorP, tx = fresh ? ptr.x : pet.x;
  if (!pet.begSince) pet.begSince = now();
  const long = now() - pet.begSince > 24000;
  if (tp !== pet.plat || Math.abs(tx - pet.x) > cw * 1.6) go(tp, tx + (tx > pet.x ? -1 : 1) * cw * .5, long);
  pet.steps.push(sit(2.4, { flags: 'beg', expr: 'open', on: () => say(long ? 'MEOW. Food. Now.' : 'Meow. I’m hungry', { icon: 'bowl', btn: 'Feed', act: 'petFeed', sticky: 'hungry' }) }), sit(rand(1.6, 3)));
}
function sulk() {
  const tp = choosePlat(true); go(tp, Math.abs(tp.x1 - ptr.x) > Math.abs(tp.x2 - ptr.x) ? tp.x1 : tp.x2);
  pet.steps.push(sit(rand(4, 6), { flags: 'away', expr: 'angry', on: () => { emote('anger'); if (st.hunger > 88) say('Hmph.', { icon: 'bowl', btn: 'Feed', act: 'petFeed', sticky: 'angry' }); } }));
}
function mope() {
  const tp = floorP; if (pet.plat !== tp || R() < .3) go(tp, R() < .5 ? tp.x1 + cw * .3 : tp.x2 - cw * .3);
  pet.steps.push({ type: 'pose', pose: 'loaf', expr: 'sad', dur: rand(5, 8), on: () => say('…', { dur: 2.5 }) });
}
function chase(sec, isLaser, follow) { pet.steps.push({ type: 'chase', until: now() + sec * 1000, laser: !!isLaser, follow: !!follow }); }

/* ---------- toys: the cat plays with the ones it owns ---------- */
function spawnToy(kind, x, p) {
  toy = { kind, x, y: p.y, plat: p, vx: 0, angle: 0, t0: now(), el: propEl(kind, false, 'toy'), front: kind === 'box' ? propEl('box', true, 'toy front') : null };
  placeToy();
}
function placeToy() {
  if (!toy) return;
  placeAt(toy.el, toy.x, toy.y); if (toy.front) placeAt(toy.front, toy.x, toy.y);
  if (toy.kind === 'yarn') { const s = toy.el.querySelector('svg'); if (s) s.style.transform = `rotate(${toy.angle.toFixed(1)}deg)`; }
  if (toy.kind === 'mouse') toy.el.style.setProperty('--mdir', toy.vx < 0 ? -1 : 1);
}
function endToy(now_) {
  if (!toy) return; const t = toy; toy = null;
  const secs = (now() - t.t0) / 1000; playSecs += secs; playAcc += .8 * secs; pet.lastPlay = now();
  const bye = () => { t.el.remove(); t.front && t.front.remove(); };
  if (now_) bye(); else { t.el.classList.add('bye'); t.front && t.front.classList.add('bye'); setTimeout(bye, 500); }
}
function playToy(kind) {
  const p = pet.plat; if (!p || p.post || p.perch || toy) return idle();
  const d = pet.x + pet.dir * cw * .9 > p.x2 || pet.x + pet.dir * cw * .9 < p.x1 ? -pet.dir : pet.dir;
  const x = clamp(pet.x + d * cw * (kind === 'box' ? 1.1 : .9), p.x1, p.x2);
  spawnToy(kind, x, p);
  const side = () => toy && toy.x >= pet.x ? 1 : -1;
  if (kind === 'yarn') {
    for (let i = 0, n = 2 + (R() < .5 ? 1 : 0); i < n; i++) pet.steps.push(
      { type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .35, on: c => { c.face = side(); pet.dir = side(); } },
      { type: 'toyrun', run: true, near: .34, until: now() + 6000 },
      { type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .18, on: () => { if (toy) { toy.vx = side() * rand(190, 330) * u / .86; emote('!'); } } });
  } else if (kind === 'mouse') {
    for (let i = 0; i < 2; i++) pet.steps.push(
      { type: 'toyrun', run: false, flags: 'crouch walk', near: .95, until: now() + 6000 },
      { type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .5, on: () => { pet.dir = side(); } },
      { type: 'fn', fn: () => { if (!toy) return; pet.steps.unshift({ type: 'jump', x: clamp(toy.x - side() * cw * .12, p.x1, p.x2), y: p.y, plat: p, pounce: true }); } },
      { type: 'pose', pose: 'stand', flags: 'knead', expr: 'happy', dur: .5, on: () => { if (toy) toy.vx = side() * rand(110, 180) * u / .86; } });
  } else if (kind === 'box') {
    pet.steps.push(
      { type: 'fn', fn: () => { if (!toy) return; const s = side(); pet.steps.unshift({ type: 'walk', x: clamp(toy.x - s * cw * .8, p.x1, p.x2) }, { type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .4, face: s }, { type: 'jump', x: toy.x, y: p.y, plat: p, hop: true }); } },
      { type: 'pose', pose: 'loaf', expr: 'happy', dur: rand(6, 10), lock: true, on: () => { pet.inBox = true; }, cleanup: () => { pet.inBox = false; } },
      { type: 'fn', fn: () => { const s = R() < .5 ? -1 : 1; pet.steps.unshift({ type: 'jump', x: clamp(pet.x + s * cw * .9, p.x1, p.x2), y: p.y, plat: p, hop: true }); } });
  }
  pet.steps.push({ type: 'fn', fn: () => endToy(false) }, sit(rand(1.2, 2.2), { expr: 'happy' }));
}
function maybeToy(chance) {
  const toys = owned().filter(id => id === 'yarn' || id === 'mouse' || id === 'box');
  if (!toys.length || R() > chance || !pet.plat || pet.plat.post || pet.plat.perch) return false;
  playToy(pick(toys)); return true;
}

/* ---------- gifts (bond 4: every day, bond 9: a golden one every week) ---------- */
function giftFlow() {
  giftTried = now(); const golden = ag().gift_ready === 'golden';
  const fresh = ptr.inside && now() - ptr.t < 9000, tp = fresh ? platUnder(ptr.x, ptr.y) : platUnder(W / 2, H * .45), tx = fresh ? ptr.x : W / 2;
  pet.steps.push({ type: 'fn', fn: () => { pet.carry = true; } });
  go(tp, tx + (tx > pet.x ? -1 : 1) * cw * .4);
  pet.steps.push(sit(9, { expr: 'happy', keep: true, on: () => say(golden ? 'A golden gift for you!' : 'A gift for you', { icon: 'coin', btn: 'Take it', act: 'petGift', sticky: 'gift' }),
    cleanup: () => { if (pet.sticky === 'gift') hush(); pet.carry = false; } }));
}

function think() {
  if (laser.on && (round || pet.mood !== 'angry')) return chase(4, true);
  if (items.treats.some(t => t.rest) || (items.bowl && items.bowl.rest)) return fetchFood();
  const a = ag();
  if (a && a.gift_ready && (unl('gift') || unl('golden')) && now() - giftTried > 45000 && !['angry', 'sleepy', 'hungry'].includes(pet.mood)) return giftFlow();
  /* bond 8: follows the pointer between widgets even when it isn't playful */
  if (unl('follow') && cfg.follow && (pet.mood === 'content' || pet.mood === 'happy') && ptr.inside && now() - ptr.t < 4000 && R() < .6) return chase(rand(6, 10), false, true);
  switch (pet.mood) {
    case 'angry': return sulk();
    case 'hungry': return beg();
    case 'sleepy': return nap();
    case 'sad': return mope();
    case 'playful':
      if (cfg.follow && ptr.inside && now() - ptr.t < 6000 && R() < .75) { pet.steps.push({ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .6 }); return chase(rand(9, 15)); }
      if (maybeToy(.55)) return;
      if (activity() !== 'calm' || R() < .4) return zoomies();
      return idle();
    case 'happy': if (R() < .35) { pet.steps.push(sit(2.2, { expr: 'happy', on: () => emote('heart', 2) })); return; } if (maybeToy(.08)) return; return idle();
    default: if (now() > pet.zoomAt && activity() === 'zoomy') { pet.zoomAt = now() + 30000; return zoomies(); } if (maybeToy(.1)) return; return idle();
  }
}

/* ---------- food, treats, laser ----------
   The agent owns the bowl and the treats (by id), so every screen shows the same food.
   Feed / Treat ask the agent; sync() places what the agent says is out and removes what it
   says is gone; the screen whose cat finishes eating reports it with pet.ate. */
function place(it) { it.el.style.transform = `translate(${it.x}px, ${it.y}px)`; }
function feed(food = 'kibble') {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  if (items.bowl) return;
  return food === 'kibble' ? ask('pet.feed', { food }) : shop('pet.feed', { food });
}
function treat() {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  treatAt = { x: ptr.x, y: ptr.y, inside: ptr.inside, t: now() };
  ask('pet.treat');
}
function placeBowl(id, food) {
  const p = pet.plat && !pet.plat.bar && !pet.plat.post && !pet.plat.perch ? pet.plat : floorP, d = pet.x < (p.x1 + p.x2) / 2 ? 1 : -1;
  const x = clamp(pet.plat === p ? pet.x + d * cw * 1.1 : (p.x1 + p.x2) / 2, p.x1 + 20, p.x2 - 20), n = document.createElement('div');
  n.className = 'pet-item pet-bowl'; n.innerHTML = ART.bowl(1, food); layer.insertBefore(n, el);
  items.bowl = { id, food, el: n, x, y: p.y, plat: p, fill: 1, rest: true }; place(items.bowl);
  hush(); wakeUp(); interrupt();
}
function spawnTreat(id) {
  const n = document.createElement('div'); n.className = 'pet-item pet-treat'; n.innerHTML = ART.treat; layer.insertBefore(n, el);
  const at = treatAt && now() - treatAt.t < 4000 ? treatAt : ptr; treatAt = null;
  const x = clamp(at.inside && at.y < H * .8 ? at.x : pet.x + rand(-1, 1) * cw * 2.5, 30, W - 30);
  items.treats.push({ id, el: n, x, y: at.inside ? Math.max(20, at.y) : 30, vy: 0, rest: false }); wakeUp(); interrupt();
}
function removeTreat(t) { const i = items.treats.indexOf(t); if (i >= 0) items.treats.splice(i, 1); t.el.remove(); }
function syncFood(a) {
  const b = a.bowl && !gone.has(a.bowl.id) ? a.bowl : null;
  if (items.bowl && (!b || items.bowl.id !== b.id)) { items.bowl.el.remove(); items.bowl = null; }
  if (b && !items.bowl && cfg.show) placeBowl(b.id, b.food || 'kibble');
  const out = (a.treats || []).filter(t => !gone.has(t.id)), ids = new Set(out.map(t => t.id));
  for (const t of [...items.treats]) if (!ids.has(t.id)) removeTreat(t);
  if (cfg.show) for (const t of out) if (!items.treats.some(x => x.id === t.id)) spawnTreat(t.id);
  const known = new Set([a.bowl && a.bowl.id, ...(a.treats || []).map(t => t.id)]);
  for (const id of gone) if (!known.has(id)) gone.delete(id);
}
function fetchFood() {
  const t = items.treats.find(i => i.rest), it = t || items.bowl; if (!it) return idle();
  const p = it.plat && plats.includes(it.plat) ? it.plat : platUnder(it.x, it.y - 4), side = pet.x <= it.x ? -1 : 1;
  go(p, it.x + side * cw * .36, true);
  pet.steps.push({
    type: 'pose', pose: 'stand', flags: 'eat', dur: t ? 1.3 : 4.2, lock: true, face: -side,
    tick: (dt, c) => { if (!t && items.bowl) { const f = Math.max(0, 1 - c.t / 4); if (Math.abs(f - items.bowl.fill) > .2 || f === 0) { items.bowl.fill = f; items.bowl.el.innerHTML = ART.bowl(f, items.bowl.food); } } },
    end: () => {
      if (t) { if (items.treats.includes(t)) { removeTreat(t); gone.add(t.id); ask('pet.ate', { treat: t.id }); emote('heart'); } }
      else if (items.bowl) { const bw = items.bowl; items.bowl = null; gone.add(bw.id); setTimeout(() => bw.el.remove(), 900); ask('pet.ate', { bowl: bw.id }); pet.begSince = 0; emote('heart', 3); }
    }
  });
  if (!t) pet.steps.push(sit(3, { flags: 'groom', expr: 'happy' }));
}
/* ---------- laser chase (mini-game) ----------
   A round lasts rules.laser.seconds. The dot follows the pointer, the cat chases it and pounces;
   a pounce landing on the dot scores (LaserScore keeps the score and the combo). The agent takes
   the cat's energy at the start and pays coins at the end (pet.game.start / finish). */
const LR = () => Object.assign({ seconds: 30, hit_radius: .45, combo_cards: 3, combo_mult: 2 }, (ag() && ag().rules && ag().rules.laser) || {});
const LASER_WHY = { asleep: n => `${n} is asleep`, sulking: n => `${n} is sulking`, tired: () => `Too tired (${Math.round(st.energy)}%)` };
/* why a round can't start right now (null = it can) */
function laserBlock() {
  const a = ag(), n = cfg.name || 'Your cat';
  if (!cfg.show) return 'The cat is hidden';
  if (!live()) return 'The laptop isn’t connected';
  if (pet.asleep || (cfg.focusNap && tRun())) return LASER_WHY.asleep(n);
  const w = a && a.laser && !a.laser.can_start ? a.laser.why : null;
  return w ? (LASER_WHY[w] || LASER_WHY.tired)(n) : null;
}
async function startRound() {
  if (round || laserBlock()) return;
  const r = await DP.req('pet.game.start', { game: 'laser' }).catch(() => null);  /* "Too tired"... shows as a toast */
  if (!r || !r.round || round) return;
  const L = LR();
  round = { id: r.round, secs: r.seconds || L.seconds, endsAt: now() + (r.seconds || L.seconds) * 1000,
    scorer: new LaserScore({ hitRadius: L.hit_radius, comboCards: L.combo_cards, comboMult: L.combo_mult }) };
  if (ptr.x < 0) { ptr.x = W / 2; ptr.y = H * .45; }
  laser.on = true; laser.until = round.endsAt; laserEl.classList.add('on');
  catchEl.classList.add('on'); barEl.classList.add('on'); hideResult(); stopPlacing();
  if (toy) endToy(true);
  wakeUp(false); hush(); interrupt();
  pet.steps.push({ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .4 }); chase(4, true);
  drawBar(true); DP.changed();
}
async function endRound() {
  const r = round; if (!r) return; round = null;
  laser.on = false; laserEl.classList.remove('on'); catchEl.classList.remove('on'); barEl.classList.remove('on'); interrupt();
  pet.steps.push(sit(2.4, { expr: 'happy', keep: true, on: () => emote('heart', 2) }));
  const score = r.scorer.score;
  const res = live() ? await DP.req('pet.game.finish', { game: 'laser', round: r.id, score }, { quiet: true }).catch(() => null) : null;
  showResult(score, res); DP.changed();
}
/* a pounce came down: did the paws land on the dot? If the dot has moved on to another ledge
   meanwhile, the cat was just following it: no point, and no miss (leading it from card to card
   mustn't break a combo). */
function scorePounce(c) {
  const r = round; if (!r) return;
  const px = pet.x + pet.dir * cw * .25, py = pet.y - ch * .35;
  const hit = LaserScore.isHit(px, py, ptr.x, ptr.y, cw, LR().hit_radius);
  const p = platUnder(ptr.x, ptr.y), mine = (c && c.plat) || platUnder(pet.x, pet.y + 1);
  if (!hit && p !== mine) return;
  const key = p.floor ? 'floor' : p.bar ? 'bar' : `${Math.round(p.left)}:${Math.round(p.y)}`;
  const was = r.scorer.combo, pts = r.scorer.land(hit, key);
  if (hit) { emote(`<b class="pts${r.scorer.combo ? ' x' : ''}">+${pts}</b>`); if (r.scorer.combo && !was) emote(`<b class="pts x">Combo ×${LR().combo_mult}</b>`); }
  drawBar(true);
}
function drawBar(force) {
  const r = round; if (!r) return;
  const left = Math.max(0, Math.ceil((r.endsAt - now()) / 1000)), sc = r.scorer;
  const k = `${left}|${sc.score}|${sc.combo}`; if (!force && k === drawBar.k) return; drawBar.k = k;
  barEl.innerHTML = `${icon('laser')}<span class="lt">${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}</span>`
    + `<span class="ls">Score <b>${sc.score}</b></span>${sc.combo ? `<span class="lc">Combo ×${LR().combo_mult}</span>` : ''}<button data-act="petLaserStop">Stop</button>`;
}
function showResult(score, res) {
  const a = ag() || {}, n = cfg.name || 'Your cat';
  let coinsLine;
  if (!res) coinsLine = live() ? 'Couldn’t save this round' : 'The laptop isn’t connected, so this round didn’t count';
  else if (res.coins > 0) coinsLine = `${coinSvg()}<b>+${res.coins}</b>&nbsp;coins`;
  else if (!res.paid_round) coinsLine = `No coins: ${(a.laser && a.laser.paid_max) || 3} paid rounds today`;
  else coinsLine = 'Not enough points for a coin';
  const best = res ? (res.new_best ? '<span class="nb">New best!</span>' : `<span class="mu">Best ${res.best}</span>`) : '';
  resEl.innerHTML = `<div class="lh">${icon('laser')}<b>${score}</b>&nbsp;point${score === 1 ? '' : 's'}</div><div class="lcoins">${coinsLine}</div>${best}`
    + `<div class="mu lfoot">${esc(n)} had fun. Tap to close.</div>`;
  resEl.classList.add('on'); clearTimeout(showResult.t); showResult.t = setTimeout(hideResult, 4000);
}
function hideResult() { clearTimeout(showResult.t); resEl.classList.remove('on'); }
function call() {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  ev('touch');
  if (pet.asleep) return emote('z');
  /* bond 3: always comes when called */
  if (!unl('come') && (pet.mood === 'angry' || (level() < 3 && R() < .5))) { interrupt(); pet.steps.push(sit(2.5, { flags: pet.mood === 'angry' ? 'away' : '', on: () => say(pet.mood === 'angry' ? 'Hmph.' : '…no.', { dur: 2 }) })); return; }
  const tx = ptr.inside ? ptr.x : W / 2, tp = ptr.inside ? platUnder(ptr.x, ptr.y) : floorP;
  interrupt(); go(tp, tx, true); pet.steps.push(sit(3.5, { expr: 'wide', on: () => say('Mrrp?', { dur: 2 }) }));
}
/* bond 7: greets you when the page opens */
function greet() {
  const tp = platUnder(W / 2, H * .45);
  interrupt(); go(tp, W / 2 + (pet.x < W / 2 ? -1 : 1) * cw * .3);
  pet.steps.push(sit(3, { expr: 'happy', keep: true, on: () => { say('Mrrp! Welcome back', { dur: 2.6 }); emote('heart', 3); } }));
}
/* tell = false when the agent already knows (woken event, or woken on another screen) */
function wakeUp(tell = true) { if (pet.asleep) { pet.asleep = false; if (tell) ev('wake'); if (pet.cur && pet.cur.until) pet.cur = null; } }
/* drop whatever it was doing; anything mid-air finishes its arc first */
function interrupt() {
  if (pet.held) return; const c = pet.cur;
  if (c && (c.type === 'jump' || c.type === 'climb' || c.type === 'fall')) {
    /* mid-air finishes its arc; mid-climb also finishes getting on top, or it'd hang off the card's side and fall */
    const hanging = c.type === 'climb' || (c.type === 'jump' && c.grab), top = hanging ? pet.steps.findIndex(s => s.type === 'jump' && s.plat) : -1;
    pet.steps = top < 0 ? [] : pet.steps.slice(0, top + 1); if (toy) endToy(false); return;
  }
  pet.steps = []; if (c && c.cleanup) c.cleanup(); pet.cur = null;
  if (toy) endToy(false);
}

/* ---------- touching the cat ---------- */
function stroke() {
  const t = now(), c0 = pet.cur;
  /* bond 6: the raised paw is a high five */
  if (c0 && c0.paw && !pet.asleep) {
    c0.paw = false; c0.dur = 0;
    pet.steps.unshift({ type: 'pose', pose: 'sit', flags: 'highfive', expr: 'happy', dur: .6, keep: true, on: () => { emote('heart', 2); ask('pet.highfive'); } }, sit(1.6, { expr: 'happy', keep: true }));
    return;
  }
  pet.pets = pet.pets.filter(x => t - x < 9000); pet.pets.push(t);
  if (pet.mood === 'angry') { ev('hiss'); emote('anger'); say('Hss!', { dur: 1.4 }); interrupt(); pet.steps.push({ type: 'pose', pose: 'stand', flags: 'puff', expr: 'open', dur: .9 }); return; }
  if (pet.asleep) { pet.wake++; if (pet.wake < 3) { emote(level() >= 6 ? 'heart' : 'z'); return; } wakeUp(false); ev('woken', { gentle: level() >= 7 }); say('Mrrow?!', { dur: 1.6 }); return; }
  if (pet.pets.length > 9) { ev('overstim'); pet.pets = []; say('Enough.', { dur: 1.6 }); emote('anger'); return; }
  ev('stroke', { first: pet.pets.length === 1 }); emote('heart');
  const c = pet.cur; if (!c || (c.type === 'pose' && !c.lock) || c.type === 'walk' && !c.run) {
    interrupt();
    /* bond 2: a slow blink back at you */
    pet.steps.push(sit(2.2, { keep: true, expr: unl('blink') ? 'blink' : 'happy', on: () => say('Purr…', { dur: 1.6 }) }));
  }
}
function pickUp() {
  const t = now(); pet.picks = pet.picks.filter(x => t - x < 20000); pet.picks.push(t);
  wakeUp(); interrupt(); pet.held = true; pet.plat = null; pet.lift = 0; hush(); el.classList.add('held', 'inair');
  if (pet.picks.length >= 3) { ev('picked'); pet.picks = []; emote('anger'); } else ev('touch');
  setLook('stand', pet.mood === 'angry' ? 'angry' : 'wide', 'vert held');
}
function drop() { pet.held = false; el.classList.remove('held'); pet.cur = null; pet.steps = [{ type: 'fall', vx: clamp(ptr.vx, -900, 900), vy: clamp(ptr.vy, -900, 600) }]; }

/* ---------- step runner ---------- */
function begin(c) {
  c.t = 0;
  if (c.type === 'jump') { c.x0 = pet.x; c.y0 = pet.y; const d = Math.hypot(c.x - c.x0, c.y - c.y0); c.T = clamp(.3 + d / (cw * 9), .3, .95); c.h = Math.max(ch * .5, d * .22); if (c.x !== c.x0) pet.dir = c.face || Math.sign(c.x - c.x0); pet.plat = null; el.classList.add('inair'); }
  if (c.type === 'fall') { c.vx = c.vx || 0; c.vy = c.vy || 0; pet.plat = null; el.classList.add('inair'); }
  if (c.type === 'climb') pet.dir = c.face;
  if (c.type === 'pose') { if (c.face) pet.dir = c.face; c.on && c.on(c); if (c.face) pet.dir = c.face; }
  if (c.type === 'fn') { c.fn(); pet.cur = null; }
}
function land(p, c) {
  pet.plat = p; pet.y = p.y; pet.x = clamp(pet.x, p.x1, p.x2); pet.tilt = 0; el.classList.remove('inair');
  if (c && c.type === 'fall') { const hard = c.vy > ch * 14; if (hard && !c.startled) ev('landed'); pet.steps.unshift({ type: 'pose', pose: 'stand', expr: 'wide', flags: hard ? 'puff' : '', dur: hard ? .7 : .3, on: () => { if (c.startled) emote('!'); } }); }
}
function step(dt) {
  if (pet.held) return;
  if (!pet.cur) { pet.cur = pet.steps.shift(); if (!pet.cur) { think(); pet.cur = pet.steps.shift(); } if (!pet.cur) return; begin(pet.cur); if (!pet.cur) return; }
  const c = pet.cur; c.t += dt;
  switch (c.type) {
    case 'walk': {
      const p = pet.plat; if (!p) { pet.cur = { type: 'fall' }; begin(pet.cur); return; }
      const tx = clamp(c.x, p.x1, p.x2), dx = tx - pet.x, v = speed(c.run) * dt;
      if (Math.abs(dx) <= Math.max(v, 1.5)) { pet.x = tx; pet.cur = null; setLook('stand', null); return; }
      pet.dir = Math.sign(dx); pet.x += pet.dir * v; setLook('stand', c.run ? 'wide' : null, c.run ? 'run' : 'walk'); return;
    }
    case 'toyrun': {  /* run (or stalk) up to the toy, which may still be rolling */
      const p = pet.plat; if (!p || !toy) { pet.cur = null; return; }
      const s = toy.x >= pet.x ? 1 : -1, tx = clamp(toy.x - s * cw * c.near, p.x1, p.x2), dx = tx - pet.x, v = speed(c.run) * (c.run ? 1 : .7) * dt;
      if (Math.abs(dx) <= Math.max(v, 2) || now() > c.until) { pet.dir = s; pet.cur = null; setLook('stand', 'wide', 'crouch'); return; }
      pet.dir = Math.sign(dx); pet.x += pet.dir * v; setLook('stand', 'wide', c.flags || (c.run ? 'run' : 'walk')); return;
    }
    case 'jump': {
      const k = Math.min(1, c.t / c.T), e = k, x = c.x0 + (c.x - c.x0) * e, y = c.y0 + (c.y - c.y0) * e - 4 * c.h * e * (1 - e);
      const vy = (c.y - c.y0) - 4 * c.h * (1 - 2 * e), vx = Math.abs(c.x - c.x0) + 1;
      pet.tilt = clamp(Math.atan2(vy, vx) * 57.3, -38, 38); pet.x = x; pet.y = y; setLook('stand', 'wide', 'air');
      if (k >= 1) { pet.tilt = 0; pet.cur = null; if (c.pounce) scorePounce(c); if (c.grab) { pet.dir = c.grab; setLook('stand', 'wide', 'vert climb'); } else if (c.plat && plats.includes(c.plat)) land(c.plat); else pet.steps.unshift({ type: 'fall' }); }
      return;
    }
    case 'climb': {
      pet.y -= cw * .85 * dt; setLook('stand', 'wide', 'vert climb');
      if (pet.y <= c.y) { pet.y = c.y; pet.cur = null; } return;
    }
    case 'fall': {
      const y0 = pet.y; c.vy += ch * 26 * dt; pet.x += c.vx * dt; pet.y += c.vy * dt; c.vx *= (1 - 1.2 * dt);
      if (pet.x < cw * .3) { pet.x = cw * .3; c.vx = Math.abs(c.vx) * .4; } if (pet.x > W - cw * .3) { pet.x = W - cw * .3; c.vx = -Math.abs(c.vx) * .4; }
      if (pet.y < ch * .7 && c.vy < 0) { pet.y = ch * .7; c.vy = 0; }
      if (Math.abs(c.vx) > 20) pet.dir = Math.sign(c.vx);
      pet.tilt = clamp(c.vy / (ch * 12) * 30, -30, 30); setLook('stand', 'wide', 'air');
      if (c.vy > 0) for (const p of plats) if (y0 <= p.y + 1 && pet.y >= p.y && pet.x >= p.x1 - 12 && pet.x <= p.x2 + 12) { pet.cur = null; land(p, c); return; }
      if (pet.y > H + 40) { pet.cur = null; pet.y = floorP.y; land(floorP, c); } return;
    }
    case 'pose': {
      setLook(c.pose, c.expr, c.flags || ''); c.tick && c.tick(dt, c);
      if (c.t >= c.dur || (c.until && c.until())) { c.end && c.end(); c.cleanup && c.cleanup(); pet.cur = null; } return;
    }
    case 'chase': {
      const t = now(), p = pet.plat;
      if (!p) { pet.cur = { type: 'fall' }; begin(pet.cur); return; }
      if (t > c.until || (c.laser && !laser.on) || (!c.laser && (!ptr.inside || t - ptr.t > 4500 || !cfg.follow))) { pet.cur = null; if (!c.laser) pet.steps.push(sit(1.6)); return; }
      const tp = platUnder(ptr.x, ptr.y);
      if (tp !== p) { pet.steps = [...route(tp, ptr.x, !c.follow), { type: 'chase', until: c.until, laser: c.laser, follow: c.follow }]; pet.cur = null; return; }
      const tx = clamp(ptr.x, p.x1, p.x2), dx = tx - pet.x;
      if (!c.follow) { if (!(round && c.laser)) { playAcc += (c.laser ? 1.5 : .8) * dt; playSecs += dt; } pet.lastPlay = t; }
      if (round && c.laser) {   /* the mini-game: pounce at the dot whenever it's within reach on this ledge */
        c.cool = (c.cool || 0) - dt;
        const ddx = ptr.x - pet.x, reach = Math.abs(ptr.y - (p.y - ch * .35)) < ch * 1.1;
        if (c.cool <= 0 && reach && Math.abs(ddx) < cw * 1.8) {
          if (Math.abs(ddx) > 2) pet.dir = Math.sign(ddx);
          const jx = clamp(ptr.x - pet.dir * cw * .25, p.x1, p.x2);
          pet.steps = [{ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .18, face: pet.dir }, { type: 'jump', x: jx, y: p.y, plat: p, pounce: true, face: pet.dir }, { type: 'chase', until: c.until, laser: true, cool: .55 }];
          pet.cur = null; return;
        }
      }
      if (Math.abs(dx) > cw * (c.follow ? .45 : .2)) { pet.dir = Math.sign(dx); pet.x += pet.dir * Math.min(Math.abs(dx), speed(!c.follow) * dt); setLook('stand', c.follow ? null : 'wide', c.follow ? 'walk' : 'run'); return; }
      if (c.follow) { setLook('sit', 'happy', ''); return; }
      const above = pet.y - ptr.y; c.cool = (c.cool || 0) - dt;
      if (above > ch * .7 && above < ch * 2.6 && c.cool <= 0 && Math.abs(ptr.x - pet.x) < cw * .5) {
        pet.steps = [{ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .28 }, { type: 'jump', x: ptr.x, y: ptr.y + ch * .45, pounce: true }, { type: 'chase', until: c.until, laser: c.laser, cool: round ? .55 : 1.2 }]; pet.cur = null; return;
      }
      setLook(above > ch * .7 ? 'sit' : 'stand', 'wide', above > ch * .7 ? 'beg' : 'crouch'); return;
    }
  }
}

/* ---------- coins, level-ups and gifts arriving from the agent ---------- */
function onEvents(a) {
  const evs = (a.events || []).filter(e => e && typeof e.id === 'number').sort((x, y) => x.id - y.id);
  const max = evs.length ? evs[evs.length - 1].id : 0;
  if (seenEv == null || max < seenEv) { seenEv = max; DP.store.set('pet.seenEvent', seenEv); return; }  /* first visit, or a fresh agent */
  const fresh = evs.filter(e => e.id > seenEv); if (!fresh.length) return;
  seenEv = max; DP.store.set('pet.seenEvent', seenEv);
  let coinX = null, lvl = null;
  fresh.forEach((e, i) => setTimeout(() => {
    if (e.type === 'level') toastLine(`${icon('heart')}<b>Bond level ${e.level || level()}</b><span>${esc(UNLOCK_TEXT[e.unlock] || e.text || '')}</span>`, 'lvl');
    else if (e.coins > 0) toastLine(`${coinSvg()}<b>+${e.coins}</b><span>${esc(e.text || '')}</span>`);
    else if (e.text) toastLine(`<span>${esc(e.text)}</span>`);
  }, i * 450));
  for (const e of fresh) { if (e.type === 'level') lvl = e; else if (e.coins > 0) coinX = toastX(); }
  if (lvl) celebrate(); else if (coinX != null) coinReact(coinX);
  const pill = scr.querySelector('#coins .coinpill'); if (pill && fresh.some(e => e.coins > 0)) { pill.classList.remove('bump'); void pill.offsetWidth; pill.classList.add('bump'); }
}
/* where coin toasts appear: under the coin pill */
function toastX() {
  const pill = scr.querySelector('#coins .coinpill'); if (!pill) return W * .7;
  const r = rectLocal(pill.getBoundingClientRect()); return (r.left + r.right) / 2;
}
function toastLine(html, cls = '') {
  const x = toastX(), pill = scr.querySelector('#coins .coinpill'), top = pill ? rectLocal(pill.getBoundingClientRect()).bottom + 8 : 60;
  toastsEl.style.left = clamp(x, 140, W - 140) + 'px'; toastsEl.style.top = top + 'px';
  const t = document.createElement('div'); t.className = `glass cointoast ${cls}`; t.setAttribute('role', 'status'); t.innerHTML = html;
  toastsEl.appendChild(t); while (toastsEl.children.length > 4) toastsEl.firstChild.remove();
  setTimeout(() => t.classList.add('out'), 3200); setTimeout(() => t.remove(), 3700);
}
/* coins landed: a happy jump, then over to the ledge nearest the toast */
function coinReact(tx) {
  if (!started || !cfg.show || pet.held) return;
  if (pet.asleep || (pet.cur && pet.cur.lock)) { emote('!'); return; }
  interrupt();
  pet.steps.push(...hop(), { type: 'fn', fn: () => { const tp = topPlatNear(tx); pet.steps.unshift(...route(tp, tx, true)); } }, sit(2.6, { expr: 'happy', keep: true, on: () => emote('heart') }));
}
function celebrate() {
  if (!started || !cfg.show || pet.held) return;
  if (pet.asleep) { emote('heart', 4); return; }
  interrupt();
  pet.steps.push(...hop(), sit(2.8, { expr: 'happy', keep: true, on: () => { emote('heart', 8); say('Mrrrp!', { dur: 2 }); } }));
}

/* ---------- placing furniture on a card ---------- */
function startPlacing(item, drag) {
  stopPlacing();
  const ghost = document.createElement('div'); ghost.className = 'pet-ghost pet-prop prop-' + item; ghost.innerHTML = propSvg(item, false) + (item === 'bed' ? propSvg('bed', true) : ''); sizeProp(ghost, item);
  scr.appendChild(ghost);
  placing = { item, ghost, drag: !!drag, moved: 0, x0: ptr.x, y0: ptr.y };
  const f = furn.get(item); if (f && drag) { f.el.classList.add('lifting'); f.front && f.front.classList.add('lifting'); }
  hintEl.innerHTML = `${icon('pin')}<span>${drag ? 'Drop it on the top of a widget. Off any widget puts it away.' : `Click near the top of a widget to place the ${esc(((itemOf(item) || {}).name || item).toLowerCase())}. You can switch pages first.`}</span><button data-act="petPlaceCancel">Cancel</button>`;
  hintEl.classList.add('on'); moveGhost();
}
function stopPlacing() {
  if (!placing) return;
  placing.ghost.remove(); const f = furn.get(placing.item); if (f) { f.el.classList.remove('lifting'); f.front && f.front.classList.remove('lifting'); }
  placing = null; hintEl.classList.remove('on');
}
function moveGhost() { if (placing && ptr.x >= 0) placeAt(placing.ghost, ptr.x, ptr.y + 10); }
/* the card under a pointer event, if the point is on its top half */
function cardAt(e) {
  const hit = document.elementsFromPoint(e.clientX, e.clientY).find(n => n.matches && n.matches('#view .glass.card')); if (!hit) return null;
  const r = hit.getBoundingClientRect(); if (e.clientY > r.top + r.height / 2) return null;
  const idx = cardsInOrder().findIndex(c => c.n === hit); if (idx < 0) return null;
  const lr = rectLocal(r);   /* the same rule as scan(): too high or too narrow for the cat to stand on */
  if (lr.right - lr.left < cw * .95 || lr.top < ch * .8 || lr.top > H - 6) return { out: true };
  return { card: idx, fx: Math.round(clamp((e.clientX - r.left) / r.width, .05, .95) * 1000) / 1000 };
}
function dropAt(e) {
  const p = placing; if (!p) return false;
  const c = cardAt(e);
  if (c && c.out) { DP.toast('The cat can’t get up there. Pick a lower widget.'); return 'out'; }
  if (c) { shop('pet.place', { surface: SURF, item: p.item, page: S.page, card: c.card, fx: c.fx }); stopPlacing(); return true; }
  return false;
}

/* ---------- the agent's state, and mood ---------- */
/* Copy the agent's latest `pet` snapshot into cfg / st, and the food it says is out. */
function sync() {
  const a = ag(); if (!a) return;
  for (const k of ['hunger', 'energy', 'fun', 'bond', 'annoy']) if (typeof a[k] === 'number') st[k] = a[k];
  const s = { ...(a.settings || {}), name: a.name };
  for (const [k, ak] of Object.entries(CFG_KEYS)) {
    if (s[ak] === undefined || s[ak] === null) continue;
    const pend = pendingCfg[k];
    if (pend && s[ak] !== pend.v && Date.now() - pend.t < 4000) continue;
    delete pendingCfg[k];
    if (cfg[k] !== s[ak]) { cfg[k] = s[ak]; if (k === 'size') relayout(); }
  }
  const lbl = `${cfg.name || 'Your cat'}, your cat. Click to pet, drag to pick up.`;
  if (hitEl.getAttribute('aria-label') !== lbl) hitEl.setAttribute('aria-label', lbl);
  seen = true;
  const show = cfg.show;
  if (show !== shown) { shown = show; layer.classList.toggle('off', !show); if (show) relayout(); }
  onEvents(a);
  const fk = JSON.stringify(myPlaces()); if (fk !== furnKey) { furnKey = fk; if (started) relayout(); }
  if (!started) return;
  syncFood(a);
  /* woken on another screen while this one shows it asleep */
  if (pet.asleep) { if (a.asleep) sleepAck = true; else if (sleepAck && !(cfg.focusNap && tRun())) { wakeUp(false); interrupt(); } }
}
function mood() {
  if (pet.asleep || (cfg.focusNap && tRun())) return 'sleepy';
  const a = ag(); return a && MOODS[a.mood] ? a.mood : 'content';
}
/* what the Pet page shows: re-render it when any of this changes */
function pageSig() {
  const a = ag() || {};
  return [seen, tab, pet.mood, pet.asleep, laser.on, cfg.show, cfg.follow, cfg.climb, cfg.focusNap, cfg.music, cfg.sound, cfg.size, cfg.activity,
    a.coins, a.level, !!round, laserBlock(), JSON.stringify(a.laser || null), wearing(), owned().join(','), JSON.stringify(myPlaces()), !!a.bowl, a.debug, unl('best_friends'), a.streak && a.streak.days].join('|');
}
function needs() {
  sync();
  if (laser.on && now() > laser.until) { laser.on = false; laserEl.classList.remove('on'); }
  if (cfg.show && seen) {
    const m = mood();
    if (m !== pet.mood) {
      const was = pet.mood; pet.mood = m;
      if (was === 'hungry' || pet.sticky === 'hungry' && m !== 'hungry') hush();
      if (m === 'angry') emote('anger');
      if (m === 'hungry') pet.begSince = now();
      /* a short reaction (purr, high five, a coin) finishes first; sleepy/angry/hungry still win */
      const keep = pet.cur && pet.cur.keep && (m === 'happy' || m === 'content' || m === 'playful');
      if (!(pet.cur && pet.cur.lock) && !keep) interrupt();
    }
    if (!greeted && started) { greeted = true; if (unl('greet') && !pet.asleep && pet.mood !== 'angry') greet(); }
    /* reactions to the dashboard itself */
    if (watch.sessions !== null && DP.TM.sessions > watch.sessions) { wakeUp(); interrupt(); pet.steps.push({ type: 'pose', pose: 'stand', flags: 'puff', expr: 'wide', dur: .8, on: () => emote('!') }); }
    if (watch.conn === 'live' && S.conn === 'off' && !pet.asleep) { interrupt(); pet.steps.push(sit(3, { expr: 'wide', on: () => say('Where did the laptop go?', { dur: 2.6 }) })); }
    watch.sessions = DP.TM.sessions; watch.conn = S.conn;
    const w = wearing();
    document.querySelectorAll('.cat[data-portrait]').forEach(n => {
      const c2 = `cat ${pet.asleep || pet.mood === 'sad' ? 'pose-loaf' : 'pose-sit'} x-${pet.asleep ? 'sleep' : EXPR[pet.mood]} mood-${pet.mood} ${pet.mood === 'angry' ? 'away' : ''} ${pet.asleep ? 'breathe' : ''}${w ? ' wear-' + w : ''}`;
      if (n.getAttribute('class') !== c2) n.setAttribute('class', c2);
    });
  }
  const ps = pageSig(); if (ps !== lastPS) { lastPS = ps; if (S.page === 'pet') DP.changed(); }
}

/* ---------- frame loop ---------- */
let last = 0;
function frame(t) {
  requestAnimationFrame(frame);
  const dt = Math.min(.05, (t - last) / 1000 || 0); last = t;
  if (!cfg.show || !started || !seen || document.hidden) return;
  step(dt);
  for (const it of items.treats) if (!it.rest) { it.vy += 900 * dt; it.y += it.vy * dt; const p = platUnder(it.x, it.y - 20); if (it.y >= p.y) { it.y = p.y; it.rest = true; it.plat = p; if (!pet.held && !(pet.cur && pet.cur.lock) && pet.mood !== 'angry') { interrupt(); emote('!'); } } place(it); }
  if (toy && toy.vx) {   /* a batted toy rolls, slows down and bounces off the ledge's ends */
    const p = toy.plat; toy.x += toy.vx * dt; toy.vx *= Math.max(0, 1 - 2.2 * dt);
    if (toy.x < p.x1) { toy.x = p.x1; toy.vx = Math.abs(toy.vx) * .5; } if (toy.x > p.x2) { toy.x = p.x2; toy.vx = -Math.abs(toy.vx) * .5; }
    if (toy.kind === 'yarn') toy.angle += toy.vx * dt / (11 * u) * 57.3;
    if (Math.abs(toy.vx) < 6) toy.vx = 0;
    placeToy();
  }
  if (round) { if (now() >= round.endsAt) endRound(); else drawBar(); }
  if (laser.on) laserEl.style.transform = `translate(${ptr.x}px, ${ptr.y}px)`;
  const c = pet.cur, vert = pet.held || (c && c.type === 'climb');
  el.style.transform = `translate(${pet.x.toFixed(1)}px, ${(pet.y - pet.lift).toFixed(1)}px)`;
  el.style.setProperty('--dir', pet.dir); catEl.style.setProperty('--tilt', (vert ? 0 : pet.tilt).toFixed(1) + 'deg');
  if (bubbleEl.classList.contains('on')) {
    const half = bubbleEl.offsetWidth / 2 + 8, shift = clamp(pet.x, half, W - half) - pet.x, low = pet.y - ch - bubbleEl.offsetHeight - 10 < 0;
    bubbleEl.style.left = (low ? (pet.x > W / 2 ? -1 : 1) * (cw * .5 + half) : shift) + 'px'; bubbleEl.style.bottom = (low ? ch * .35 : ch + 6) + 'px';
  }
  /* eyes follow the pointer */
  let ex = 0, ey = 0;
  if (ptr.inside && !pet.asleep) { const hx = pet.x + pet.dir * 20 * u, hy = pet.y - 60 * u, dx = ptr.x - hx, dy = ptr.y - hy, d = Math.hypot(dx, dy) || 1; ex = dx / d * 2 * pet.dir; ey = dy / d * 1.6; }
  catEl.style.setProperty('--ex', ex.toFixed(2) + 'px'); catEl.style.setProperty('--ey', ey.toFixed(2) + 'px');
}

/* ---------- Pet page ---------- */
const gb = (label, ic, act, extra = '') => `<button class="glass gbtn lensed" data-act="${act}" ${extra}><span style="display:inline-flex;align-items:center;gap:7px">${icon(ic)}${label}</span></button>`;
const tog = (key, label, sub) => `<button class="set" data-act="petSet" data-v="${key}" aria-pressed="${!!cfg[key]}"><span>${label}${sub ? `<small>${sub}</small>` : ''}</span><i class="sw"></i></button>`;
const segm = (act, cur, items2, cls = '') => `<div class="glass seg ${cls}">${items2.map(([v, l]) => `<button data-act="${act}" data-v="${v}" aria-pressed="${v === cur}">${l}</button>`).join('')}</div>`;
const PAGE_NAMES = () => Object.fromEntries((DP.PAGES || []).map(p => [p[0], p[1]]));
function tileArt(kind, id) {
  if (kind === 'food') return `<div class="art food">${ART.bowl(1, id)}</div>`;
  if (kind === 'accessories') return `<div class="art acc">${ART.cat(`pose-sit x-happy wear-${id}`)}</div>`;
  const [w, h] = PROP[id] || [40, 40], s = Math.min(1, 86 / w, 62 / h);
  return `<div class="art prop" style="--pw:${w * s}px;--ph:${h * s}px">${propSvg(id, false)}${id === 'bed' || id === 'box' ? propSvg(id, true) : ''}</div>`;
}
function laserCell() {
  if (round) return gb('Stop laser', 'laser', 'petLaserStop', 'aria-pressed="true"');
  const why = laserBlock();
  return why ? `<div class="glass gbtn lzwhy" role="note" title="Laser chase can't start">${icon('laser')}<span>${esc(why)}</span></div>` : gb('Laser chase', 'laser', 'petLaser');
}
const price = n => n ? `<span class="price">${coinSvg()}${n}</span>` : '<span class="price free">Free</span>';
function tile(kind, it) {
  const a = ag() || {}, c = coins() ?? 0, have = owns(it.id), short = Math.max(0, (it.price || 0) - c);
  const need = short ? `<button class="tb" disabled>Need ${short} more</button>` : '';
  let btn = '', sub = price(it.price);
  if (kind === 'food') {
    btn = a.bowl ? '<button class="tb" disabled>Bowl is out</button>' : short ? need : `<button class="tb" data-act="petFeedFood" data-v="${it.id}">Feed</button>`;
  } else if (!have) {
    btn = short ? need : `<button class="tb" data-act="petBuy" data-v="${it.id}">Buy</button>`;
  } else if (kind === 'toys') {
    sub = '<span class="price owned">Owned</span>'; btn = `<button class="tb" data-act="petToy" data-v="${it.id}">Play</button>`;
  } else if (kind === 'furniture') {
    const pl = placeOf(it.id); sub = pl ? `<span class="price owned">On ${esc(PAGE_NAMES()[pl.page] || pl.page)}</span>` : '<span class="price owned">Owned</span>';
    btn = pl ? `<span class="tbs"><button class="tb" data-act="petPlace" data-v="${it.id}">Move</button><button class="tb ghost" data-act="petUnplace" data-v="${it.id}">Put away</button></span>`
      : `<button class="tb" data-act="petPlace" data-v="${it.id}">Place</button>`;
  } else if (kind === 'accessories') {
    const on = wearing() === it.id; sub = '<span class="price owned">Owned</span>';
    btn = `<button class="tb ${on ? 'on' : ''}" data-act="petWear" data-v="${it.id}" aria-pressed="${on}">${on ? 'Wearing' : 'Wear'}</button>`;
  }
  return `<div class="tile">${tileArt(kind, it.id)}<div class="tn">${esc(it.name)}</div>${sub}${btn}</div>`;
}
function shopCard(kind, label, st2) {
  const list = catalog()[kind] || [];
  const hint = { food: 'Kibble is always free. Tuna and chicken are more fun and build more bond.', toys: 'It plays with them on its own when it feels playful.',
    furniture: 'Place each one on top of a widget. The cat uses it on that page.', accessories: 'One at a time, in every pose.' }[kind];
  return `<div class="glass card shopc" style="${st2}"><div class="row"><span class="lab">${label}</span><span class="sp"></span><span class="mu" style="font-size:11.5px">${hint}</span></div>
    <div class="tiles">${list.map(it => tile(kind, it)).join('') || '<div class="mu">Nothing here yet.</div>'}</div></div>`;
}
function page(big) {
  if (!seen) return `<div class="g" style="grid-template-columns:1fr"><div class="glass card">${DP.note('pet', 'Your cat lives on the laptop agent. Update the DeskPanel agent on your Mac to meet it.')}</div></div>`;
  const a = ag() || {};
  const need = (l, k) => `<div class="need"><span>${l}</span><div class="bar" data-p="${k}" style="--bc:#fff"><i></i></div><b data-b="${k}"></b></div>`;
  const chips = `<div class="chips">${Object.keys(MOODS).filter(m => m !== 'content').map(m => `<button data-act="petMood" data-v="${m}" aria-pressed="${pet.mood === m}">${MOODS[m]}</button>`).join('')}</div>`;
  const streak = a.streak && a.streak.days ? `<span class="streak">${icon('flame')}<b>${a.streak.days}-day care streak</b></span>` : '';
  const badge = unl('best_friends') ? `<span class="bfbadge">${icon('heart')}Best friends</span>` : '';
  const portrait = `<div class="glass card" style="grid-column:1;grid-row:1/4">
      <div class="row" style="gap:8px"><input class="nm" value="${esc(cfg.name)}" maxlength="14" aria-label="Your cat's name" data-pet-name style="${big ? '' : 'font-size:19px'}">${badge}</div>
      <div class="mu" style="font-size:${big ? 14 : 12.5}px"><span data-b="petName"></span> <span data-b="petLine"></span></div>
      <div class="stage"><div class="pedestal">${ART.cat('pose-sit x-neutral').replace('class="cat ', 'data-portrait class="cat ')}</div></div>
      <div class="hearts" data-c="petHearts"></div><div class="row" style="font-size:${big ? 13.5 : 12}px;margin-top:4px;gap:10px;flex-wrap:wrap"><b data-b="petBond"></b>${streak}</div>
      ${a.xp != null ? `<div class="xp"><div class="bar" data-p="petXp" style="--bc:#FF9EBB"><i></i></div><span class="mu" data-b="petXp"></span></div>` : ''}
      ${big ? `<div class="lab" style="margin-top:12px">Today</div><div class="diary" data-c="petDiary"></div>` : ''}</div>`;
  const bal = coins();
  const tabs = `<div class="pettabs" style="grid-column:2/4;grid-row:1">${segm('petTab', tab, [['care', 'Care'], ['shop', 'Shop'], ['quests', 'Quests']], 'pettab')}
      <span class="sp"></span>${bal != null ? `<span class="glass pill coinsum">${coinSvg()}<b>${bal}</b>&nbsp;fish coins</span>` : ''}</div>`;
  let body = '';
  if (tab === 'shop') {
    body = shopCard('food', 'Food', 'grid-column:2;grid-row:2') + shopCard('toys', 'Toys', 'grid-column:3;grid-row:2')
      + shopCard('furniture', 'Furniture', 'grid-column:2;grid-row:3') + shopCard('accessories', 'Accessories', 'grid-column:3;grid-row:3');
  } else if (tab === 'quests') {
    body = `<div class="glass card" style="grid-column:2/4;grid-row:2/4;align-items:center;justify-content:center;text-align:center;gap:10px">
      <div style="font-size:42px;opacity:.9">${icon('check')}</div><div style="font-size:20px;font-weight:700">Daily quests are coming soon</div>
      <div class="mu" style="max-width:420px">Three small things to do with ${esc(cfg.name || 'your cat')} every day, each worth fish coins and bond, with a bonus for finishing all three.</div></div>`;
  } else {
    const needs2 = `<div class="glass card" style="grid-column:2;grid-row:2"><div class="row"><span class="lab">Needs</span><span class="sp"></span><span class="mu" style="font-size:12px">Mood: <b style="color:#fff" data-b="petMood"></b></span></div>
      ${need('Food', 'petFood')}${need('Energy', 'petEnergy')}${need('Fun', 'petFun')}
      ${big ? '<div class="mu" style="font-size:12px;margin-top:10px">Needs follow real time and are kept on your laptop, so every screen shows the same cat.</div>' : ''}</div>`;
    const play = `<div class="glass card" style="grid-column:2;grid-row:3"><div class="lab" style="margin-bottom:8px">Care and play</div><div class="acts">
      ${gb('Feed', 'bowl', 'petFeed')}${gb('Treat', 'fish', 'petTreat')}${laserCell()}${gb('Call over', 'call', 'petCall')}${gb('Nap time', 'moon', 'petNap')}${gb('Pet', 'heart', 'petPet')}</div>
      ${a.laser ? `<div class="mu lzline">${icon('laser')}Laser chase: best ${a.laser.best || 0} · ${Math.min(a.laser.paid_today || 0, a.laser.paid_max || 3)}/${a.laser.paid_max || 3} paid rounds today</div>` : ''}
      ${big ? `<div class="lab" style="margin:14px 0 6px">Try a mood</div>${chips}` : ''}
      ${big ? '<div class="mu" style="font-size:12px;margin-top:auto;padding-top:10px">You can also stroke the cat with the pointer, click it, or drag it by the scruff and drop it somewhere else.</div>' : ''}</div>`;
    const tools = a.debug ? `<div class="glass card tools" style="grid-column:3;grid-row:2"><div class="row"><span class="lab">Test tools</span><span class="sp"></span><span class="mu" style="font-size:11.5px">Mock mode only</span></div>
      <div class="tacts">${[['focus', 'Focus done', 'timer'], ['commit', 'Commit', 'github'], ['print', 'Print finished', 'check'], ['coins', '+50 coins', 'coin'], ['day', '+1 day', 'moon']]
        .map(([op, l, ic]) => `<button class="glass gbtn lensed" data-act="petDbg" data-v="${op}"><span style="display:inline-flex;align-items:center;gap:6px">${icon(ic)}${l}</span></button>`).join('')}</div>
      <div class="row" style="margin-top:8px;gap:8px"><span class="mu" style="font-size:12px">Bond level</span>${segm('petDbgLevel', String(level()), Array.from({ length: 10 }, (_, i) => [String(i + 1), String(i + 1)]), 'lvlseg')}</div></div>` : '';
    const settings = `<div class="glass card" style="grid-column:3;grid-row:${a.debug ? 3 : '2/4'}"><div class="lab">Settings</div><div class="scroll" style="flex:1">
      ${big ? '' : `<div class="set" style="display:block"><div style="margin-bottom:6px">Try a mood</div>${chips}</div>`}
      ${tog('show', 'Show the cat', 'On every page, not just this one')}${tog('follow', 'Follow my pointer', 'When it feels playful')}${tog('climb', 'Climb the widgets', 'Otherwise it only jumps')}
      ${tog('focusNap', 'Nap during focus', 'Sleeps while the focus timer runs')}${tog('music', 'React to music', 'Bobs along when something is playing')}${tog('sound', 'Meow sounds', 'Off by default')}
      <div class="set" style="display:block"><div style="margin-bottom:6px">Size</div>${segm('petSize', cfg.size, [['s', 'Small'], ['m', 'Medium'], ['l', 'Large']])}</div>
      <div class="set" style="display:block"><div style="margin-bottom:6px">Energy level</div>${segm('petAct', cfg.activity, [['calm', 'Calm'], ['normal', 'Normal'], ['zoomy', 'Zoomy']])}</div></div></div>`;
    body = needs2 + play + tools + settings;
  }
  return `<div class="g petpg ${big ? '' : 'compact'} tab-${tab}" style="grid-template-columns:${big ? '1.05fr 1fr 1fr' : '.82fr 1.15fr 1fr'};grid-template-rows:${tab === 'shop' ? 'auto 1fr 1fr' : 'auto auto 1fr'}">${portrait}${tabs}${body}</div>`;
}
const charts = {
  petHearts: () => { const l = level(); return Array.from({ length: 10 }, (_, i) => ART.heart(i < l ? '#FF7A9C' : 'rgba(255,255,255,.25)')).join(''); },
  petDiary: () => { const d = ag()?.diary || []; return (d.length ? d.map(x => [DP.clock(new Date(x.at)), x.text]) : [[DP.clock(new Date()), 'Moved in']]).slice(0, 4).map(([t, x]) => `<div><span>${esc(t)}</span><span>${esc(x)}</span></div>`).join(''); }
};
Object.assign(B, {
  petMood: () => pet.asleep ? 'Asleep' : MOODS[pet.mood], petLine: () => pet.asleep ? 'is asleep' : LINES[pet.mood], petName: () => cfg.name || 'Your cat',
  petBond: () => { const a = ag(), l = level(); return `${(a && a.bond_name) || BOND[l - 1]}, bond level ${l} of 10`; },
  petXp: () => { const a = ag(); if (!a || a.xp == null) return ''; return a.next_xp ? `Level ${level()} · ${a.level_xp}/${a.next_xp} XP` : `Level ${level()} · Best friends`; },
  petFood: () => Math.round(100 - st.hunger) + '%', petEnergy: () => Math.round(st.energy) + '%', petFun: () => Math.round(st.fun) + '%'
});
Object.assign(PB, {
  petFood: () => (100 - st.hunger) / 100, petEnergy: () => st.energy / 100, petFun: () => st.fun / 100,
  petXp: () => { const a = ag(); return !a || a.xp == null ? 0 : a.next_xp ? a.level_xp / a.next_xp : 1; }
});
Object.assign(A, {
  petFeed: () => feed('kibble'), petTreat: treat, petCall: call, petLaser: () => { startRound(); }, petLaserStop: () => { endRound(); },
  petNap: () => { if (!cfg.show) return; ask('pet.nap'); DP.toast(`${B.petName()} is heading for a nap`); },
  petPet: () => { if (cfg.show) stroke(); },
  petMood: v => { if (!MOODS[v]) return; pet.begSince = 0; wakeUp(false); hush(); interrupt(); ask('pet.mood', { mood: v }); },
  petSet: v => {
    if (!(v in CFG_KEYS) || v === 'name' || typeof cfg[v] !== 'boolean') return;
    setCfg(v, !cfg[v]);
    if (v === 'show') { shown = cfg.show; layer.classList.toggle('off', !cfg.show); if (cfg.show) relayout(); }
    if (v === 'sound' && cfg.sound) meow();
    DP.render();
  },
  petSize: v => { if (!['s', 'm', 'l'].includes(v)) return; setCfg('size', v); DP.render(); relayout(); },
  petAct: v => { if (!['calm', 'normal', 'zoomy'].includes(v)) return; setCfg('activity', v); DP.render(); },
  petTab: v => { if (!['care', 'shop', 'quests'].includes(v)) return; tab = v; DP.store.set('pet.tab', v); DP.render(); },
  petShop: () => { tab = 'shop'; DP.store.set('pet.tab', 'shop'); if (S.page === 'pet') DP.render(); else DP.go('pet'); },
  petFeedFood: v => { if (itemOf(v)) feed(v); },
  petBuy: v => { const it = itemOf(v); if (it && it.kind !== 'food') shop('pet.buy', { item: v }).then(r => { if (r) DP.toast(`${it.name} is yours`); }); },
  petWear: v => { if (owns(v)) shop('pet.wear', { item: wearing() === v ? null : v }); },
  petToy: v => { if (!owns(v) || !cfg.show) return; wakeUp(); interrupt(); if (!pet.plat) return; playToy(v); },
  petPlace: v => { if (owns(v) && PROP[v]) startPlacing(v, false); },
  petUnplace: v => { shop('pet.unplace', { surface: SURF, item: v }); },
  petPlaceCancel: () => stopPlacing(),
  petGift: () => { ask('pet.gift.claim').then(r => { pet.carry = false; hush(); if (r) emote('heart', 3); }); },
  petDbg: v => { const n = v === 'coins' ? 50 : undefined; shop('pet.debug', n ? { op: v, n } : { op: v }); },
  petDbgLevel: v => { const n = parseInt(v, 10); if (n >= 1 && n <= 10) shop('pet.debug', { op: 'level', n }); }
});

/* ---------- start ---------- */
function init(o = {}) {
  desk = !!o.desk; scr = document.getElementById('screen'); view = scr.querySelector('#view');
  layer = document.createElement('div'); layer.className = 'pet-layer off';
  layer.innerHTML = `<div class="pet-laser"></div><div class="pet"><div class="shadow"></div><div class="flip">${ART.cat('pose-sit x-neutral')}</div><div class="hit" role="button" tabindex="0" aria-label="Your cat. Click to pet, drag to pick up."></div><div class="fx"></div><div class="glass bubble" role="status"></div></div>`;
  scr.appendChild(layer);
  toastsEl = document.createElement('div'); toastsEl.className = 'cointoasts'; toastsEl.setAttribute('aria-live', 'polite'); scr.appendChild(toastsEl);
  hintEl = document.createElement('div'); hintEl.className = 'glass placehint'; hintEl.setAttribute('role', 'status'); scr.appendChild(hintEl);
  /* during a laser round the pointer only moves the dot: this layer swallows clicks and scrolling */
  catchEl = document.createElement('div'); catchEl.className = 'laser-catch'; scr.appendChild(catchEl);
  barEl = document.createElement('div'); barEl.className = 'glass laserbar'; barEl.setAttribute('role', 'status'); barEl.setAttribute('aria-live', 'off'); scr.appendChild(barEl);
  resEl = document.createElement('div'); resEl.className = 'glass laserres'; resEl.setAttribute('role', 'status'); scr.appendChild(resEl);
  resEl.addEventListener('click', hideResult);
  for (const t of ['click', 'dblclick', 'contextmenu']) catchEl.addEventListener(t, e => { e.preventDefault(); e.stopPropagation(); });
  catchEl.addEventListener('pointerdown', e => e.preventDefault());
  catchEl.addEventListener('wheel', e => e.preventDefault(), { passive: false });
  el = layer.querySelector('.pet'); catEl = el.querySelector('.cat'); hitEl = el.querySelector('.hit'); bubbleEl = el.querySelector('.bubble'); fxEl = el.querySelector('.fx'); laserEl = layer.querySelector('.pet-laser');

  scr.addEventListener('pointermove', e => { const [x, y] = toLocal(e), t = now(), dt = Math.max(1, t - ptr.t) / 1000; ptr.vx = (x - ptr.x) / dt * .5 + ptr.vx * .5; ptr.vy = (y - ptr.y) / dt * .5 + ptr.vy * .5; ptr.x = x; ptr.y = y; ptr.t = t; ptr.inside = true;
    if (pet.held) { pet.x = clamp(x + 44 * u * pet.dir, cw * .3, W - cw * .3); pet.y = y + 18 * u; if (Math.abs(ptr.vx) > 60) pet.dir = ptr.vx > 0 ? -1 : 1; }
    if (placing) { placing.moved = Math.max(placing.moved, Math.hypot(x - placing.x0, y - placing.y0)); moveGhost(); } });
  scr.addEventListener('pointerleave', () => { ptr.inside = false; });
  let nameT = 0;
  scr.addEventListener('input', e => {
    if (!e.target.matches('[data-pet-name]')) return;
    const v = e.target.value.trim().slice(0, 14); cfg.name = v; pendingCfg.name = { v, t: Date.now() + 600 }; DP.refresh();
    clearTimeout(nameT); nameT = setTimeout(() => { if (v) setCfg('name', v); }, 600);
  });
  /* placing furniture: a click on the top half of a card puts it there; the sidebar still works
     (to place it on another page); anything else cancels */
  scr.addEventListener('click', e => {
    if (!placing || placing.drag) return;
    if (e.target.closest('#nav') || e.target.closest('.placehint')) return;
    e.preventDefault(); e.stopPropagation();
    if (!dropAt(e)) { if (e.target.closest('#view .glass.card')) DP.toast('Click nearer the top of the widget'); else stopPlacing(); }
  }, true);
  addEventListener('keydown', e => { if (e.key === 'Escape' && placing) stopPlacing(); if (e.key === 'Escape' && round) endRound(); });
  /* drag a placed item to move it; dropping it off any widget puts it away */
  layer.addEventListener('pointerdown', e => {
    const n = e.target.closest('.pet-prop.placed'); if (!n || placing) return;
    e.preventDefault(); const [x, y] = toLocal(e); ptr.x = x; ptr.y = y;
    startPlacing(n.dataset.item, true);
    const upH = ev2 => {
      removeEventListener('pointerup', upH, true);
      if (!placing || !placing.drag) return;
      const it = placing.item, moved = placing.moved;
      const r = dropAt(ev2);
      if (r === 'out') stopPlacing(); else if (!r) { stopPlacing(); if (moved > 12) shop('pet.unplace', { surface: SURF, item: it }); }
    };
    addEventListener('pointerup', upH, true);
  });
  let press = null, rub = 0;
  hitEl.addEventListener('pointerdown', e => { e.preventDefault(); try { hitEl.setPointerCapture(e.pointerId); } catch (_) { /* */ } press = { x: e.clientX, y: e.clientY }; });
  hitEl.addEventListener('pointermove', e => {
    if (press) { if (!pet.held && Math.hypot(e.clientX - press.x, e.clientY - press.y) > 7) pickUp(); return; }
    rub += Math.abs(e.movementX) + Math.abs(e.movementY); if (rub > 190) { rub = 0; stroke(); }
  });
  const up = () => { if (!press) return; press = null; if (pet.held) drop(); else stroke(); };
  hitEl.addEventListener('pointerup', up); hitEl.addEventListener('pointercancel', up);
  hitEl.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); e.stopPropagation(); stroke(); } });

  let pend = 0; const later = () => { clearTimeout(pend); pend = setTimeout(relayout, 60); };
  new MutationObserver(later).observe(view, { childList: true });
  view.addEventListener('scroll', later, { passive: true });
  if (window.ResizeObserver) new ResizeObserver(later).observe(scr);
  setTimeout(() => {
    scan(); const start = plats.filter(p => !p.floor && !p.bar && !p.post && !p.perch), p = start.length ? start[Math.min(start.length - 1, desk ? 3 : 0)] : floorP;
    pet.plat = p; pet.x = (p.x1 + p.x2) / 2; pet.y = p.y; pet.steps = [sit(1.4), { type: 'pose', pose: 'stand', flags: 'stretch', dur: 1.6 }]; started = true;
  }, 350);
  setInterval(needs, 500); requestAnimationFrame(frame);
}
return { init, page, charts, cfg, st, pet, sig: pageSig, _dbg: { plats: () => plats, ptr, items, laser, round: () => round, startRound, endRound, route, interrupt, furn, toy: () => toy, playToy, placing: () => placing } };
})();

/* The Pet page and the sidebar entry. */
DP.page('pet', {
  render: () => PET.page(true),
  sig: () => PET.sig(),
  sub: () => 'Lives on your dashboard'
});
Object.assign(DP.charts, PET.charts);
DP.SB.pet = () => { const p = DP.T.pet; return p && p.status === 'ok' && PET.cfg.show ? (PET.pet.asleep ? 'Asleep' : ({ happy: 'Happy', playful: 'Playful', content: '', hungry: 'Hungry', sleepy: 'Sleepy', sad: 'Sad', angry: 'Angry' }[PET.pet.mood] || '')) : ''; };
