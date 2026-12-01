/* DeskPanel desk page: the desk pet (concept 16 Liquid, screens sample/deskpanel-concept-16-liquid copy.html, pet.js).
   The cat's needs, bond, name, settings, food and diary live on the laptop agent (topic `pet`), so the
   phone and this page show the same cat; this file only draws it and decides what it does on this screen. */
/* ============================================================
   Desk pet, part 1: the drawing.
   One SVG with three bodies (standing, sitting, loafing) that share a head.
   Poses, moods and expressions are switched with classes; see pet.css.
   ============================================================ */
window.PET_ART = (() => {
let n = 0;
const FUR = '#FBF6EE', FUR2 = '#EDE2D2', WH = '#FFFDF9', CREAM = '#F1CFA8', CREAM2 = '#F6DFC3', FLAME = '#E3AE80', TAIL = '#EBC49B', TAN = '#C39A72', PINK = '#EFA3A6', INNER = '#F5CCC6', PAW = '#F4E3CD', LINE = '#8A6F60';

function cat(cls = 'pose-sit x-neutral') {
  const id = 'cat' + (++n);
  const eye = (cx, side) => `
    <g clip-path="url(#${id}${side})">
      <g class="eyeball"><ellipse cx="${cx}" cy="48" rx="5.6" ry="5.4" fill="#A8CDEE"/><ellipse cx="${cx}" cy="48" rx="5.6" ry="5.4" fill="none" stroke="#86AEDA" stroke-width="1.1"/>
        <g class="look"><ellipse class="pupil" cx="${cx}" cy="48" rx="2.3" ry="3.8" fill="#262B36"/><circle cx="${cx - 1.7}" cy="46.2" r="1.15" fill="#fff"/></g>
        <g class="lid ${side === 'L' ? 'll' : 'lr2'}"><path d="M${cx - 9} 30 H${cx + 9} V43.2 Q${cx} 44.6 ${cx - 9} 43.2 Z" fill="${side === 'L' ? FUR : FUR}"/><path d="M${cx - 9} 43.2 Q${cx} 44.6 ${cx + 9} 43.2" fill="none" stroke="#7A685B" stroke-width="1.2"/></g>
      </g>
    </g>
    <ellipse class="eyeball" cx="${cx}" cy="48" rx="5.6" ry="5.4" fill="none" stroke="#B9A592" stroke-width=".45"/>
    <path class="eye-happy" d="M${cx - 5} 49.6 Q${cx} 43.6 ${cx + 5} 49.6" fill="none" stroke="#5E4E44" stroke-width="1.9" stroke-linecap="round"/>
    <path class="eye-sleep" d="M${cx - 5} 47.4 Q${cx} 51 ${cx + 5} 47.4" fill="none" stroke="#5E4E44" stroke-width="1.7" stroke-linecap="round"/>`;
  const leg = (cls2, x, px, py, far) => `<g class="leg ${cls2}" style="--px:${px}px;--py:${py}px"><rect x="${x}" y="${far ? 77 : 80}" width="${far ? 11 : 12}" height="${far ? 25 : 24}" rx="${far ? 5.5 : 6}" fill="${far ? '#E9DDCC' : FUR}"/>${far ? '' : `<ellipse cx="${x + 6.8}" cy="101.6" rx="7.4" ry="3.7" fill="${PAW}"/>`}</g>`;
  return `<svg class="cat ${cls}" viewBox="0 0 140 110" aria-hidden="true">
  <defs><clipPath id="${id}L"><ellipse cx="91" cy="48" rx="5.6" ry="5.4"/></clipPath><clipPath id="${id}R"><ellipse cx="113" cy="48" rx="5.6" ry="5.4"/></clipPath></defs>
  <g class="c-inner"><g class="c-bob">

    <g class="p-stand">
      <g class="tail"><path class="t1" d="M41 75 C 23 75 11 63 14 43" fill="none" stroke="${TAIL}" stroke-width="18" stroke-linecap="round"/><circle cx="13.5" cy="40" r="10.5" fill="${TAIL}"/>
        <path d="M39 72 C 26 71 17 62 18 46" fill="none" stroke="${CREAM2}" stroke-width="8" stroke-linecap="round"/><circle cx="15" cy="38.5" r="5.5" fill="${CREAM2}"/></g>
      ${leg('lr', 51, 56, 80, true)}${leg('lf', 81, 86, 80, true)}
      <ellipse cx="64" cy="72" rx="31" ry="19" fill="${FUR}"/>
      <ellipse cx="62" cy="86" rx="24" ry="7" fill="${FUR2}"/>
      <g fill="${FUR}"><circle cx="40" cy="66" r="9"/><circle cx="36" cy="75" r="8"/><circle cx="50" cy="87.5" r="7"/><circle cx="62" cy="89.5" r="7"/><circle cx="74" cy="88.5" r="7"/><circle cx="52" cy="57" r="7"/><circle cx="66" cy="55" r="7"/></g>
      ${leg('nr', 40, 46, 84)}${leg('nf', 88, 94, 84)}
      <g fill="${FUR}"><circle cx="45" cy="80" r="9.5"/><circle cx="92" cy="80" r="8.5"/></g>
      <g fill="${WH}"><circle cx="88" cy="77" r="11"/><circle cx="93" cy="68" r="10"/><circle cx="85" cy="63" r="8.5"/></g>
    </g>

    <g class="p-sit">
      <g class="tail-s"><path class="t1" d="M89 99 C 110 103 121 90 110 77" fill="none" stroke="${TAIL}" stroke-width="15" stroke-linecap="round"/><path d="M91 97 C 107 100 115 90 108.500 80" fill="none" stroke="${CREAM2}" stroke-width="6.500" stroke-linecap="round"/></g>
      <path d="M45 104 C 37 82 50 57 70 55 C 90 57 103 82 95 104 Z" fill="${FUR}"/>
      <ellipse cx="50" cy="94" rx="10.500" ry="11" fill="#F3EADC"/><ellipse cx="90" cy="94" rx="10.500" ry="11" fill="#F3EADC"/>
      <g fill="${FUR}"><circle cx="44" cy="88" r="6"/><circle cx="96" cy="88" r="6"/></g>
      <rect x="60" y="80" width="9" height="22" rx="4.500" fill="${FUR}"/><ellipse cx="64.500" cy="101.600" rx="6.200" ry="3.600" fill="${PAW}"/>
      <g fill="${WH}"><circle cx="59" cy="67" r="10.500"/><circle cx="81" cy="67" r="10.500"/><circle cx="70" cy="71" r="11.500"/><circle cx="63" cy="79" r="7"/><circle cx="77" cy="79" r="7"/></g>
      <g class="paw-r"><rect x="71" y="80" width="9" height="22" rx="4.500" fill="${FUR}"/><ellipse cx="75.500" cy="101.600" rx="6.200" ry="3.600" fill="${PAW}"/></g>
    </g>

    <g class="p-loaf">
      <g class="body-l"><ellipse cx="66" cy="90" rx="39" ry="15" fill="${FUR}"/>
        <g fill="${FUR}"><circle cx="40" cy="83" r="10"/><circle cx="56" cy="78.500" r="11"/><circle cx="74" cy="79.500" r="10.500"/><circle cx="30" cy="92" r="8"/></g>
        <ellipse cx="62" cy="99" rx="30" ry="5" fill="${FUR2}"/></g>
      <path class="t1" d="M30 93 C 22 107 62 108 88 101.500" fill="none" stroke="${TAIL}" stroke-width="12.500" stroke-linecap="round"/><path d="M32 95 C 30 104 62 104.500 86 100" fill="none" stroke="${CREAM2}" stroke-width="5" stroke-linecap="round"/>
    </g>

    <g class="head-pos"><g class="head">
      <g class="ear el"><path d="M82 35 L85.500 12 Q87 8.500 90 11.500 L102 28 Z" fill="${FLAME}"/><path d="M86 30.500 L88 17 L96.500 28 Z" fill="${INNER}"/><path d="M86 31 l-4.500 -5.500 M88.500 29.500 l-2.500 -6.500" fill="none" stroke="#fff" stroke-width="1.200" stroke-linecap="round" opacity=".9"/></g>
      <g class="ear er"><path d="M122 35 L118.500 12 Q117 8.500 114 11.500 L102 28 Z" fill="${FLAME}"/><path d="M118 30.500 L116 17 L107.500 28 Z" fill="${INNER}"/><path d="M118 31 l4.500 -5.500 M115.500 29.500 l2.500 -6.500" fill="none" stroke="#fff" stroke-width="1.200" stroke-linecap="round" opacity=".9"/></g>
      <ellipse cx="102" cy="46" rx="24" ry="20.500" fill="${FUR}"/><ellipse cx="102" cy="52.500" rx="27.500" ry="14.500" fill="${FUR}"/>
      <path d="M77.500 47 l-8.500 2.500 l7 3.500 l-6.500 4.500 l9 1.500 l-3.500 5 l10.500 -2.500 z" fill="${FUR}"/><path d="M126.500 47 l8.500 2.500 l-7 3.500 l6.500 4.500 l-9 1.500 l3.500 5 l-10.500 -2.500 z" fill="${FUR}"/>
      <g class="face">
        <path d="M93.500 28.500 Q102 24.500 110.500 28.500 Q108.500 38 106 46 Q102 48.500 98 46 Q95.500 38 93.500 28.500 Z" fill="${CREAM}" opacity=".9"/>
        <path d="M99.200 29 Q100 37 100.600 44 M104.800 29 Q104 37 103.400 44" fill="none" stroke="${FUR}" stroke-width="1.300" opacity=".75"/>
        <path d="M98 43.500 Q102 41 106 43.500 L106 51.500 Q102 54.500 98 51.500 Z" fill="${TAN}" opacity=".82"/>
        <ellipse cx="102" cy="58.500" rx="8.800" ry="5.600" fill="${WH}"/>
        ${eye(91, 'L')}${eye(113, 'R')}
        <path d="M99.200 53.300 h5.600 l-2.800 3.300 z" fill="${PINK}" stroke="#DE8C92" stroke-width=".7" stroke-linejoin="round"/>
        <path class="m-grump" d="M102 56.600 v1.700 M97 61.600 Q99.400 58.200 102 58.400 Q104.600 58.200 107 61.600" fill="none" stroke="${LINE}" stroke-width="1.250" stroke-linecap="round" stroke-linejoin="round"/>
        <path class="m-happy" d="M102 56.600 v1.300 M97.400 58.800 Q99.800 61.800 102 58 Q104.200 61.800 106.600 58.800" fill="none" stroke="${LINE}" stroke-width="1.250" stroke-linecap="round" stroke-linejoin="round"/>
        <g class="m-open"><ellipse cx="102" cy="60.400" rx="3.100" ry="3.300" fill="#9A4A58"/><ellipse cx="102" cy="62" rx="1.900" ry="1.300" fill="#E98A96"/><path d="M99.900 57.900 l.9 2 l.9 -2 z M102.300 57.900 l.9 2 l.9 -2 z" fill="#fff"/></g>
        <path d="M92.500 57 L76 53.500 M92.500 59 L75 59 M93 61 L77 65 M111.500 57 L128 53.500 M111.500 59 L129 59 M111 61 L127 65" fill="none" stroke="#D2C5B5" stroke-width=".7" stroke-linecap="round"/>
      </g>
    </g></g>
  </g></g></svg>`;
}

/* small props */
const bowl = fill => `<svg viewBox="0 0 44 22" aria-hidden="true"><ellipse cx="22" cy="7" rx="${15 * fill + 1}" ry="${4.2 * fill + .4}" fill="#B9793F"/><g fill="#D99A58">${fill > .25 ? '<circle cx="15" cy="5.5" r="2.4"/><circle cx="21" cy="4.200" r="2.600"/><circle cx="27.500" cy="5.300" r="2.400"/>' : ''}${fill > .6 ? '<circle cx="18" cy="3" r="2.200"/><circle cx="24.500" cy="2.800" r="2.200"/>' : ''}</g>
  <path d="M3 7 H41 C41 16 35 21 29 21 H15 C9 21 3 16 3 7 Z" fill="rgba(255,255,255,.34)" stroke="rgba(255,255,255,.9)" stroke-width="1.300"/><path d="M7 10 C9 16 13 18.500 16 18.500" fill="none" stroke="#fff" stroke-width="1.400" stroke-linecap="round" opacity=".8"/></svg>`;
const treat = `<svg viewBox="0 0 18 12" aria-hidden="true"><path d="M1 6 C4 1.500 10 1 13 4 L17 1.500 V10.500 L13 8 C10 11 4 10.500 1 6 Z" fill="#F2B56B" stroke="#C98636" stroke-width="1"/><circle cx="5" cy="5" r="1" fill="#7A4B16"/></svg>`;
const heart = c => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 20.500s-8-4.900-8-10.700A4.300 4.300 0 0 1 12 7.600a4.300 4.300 0 0 1 8 2.200c0 5.800-8 10.700-8 10.700z" fill="${c}"/></svg>`;
const anger = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 9c3 0 4-1 4-4M19 9c-3 0-4-1-4-4M5 15c3 0 4 1 4 4M19 15c-3 0-4 1-4 4" fill="none" stroke="#FF5A5F" stroke-width="2.800" stroke-linecap="round"/></svg>`;
const note = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18V5.500l10-2V15" fill="none" stroke="#fff" stroke-width="2.400" stroke-linecap="round" stroke-linejoin="round"/><circle cx="6.500" cy="18" r="3" fill="#fff"/><circle cx="16.500" cy="15.500" r="3" fill="#fff"/></svg>`;
return { cat, bowl, treat, heart, anger, note };
})();

/* ============================================================
   Desk pet, part 2: behaviour.
   The cat lives in a layer above the whole page, so it stays put when pages change.
   It treats the top edge of every glass card as a ledge it can walk along, jump between
   and climb. Its needs (food, energy, fun), bond, name, settings, food bowl, treats and
   diary are kept by the laptop agent (topic `pet`) and drift in real time there; this
   file reads them, decides what the cat does on this screen, and tells the agent what
   happened (pet.event / pet.ate ...). Movement and animation run at the concept's speed.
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

let scr, view, layer, el, catEl, hitEl, bubbleEl, fxEl, laserEl, desk = false, W = 0, H = 0, cw = 100, ch = 79, u = .72, plats = [], floorP = null, started = false;
const pet = { x: 300, y: 300, dir: 1, plat: null, steps: [], cur: null, mood: 'content', held: false, asleep: false, tilt: 0, pets: [], picks: [], wake: 0, begSince: 0, cls: '', sticky: null, lastPlay: 0, zoomAt: 0 };
const ptr = { x: -1, y: -1, t: 0, inside: false, vx: 0, vy: 0 };
const items = { bowl: null, treats: [] };
const laser = { on: false, until: 0 };
const watch = { sessions: null, conn: null };
const gone = new Set();          // bowl/treat ids eaten here, until the agent forgets them
let seen = false, sleepAck = false, shown = null, playAcc = 0, treatAt = null, lastPS = '';
const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ---------- the agent ---------- */
const ag = () => { const p = DP.T.pet; return p && p.status === 'ok' ? p : null; };
const live = () => S.conn === 'live';
function ev(kind, extra = {}) { if (live()) DP.req('pet.event', { kind, ...extra }, { quiet: true }).catch(() => {}); }
function ask(action, params = {}) { return live() ? DP.req(action, params, { quiet: true }).catch(() => null) : Promise.resolve(null); }
function setCfg(k, v) { cfg[k] = v; pendingCfg[k] = { v, t: Date.now() }; return ask('pet.settings', { [CFG_KEYS[k]]: v }); }
setInterval(() => { if (playAcc >= .5) { const n = Math.min(30, Math.round(playAcc * 10) / 10); playAcc = 0; ev('play', { fun: n }); } }, 5000);

/* ---------- helpers ---------- */
const level = () => { const a = ag(); return a && a.level ? clamp(a.level, 1, 10) : clamp(Math.floor(st.bond / 10) + 1, 1, 10); };
const tRun = () => !!DP.TM.endsAt && DP.TM.mode === 'focus';  /* the focus timer is running */
const activity = () => reduced ? 'calm' : cfg.activity;
function toLocal(e) { const b = scr.getBoundingClientRect(), k = b.width / scr.offsetWidth; return [(e.clientX - b.left) / k, (e.clientY - b.top) / k]; }
const speed = run => (run ? 2.1 : .55) * cw * (pet.mood === 'sad' && !run ? .55 : 1) * (activity() === 'zoomy' ? 1.15 : activity() === 'calm' ? .85 : 1);

function setLook(pose, expr, flags = '') {
  const c = `cat pose-${pose} x-${expr || EXPR[pet.mood]} mood-${pet.mood} ${flags}`;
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
  }, i * 180);
}

/* ---------- ledges: the top edge of every card ---------- */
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
    out.push({ x1: x1 + inset, x2: x2 - inset, y, left: x1, right: x2, bottom: bot, warm: !!n.querySelector('[data-c="cpugpu"],[data-b="cpuTemp"]'), bar: n.classList.contains('tabs') });
  });
  floorP = { x1: cw * .4, x2: W - cw * .4, y: H - 3, left: 0, right: W, bottom: H, floor: true };
  out.push(floorP); plats = out;
}
const same = (p, x, y) => Math.abs(p.y - y) < 3 && x >= p.x1 - 14 && x <= p.x2 + 14;
function platUnder(x, y) {
  let best = null;
  for (const p of plats) if (x >= p.x1 - 10 && x <= p.x2 + 10 && p.y >= y - ch * .3 && (!best || p.y < best.y)) best = p;
  if (best) return best;
  let d = 1e9; for (const p of plats) { if (p.y < y - ch * .3) continue; const dx = x < p.x1 ? p.x1 - x : x > p.x2 ? x - p.x2 : 0; if (dx < d) { d = dx; best = p; } }
  return best || floorP;
}
let sig = '';
function relayout() {
  scan(); const s2 = plats.map(p => `${Math.round(p.x1)},${Math.round(p.x2)},${Math.round(p.y)}`).join('|') + cw;
  /* same layout (scrolling, re-renders): keep going, even mid-jump or mid-climb, off any ledge */
  if (s2 === sig) { const q = pet.plat ? plats.find(p => same(p, pet.x, pet.y)) : null; if (!pet.plat || q) { remap(q || null); return; } }
  sig = s2;
  [items.bowl, ...items.treats].forEach(it => { if (it && it.rest) { const p = platUnder(it.x, it.y - 4); it.y = p.y; it.x = clamp(it.x, p.x1, p.x2); it.plat = p; place(it); } });
  if (pet.held || !started) return;
  const c = pet.cur;
  if (c && (c.type === 'jump' || c.type === 'climb' || c.type === 'fall')) { pet.steps = []; if (c.type !== 'fall') { pet.cur = null; pet.plat = null; pet.steps = [{ type: 'fall' }]; } return; }
  const p = plats.find(q => same(q, pet.x, pet.y));
  pet.steps = []; pet.cur = null;
  if (p) { pet.plat = p; pet.x = clamp(pet.x, p.x1, p.x2); pet.y = p.y; }
  else { pet.plat = null; pet.asleep = false; pet.steps = [{ type: 'fall', startled: true }]; }
}
/* same layout, new objects: keep going, but point queued steps at the fresh ledges */
function remap(q) {
  pet.plat = q; const fix = c => { if (c && c.plat) c.plat = plats.find(p => Math.abs(p.y - c.plat.y) < 3 && Math.abs(p.x1 - c.plat.x1) < 3) || c.plat; };
  fix(pet.cur); pet.steps.forEach(fix); [items.bowl, ...items.treats].forEach(it => { if (it && it.plat) it.plat = plats.find(p => Math.abs(p.y - it.plat.y) < 3 && Math.abs(p.x1 - it.plat.x1) < 3) || it.plat; });
}

/* ---------- getting from one ledge to another ---------- */
function route(tp, tx, run) {
  const sp = pet.plat || floorP, m = 4, steps = [];
  tx = clamp(tx, tp.x1 + m, tp.x2 - m);
  if (sp === tp) return [{ type: 'walk', x: tx, run }];
  const ox = clamp(tx, sp.x1 + m, sp.x2 - m), lx = clamp(ox, tp.x1 + m, tp.x2 - m), up = sp.y - tp.y, far = Math.hypot(lx - ox, up);
  steps.push({ type: 'walk', x: ox, run });
  if (far > cw * 1.1) steps.push({ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .32, face: Math.sign(lx - ox) || pet.dir });
  if (cfg.climb && !tp.floor && !tp.bar && up > ch * 1.3 && tp.bottom - tp.y > ch * 1.2 && R() < .65) {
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
  const list = plats.filter(p => p !== pet.plat && (!p.floor || desk || R() < .25));
  if (!list.length) return pet.plat || floorP;
  if (far) return list.reduce((a, p) => Math.abs((p.x1 + p.x2) / 2 - ptr.x) + Math.abs(p.y - ptr.y) > Math.abs((a.x1 + a.x2) / 2 - ptr.x) + Math.abs(a.y - ptr.y) ? p : a);
  return pick(list);
}

/* ---------- things it does ---------- */
const sit = (dur, extra = {}) => ({ type: 'pose', pose: 'sit', dur, ...extra });
function idle() {
  const r = R(), music = cfg.music && DP.media()?.playing && live();
  if (music && r < .3) return pet.steps.push(sit(rand(3, 5), { flags: 'bop', on: () => emote('note', 2) }));
  if (r < .34) return pet.steps.push(sit(rand(2.5, 5)));
  if (r < .5) return pet.steps.push(sit(rand(2.5, 4), { flags: 'groom', expr: 'happy' }));
  if (r < .6) return pet.steps.push({ type: 'pose', pose: 'stand', flags: 'stretch', dur: 1.6 });
  if (r < .7 && pet.mood === 'happy') return pet.steps.push({ type: 'pose', pose: 'stand', flags: 'knead', expr: 'happy', dur: 3, on: () => emote('heart', 2) });
  const tp = choosePlat(); go(tp, rand(tp.x1, tp.x2)); pet.steps.push(sit(rand(1.5, 3.5)));
}
function zoomies() {
  const n = activity() === 'zoomy' ? 6 : activity() === 'calm' ? 2 : 4;
  for (let i = 0; i < n; i++) pet.steps.push({ type: 'fn', fn: () => { const p = R() < .6 ? choosePlat() : pet.plat || floorP; pet.steps.unshift(...route(p, R() < .5 ? p.x1 : p.x2, true)); } });
  pet.steps.push({ type: 'pose', pose: 'stand', expr: 'wide', dur: .5 }, { type: 'fn', fn: () => { ev('play', { fun: pet.mood === 'playful' ? 26 : 8 }); pet.lastPlay = now(); } });
}
function nap() {
  const warm = plats.find(p => p.warm), tp = warm && R() < .7 ? warm : choosePlat();
  go(tp, rand(tp.x1, tp.x2));
  pet.steps.push({ type: 'pose', pose: 'stand', flags: 'knead', dur: 1.6 }, {
    type: 'pose', pose: 'loaf', expr: 'sleep', flags: 'breathe', dur: 1e9, lock: true,
    on: () => { pet.asleep = true; pet.wake = 0; sleepAck = false; hush(); if (!ag()?.asleep) ev('sleep', { warm: !!tp.warm }); },
    tick: (dt, c) => { c.z = (c.z || 0) + dt; if (c.z > 1.7) { c.z = 0; emote('z'); } },
    until: () => st.energy >= 94 && !(cfg.focusNap && tRun()),
    cleanup: () => { if (pet.asleep) { pet.asleep = false; ev('wake'); } }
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
function chase(sec, isLaser) { pet.steps.push({ type: 'chase', until: now() + sec * 1000, laser: !!isLaser }); }

function think() {
  if (laser.on && pet.mood !== 'angry') return chase(4, true);
  if (items.treats.some(t => t.rest) || (items.bowl && items.bowl.rest)) return fetchFood();
  switch (pet.mood) {
    case 'angry': return sulk();
    case 'hungry': return beg();
    case 'sleepy': return nap();
    case 'sad': return mope();
    case 'playful':
      if (cfg.follow && ptr.inside && now() - ptr.t < 6000 && R() < .75) { pet.steps.push({ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .6 }); return chase(rand(9, 15)); }
      if (activity() !== 'calm' || R() < .4) return zoomies();
      return idle();
    case 'happy': if (R() < .35) { pet.steps.push(sit(2.2, { expr: 'happy', on: () => emote('heart', 2) })); return; } return idle();
    default: if (now() > pet.zoomAt && activity() === 'zoomy') { pet.zoomAt = now() + 30000; return zoomies(); } return idle();
  }
}

/* ---------- food, treats, laser ----------
   The agent owns the bowl and the treats (by id), so every screen shows the same food.
   Feed / Treat ask the agent; sync() places what the agent says is out and removes what it
   says is gone; the screen whose cat finishes eating reports it with pet.ate. */
function place(it) { it.el.style.transform = `translate(${it.x}px, ${it.y}px)`; }
function feed() {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  if (items.bowl) return;
  ask('pet.feed');
}
function treat() {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  treatAt = { x: ptr.x, y: ptr.y, inside: ptr.inside, t: now() };
  ask('pet.treat');
}
function placeBowl(id) {
  const p = pet.plat && !pet.plat.bar ? pet.plat : floorP, d = pet.x < (p.x1 + p.x2) / 2 ? 1 : -1;
  const x = clamp(pet.plat === p ? pet.x + d * cw * 1.1 : (p.x1 + p.x2) / 2, p.x1 + 20, p.x2 - 20), n = document.createElement('div');
  n.className = 'pet-item pet-bowl'; n.innerHTML = ART.bowl(1); layer.insertBefore(n, el);
  items.bowl = { id, el: n, x, y: p.y, plat: p, fill: 1, rest: true }; place(items.bowl);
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
  if (b && !items.bowl && cfg.show) placeBowl(b.id);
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
    tick: (dt, c) => { if (!t && items.bowl) { const f = Math.max(0, 1 - c.t / 4); if (Math.abs(f - items.bowl.fill) > .2 || f === 0) { items.bowl.fill = f; items.bowl.el.innerHTML = ART.bowl(f); } } },
    end: () => {
      if (t) { if (items.treats.includes(t)) { removeTreat(t); gone.add(t.id); ask('pet.ate', { treat: t.id }); emote('heart'); } }
      else if (items.bowl) { const bw = items.bowl; items.bowl = null; gone.add(bw.id); setTimeout(() => bw.el.remove(), 900); ask('pet.ate', { bowl: bw.id }); pet.begSince = 0; emote('heart', 3); }
    }
  });
  if (!t) pet.steps.push(sit(3, { flags: 'groom', expr: 'happy' }));
}
function toggleLaser() {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  laser.on = !laser.on; laser.until = now() + 22000; laserEl.classList.toggle('on', laser.on);
  if (laser.on) { if (pet.mood === 'angry') say('Not in the mood.', { dur: 2 }); else { wakeUp(); interrupt(); ev('laser'); } } else interrupt();
}
function call() {
  if (!cfg.show) return DP.toast('Turn the cat on first');
  ev('touch');
  if (pet.asleep) return emote('z');
  if (pet.mood === 'angry' || (st.bond < 30 && R() < .5)) { interrupt(); pet.steps.push(sit(2.5, { flags: pet.mood === 'angry' ? 'away' : '', on: () => say(pet.mood === 'angry' ? 'Hmph.' : '…no.', { dur: 2 }) })); return; }
  const tx = ptr.inside ? ptr.x : W / 2, tp = ptr.inside ? platUnder(ptr.x, ptr.y) : floorP;
  interrupt(); go(tp, tx, true); pet.steps.push(sit(3.5, { expr: 'wide', on: () => say('Mrrp?', { dur: 2 }) }));
}
/* tell = false when the agent already knows (woken event, or woken on another screen) */
function wakeUp(tell = true) { if (pet.asleep) { pet.asleep = false; if (tell) ev('wake'); if (pet.cur && pet.cur.until) pet.cur = null; } }
/* drop whatever it was doing; anything mid-air finishes its arc first */
function interrupt() {
  if (pet.held) return; const c = pet.cur;
  if (c && (c.type === 'jump' || c.type === 'climb' || c.type === 'fall')) {
    /* mid-air finishes its arc; mid-climb also finishes getting on top, or it'd hang off the card's side and fall */
    const hanging = c.type === 'climb' || (c.type === 'jump' && c.grab), top = hanging ? pet.steps.findIndex(s => s.type === 'jump' && s.plat) : -1;
    pet.steps = top < 0 ? [] : pet.steps.slice(0, top + 1); return;
  }
  pet.steps = []; if (c && c.cleanup) c.cleanup(); pet.cur = null;
}

/* ---------- touching the cat ---------- */
function stroke() {
  const t = now(); pet.pets = pet.pets.filter(x => t - x < 9000); pet.pets.push(t);
  if (pet.mood === 'angry') { ev('hiss'); emote('anger'); say('Hss!', { dur: 1.4 }); interrupt(); pet.steps.push({ type: 'pose', pose: 'stand', flags: 'puff', expr: 'open', dur: .9 }); return; }
  if (pet.asleep) { pet.wake++; if (pet.wake < 3) { emote(level() >= 6 ? 'heart' : 'z'); return; } wakeUp(false); ev('woken', { gentle: level() >= 7 }); say('Mrrow?!', { dur: 1.6 }); return; }
  if (pet.pets.length > 9) { ev('overstim'); pet.pets = []; say('Enough.', { dur: 1.6 }); emote('anger'); return; }
  ev('stroke', { first: pet.pets.length === 1 }); emote('heart');
  const c = pet.cur; if (!c || (c.type === 'pose' && !c.lock) || c.type === 'walk' && !c.run) { interrupt(); pet.steps.push(sit(2.2, { expr: 'happy', on: () => say('Purr…', { dur: 1.6 }) })); }
}
function pickUp() {
  const t = now(); pet.picks = pet.picks.filter(x => t - x < 20000); pet.picks.push(t);
  wakeUp(); interrupt(); pet.held = true; pet.plat = null; hush(); el.classList.add('held', 'inair');
  if (pet.picks.length >= 3) { ev('picked'); pet.picks = []; emote('anger'); } else ev('touch');
  setLook('stand', pet.mood === 'angry' ? 'angry' : 'wide', 'vert held');
}
function drop() { pet.held = false; el.classList.remove('held'); pet.cur = null; pet.steps = [{ type: 'fall', vx: clamp(ptr.vx, -900, 900), vy: clamp(ptr.vy, -900, 600) }]; }

/* ---------- step runner ---------- */
function begin(c) {
  c.t = 0;
  if (c.type === 'jump') { c.x0 = pet.x; c.y0 = pet.y; const d = Math.hypot(c.x - c.x0, c.y - c.y0); c.T = clamp(.3 + d / (cw * 9), .3, .95); c.h = Math.max(ch * .5, d * .22); if (c.x !== c.x0) pet.dir = Math.sign(c.x - c.x0); pet.plat = null; el.classList.add('inair'); }
  if (c.type === 'fall') { c.vx = c.vx || 0; c.vy = c.vy || 0; pet.plat = null; el.classList.add('inair'); }
  if (c.type === 'climb') pet.dir = c.face;
  if (c.type === 'pose') { if (c.face) pet.dir = c.face; c.on && c.on(); }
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
    case 'jump': {
      const k = Math.min(1, c.t / c.T), e = k, x = c.x0 + (c.x - c.x0) * e, y = c.y0 + (c.y - c.y0) * e - 4 * c.h * e * (1 - e);
      const vy = (c.y - c.y0) - 4 * c.h * (1 - 2 * e), vx = Math.abs(c.x - c.x0) + 1;
      pet.tilt = clamp(Math.atan2(vy, vx) * 57.3, -38, 38); pet.x = x; pet.y = y; setLook('stand', 'wide', 'air');
      if (k >= 1) { pet.tilt = 0; pet.cur = null; if (c.grab) { pet.dir = c.grab; setLook('stand', 'wide', 'vert climb'); } else if (c.plat && plats.includes(c.plat)) land(c.plat); else pet.steps.unshift({ type: 'fall' }); }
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
      if (tp !== p) { pet.steps = [...route(tp, ptr.x, true), { type: 'chase', until: c.until, laser: c.laser }]; pet.cur = null; return; }
      const tx = clamp(ptr.x, p.x1, p.x2), dx = tx - pet.x; playAcc += (c.laser ? 1.5 : .8) * dt; pet.lastPlay = t;
      if (Math.abs(dx) > cw * .2) { pet.dir = Math.sign(dx); pet.x += pet.dir * Math.min(Math.abs(dx), speed(true) * dt); setLook('stand', 'wide', 'run'); return; }
      const above = pet.y - ptr.y; c.cool = (c.cool || 0) - dt;
      if (above > ch * .7 && above < ch * 2.6 && c.cool <= 0 && Math.abs(ptr.x - pet.x) < cw * .5) {
        pet.steps = [{ type: 'pose', pose: 'stand', flags: 'crouch', expr: 'wide', dur: .28 }, { type: 'jump', x: ptr.x, y: ptr.y + ch * .45, pounce: true }, { type: 'chase', until: c.until, laser: c.laser, cool: 1.2 }]; pet.cur = null; return;
      }
      setLook(above > ch * .7 ? 'sit' : 'stand', 'wide', above > ch * .7 ? 'beg' : 'crouch'); return;
    }
  }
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
  if (!started) return;
  syncFood(a);
  /* woken on another screen while this one shows it asleep */
  if (pet.asleep) { if (a.asleep) sleepAck = true; else if (sleepAck && !(cfg.focusNap && tRun())) { wakeUp(false); interrupt(); } }
}
function mood() {
  if (pet.asleep || (cfg.focusNap && tRun())) return 'sleepy';
  const a = ag(); return a && MOODS[a.mood] ? a.mood : 'content';
}
const pageSig = () => [seen, pet.mood, pet.asleep, laser.on, cfg.show, cfg.follow, cfg.climb, cfg.focusNap, cfg.music, cfg.sound, cfg.size, cfg.activity].join('|');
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
      if (!(pet.cur && pet.cur.lock)) interrupt();
    }
    /* reactions to the dashboard itself */
    if (watch.sessions !== null && DP.TM.sessions > watch.sessions) { wakeUp(); interrupt(); pet.steps.push({ type: 'pose', pose: 'stand', flags: 'puff', expr: 'wide', dur: .8, on: () => emote('!') }); }
    if (watch.conn === 'live' && S.conn === 'off' && !pet.asleep) { interrupt(); pet.steps.push(sit(3, { expr: 'wide', on: () => say('Where did the laptop go?', { dur: 2.6 }) })); }
    watch.sessions = DP.TM.sessions; watch.conn = S.conn;
    document.querySelectorAll('.cat[data-portrait]').forEach(n => {
      const c2 = `cat ${pet.asleep || pet.mood === 'sad' ? 'pose-loaf' : 'pose-sit'} x-${pet.asleep ? 'sleep' : EXPR[pet.mood]} mood-${pet.mood} ${pet.mood === 'angry' ? 'away' : ''} ${pet.asleep ? 'breathe' : ''}`;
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
  if (laser.on) laserEl.style.transform = `translate(${ptr.x}px, ${ptr.y}px)`;
  const c = pet.cur, vert = pet.held || (c && c.type === 'climb');
  el.style.transform = `translate(${pet.x.toFixed(1)}px, ${pet.y.toFixed(1)}px)`;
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
const segm = (act, cur, items2) => `<div class="glass seg">${items2.map(([v, l]) => `<button data-act="${act}" data-v="${v}" aria-pressed="${v === cur}">${l}</button>`).join('')}</div>`;
function page(big) {
  if (!seen) return `<div class="g" style="grid-template-columns:1fr"><div class="glass card">${DP.note('pet', 'Your cat lives on the laptop agent. Update the DeskPanel agent on your Mac to meet it.')}</div></div>`;
  const need = (l, k) => `<div class="need"><span>${l}</span><div class="bar" data-p="${k}" style="--bc:#fff"><i></i></div><b data-b="${k}"></b></div>`;
  const chips = `<div class="chips">${Object.keys(MOODS).filter(m => m !== 'content').map(m => `<button data-act="petMood" data-v="${m}" aria-pressed="${pet.mood === m}">${MOODS[m]}</button>`).join('')}</div>`;
  const portrait = `<div class="glass card" style="grid-column:1;grid-row:1/3">
      <input class="nm" value="${esc(cfg.name)}" maxlength="14" aria-label="Your cat's name" data-pet-name style="${big ? '' : 'font-size:19px'}">
      <div class="mu" style="font-size:${big ? 14 : 12.5}px"><span data-b="petName"></span> <span data-b="petLine"></span></div>
      <div class="stage"><div class="pedestal">${ART.cat('pose-sit x-neutral').replace('class="cat ', 'data-portrait class="cat ')}</div></div>
      <div class="hearts" data-c="petHearts"></div><div style="font-size:${big ? 13.5 : 12}px;margin-top:4px"><b data-b="petBond"></b></div>
      ${big ? `<div class="lab" style="margin-top:12px">Today</div><div class="diary" data-c="petDiary"></div>` : ''}</div>`;
  const needs2 = `<div class="glass card" style="grid-column:2"><div class="row"><span class="lab">Needs</span><span class="sp"></span><span class="mu" style="font-size:12px">Mood: <b style="color:#fff" data-b="petMood"></b></span></div>
      ${need('Food', 'petFood')}${need('Energy', 'petEnergy')}${need('Fun', 'petFun')}
      ${big ? '<div class="mu" style="font-size:12px;margin-top:10px">Needs follow real time and are kept on your laptop, so every screen shows the same cat.</div>' : ''}</div>`;
  const play = `<div class="glass card" style="grid-column:2"><div class="lab" style="margin-bottom:8px">Care and play</div><div class="acts">
      ${gb('Feed', 'bowl', 'petFeed')}${gb('Treat', 'fish', 'petTreat')}${gb('Laser', 'laser', 'petLaser', `aria-pressed="${laser.on}"`)}${gb('Call over', 'call', 'petCall')}${gb('Nap time', 'moon', 'petNap')}${gb('Pet', 'heart', 'petPet')}</div>
      ${big ? `<div class="lab" style="margin:14px 0 6px">Try a mood</div>${chips}` : ''}
      ${big ? '<div class="mu" style="font-size:12px;margin-top:auto;padding-top:10px">You can also stroke the cat with the pointer, click it, or drag it by the scruff and drop it somewhere else.</div>' : ''}</div>`;
  const settings = `<div class="glass card" style="grid-column:3;grid-row:1/3"><div class="lab">Settings</div><div class="scroll" style="flex:1">
      ${big ? '' : `<div class="set" style="display:block"><div style="margin-bottom:6px">Try a mood</div>${chips}</div>`}
      ${tog('show', 'Show the cat', 'On every page, not just this one')}${tog('follow', 'Follow my pointer', 'When it feels playful')}${tog('climb', 'Climb the widgets', 'Otherwise it only jumps')}
      ${tog('focusNap', 'Nap during focus', 'Sleeps while the focus timer runs')}${tog('music', 'React to music', 'Bobs along when something is playing')}${tog('sound', 'Meow sounds', 'Off by default')}
      <div class="set" style="display:block"><div style="margin-bottom:6px">Size</div>${segm('petSize', cfg.size, [['s', 'Small'], ['m', 'Medium'], ['l', 'Large']])}</div>
      <div class="set" style="display:block"><div style="margin-bottom:6px">Energy level</div>${segm('petAct', cfg.activity, [['calm', 'Calm'], ['normal', 'Normal'], ['zoomy', 'Zoomy']])}</div></div></div>`;
  return `<div class="g petpg ${big ? '' : 'compact'}" style="grid-template-columns:${big ? '1.05fr 1fr 1fr' : '.82fr 1.15fr 1fr'};grid-template-rows:auto 1fr">${portrait}${needs2}${settings}${play}</div>`;
}
const charts = {
  petHearts: () => { const l = level(); return Array.from({ length: 10 }, (_, i) => ART.heart(i < l ? '#FF7A9C' : 'rgba(255,255,255,.25)')).join(''); },
  petDiary: () => { const d = ag()?.diary || []; return (d.length ? d.map(x => [DP.clock(new Date(x.at)), x.text]) : [[DP.clock(new Date()), 'Moved in']]).slice(0, 4).map(([t, x]) => `<div><span>${esc(t)}</span><span>${esc(x)}</span></div>`).join(''); }
};
Object.assign(B, {
  petMood: () => pet.asleep ? 'Asleep' : MOODS[pet.mood], petLine: () => pet.asleep ? 'is asleep' : LINES[pet.mood], petName: () => cfg.name || 'Your cat',
  petBond: () => { const a = ag(), l = level(); return `${(a && a.bond_name) || BOND[l - 1]}, bond level ${l} of 10`; },
  petFood: () => Math.round(100 - st.hunger) + '%', petEnergy: () => Math.round(st.energy) + '%', petFun: () => Math.round(st.fun) + '%'
});
Object.assign(PB, { petFood: () => (100 - st.hunger) / 100, petEnergy: () => st.energy / 100, petFun: () => st.fun / 100 });
Object.assign(A, {
  petFeed: feed, petTreat: treat, petCall: call, petLaser: () => { toggleLaser(); if (S.page === 'pet') DP.render(); },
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
  petAct: v => { if (!['calm', 'normal', 'zoomy'].includes(v)) return; setCfg('activity', v); DP.render(); }
});

/* ---------- start ---------- */
function init(o = {}) {
  desk = !!o.desk; scr = document.getElementById('screen'); view = scr.querySelector('#view');
  layer = document.createElement('div'); layer.className = 'pet-layer off';
  layer.innerHTML = `<div class="pet-laser"></div><div class="pet"><div class="shadow"></div><div class="flip">${ART.cat('pose-sit x-neutral')}</div><div class="hit" role="button" tabindex="0" aria-label="Your cat. Click to pet, drag to pick up."></div><div class="fx"></div><div class="glass bubble" role="status"></div></div>`;
  scr.appendChild(layer);
  el = layer.querySelector('.pet'); catEl = el.querySelector('.cat'); hitEl = el.querySelector('.hit'); bubbleEl = el.querySelector('.bubble'); fxEl = el.querySelector('.fx'); laserEl = layer.querySelector('.pet-laser');

  scr.addEventListener('pointermove', e => { const [x, y] = toLocal(e), t = now(), dt = Math.max(1, t - ptr.t) / 1000; ptr.vx = (x - ptr.x) / dt * .5 + ptr.vx * .5; ptr.vy = (y - ptr.y) / dt * .5 + ptr.vy * .5; ptr.x = x; ptr.y = y; ptr.t = t; ptr.inside = true;
    if (pet.held) { pet.x = clamp(x + 44 * u * pet.dir, cw * .3, W - cw * .3); pet.y = y + 18 * u; if (Math.abs(ptr.vx) > 60) pet.dir = ptr.vx > 0 ? -1 : 1; } });
  scr.addEventListener('pointerleave', () => { ptr.inside = false; });
  let nameT = 0;
  scr.addEventListener('input', e => {
    if (!e.target.matches('[data-pet-name]')) return;
    const v = e.target.value.trim().slice(0, 14); cfg.name = v; pendingCfg.name = { v, t: Date.now() + 600 }; DP.refresh();
    clearTimeout(nameT); nameT = setTimeout(() => { if (v) setCfg('name', v); }, 600);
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
    scan(); const start = plats.filter(p => !p.floor && !p.bar), p = start.length ? start[Math.min(start.length - 1, desk ? 3 : 0)] : floorP;
    pet.plat = p; pet.x = (p.x1 + p.x2) / 2; pet.y = p.y; pet.steps = [sit(1.4), { type: 'pose', pose: 'stand', flags: 'stretch', dur: 1.6 }]; started = true;
  }, 350);
  setInterval(needs, 500); requestAnimationFrame(frame);
}
return { init, page, charts, cfg, st, pet, _dbg: { plats: () => plats, ptr, items, laser, route, interrupt } };
})();

/* The Pet page and the sidebar entry. */
DP.page('pet', {
  render: () => PET.page(true),
  sig: () => [!!(DP.T.pet && DP.T.pet.status === 'ok'), PET.pet.mood, PET.pet.asleep, PET._dbg.laser.on, ...['show', 'follow', 'climb', 'focusNap', 'music', 'sound', 'size', 'activity'].map(k => PET.cfg[k])].join('|'),
  sub: () => 'Lives on your dashboard'
});
Object.assign(DP.charts, PET.charts);
DP.SB.pet = () => { const p = DP.T.pet; return p && p.status === 'ok' && PET.cfg.show ? (PET.pet.asleep ? 'Asleep' : ({ happy: 'Happy', playful: 'Playful', content: '', hungry: 'Hungry', sleepy: 'Sleepy', sad: 'Sad', angry: 'Angry' }[PET.pet.mood] || '')) : ''; };
