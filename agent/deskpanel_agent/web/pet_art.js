/* ============================================================
   Desk pet, part 1: the drawing.
   One SVG with three bodies (standing, sitting, loafing) that share a head.
   Poses, moods and expressions are switched with classes; see pet.css.
   ============================================================ */
window.PET_ART = (() => {
let n = 0;
const FUR = '#FBF6EE', FUR2 = '#EDE2D2', WH = '#FFFDF9', CREAM = '#F1CFA8', CREAM2 = '#F6DFC3', FLAME = '#E3AE80', TAIL = '#EBC49B', TAN = '#C39A72', PINK = '#EFA3A6', INNER = '#F5CCC6', PAW = '#F4E3CD', LINE = '#8A6F60';

/* Accessories and the gift coin, drawn inside the head group so they follow every pose.
   Shown with svg classes wear-collar / wear-bowtie / wear-hat / carry (pet_art.css). */
const ACC = `<g class="acc acc-collar"><path d="M80.5 61 Q102 75 123.5 61" fill="none" stroke="#D9474F" stroke-width="4.2" stroke-linecap="round"/><path d="M82.5 59.8 Q102 72.6 121.5 59.8" fill="none" stroke="#F07A80" stroke-width="1" stroke-linecap="round" opacity=".8"/><circle cx="102" cy="70.6" r="3" fill="#F2C14E" stroke="#C9921C" stroke-width=".8"/><path d="M100.4 71.4 h3.2" stroke="#9A6B12" stroke-width=".7" stroke-linecap="round"/><circle cx="101" cy="69.6" r=".8" fill="#fff" opacity=".85"/></g>
      <g class="acc acc-bowtie"><path d="M102 69 L91 63.5 Q89 69 91 74.5 Z M102 69 L113 63.5 Q115 69 113 74.5 Z" fill="#2E4A8F"/><path d="M93 65.5 Q92 69 93 72.5 M111 65.5 Q112 69 111 72.5" fill="none" stroke="#5B7BC4" stroke-width="1" stroke-linecap="round" opacity=".8"/><rect x="99.4" y="66.4" width="5.2" height="5.2" rx="1.6" fill="#22386E"/><circle cx="96" cy="67.6" r=".7" fill="#fff" opacity=".7"/><circle cx="108" cy="70.4" r=".7" fill="#fff" opacity=".7"/></g>
      <g class="acc acc-hat"><path d="M88.5 30 Q89 13 102 12 Q115 13 115.5 30 Z" fill="#E86A7A"/><path d="M93.5 29 Q93.5 17 98 14.5 M102 29 V12.5 M110.5 29 Q110.5 17 106 14.5" fill="none" stroke="#C9505F" stroke-width="1" opacity=".7"/><rect x="86.5" y="26.5" width="31" height="6" rx="3" fill="#C9505F"/><path d="M89 29.5 H115" fill="none" stroke="#E86A7A" stroke-width=".8" stroke-dasharray="1.6 1.6" opacity=".9"/><circle cx="102" cy="10.5" r="4.6" fill="#FFF4E6"/><circle cx="100.6" cy="9.2" r="1.4" fill="#fff"/><path d="M92 20 Q94 16 97.5 14.8" fill="none" stroke="#fff" stroke-width="1.2" stroke-linecap="round" opacity=".45"/></g>
      <g class="acc acc-carry"><circle cx="102" cy="61.5" r="4.6" fill="#F5C542" stroke="#C99A1E" stroke-width=".9"/><path d="M99.3 61.5 C100.3 60.2 102 60.1 102.9 61.1 L104.2 60.1 V62.9 L102.9 61.9 C102 62.9 100.3 62.8 99.3 61.5 Z" fill="#C9921C"/><circle cx="100.6" cy="59.9" r=".8" fill="#fff" opacity=".8"/></g>`;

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
      ${ACC}
    </g></g>
  </g></g></svg>`;
}

/* small props */
/* food: kibble (brown pellets), tuna (pink flakes), chicken (golden chunks) */
const FOOD = { kibble: ['#B9793F', '#D99A58'], tuna: ['#E98C99', '#F7BBC3'], chicken: ['#D99A3E', '#F3C66B'] };
const bits = (food, pts) => pts.map(([x, y, r]) => food === 'tuna' ? `<ellipse cx="${x}" cy="${y}" rx="${r * 1.2}" ry="${r * .72}"/>`
  : food === 'chicken' ? `<rect x="${x - r * .95}" y="${y - r * .8}" width="${r * 1.9}" height="${r * 1.6}" rx="${r * .55}"/>` : `<circle cx="${x}" cy="${y}" r="${r}"/>`).join('');
const bowl = (fill, food = 'kibble') => { const [base, bit] = FOOD[food] || FOOD.kibble; return `<svg viewBox="0 0 44 22" aria-hidden="true"><ellipse cx="22" cy="7" rx="${15 * fill + 1}" ry="${4.2 * fill + .4}" fill="${base}"/><g fill="${bit}">${fill > .25 ? bits(food, [[15, 5.5, 2.4], [21, 4.2, 2.6], [27.5, 5.3, 2.4]]) : ''}${fill > .6 ? bits(food, [[18, 3, 2.2], [24.5, 2.8, 2.2]]) : ''}</g>
  <path d="M3 7 H41 C41 16 35 21 29 21 H15 C9 21 3 16 3 7 Z" fill="rgba(255,255,255,.34)" stroke="rgba(255,255,255,.9)" stroke-width="1.300"/><path d="M7 10 C9 16 13 18.500 16 18.500" fill="none" stroke="#fff" stroke-width="1.400" stroke-linecap="round" opacity=".8"/></svg>`; };
const treat = `<svg viewBox="0 0 18 12" aria-hidden="true"><path d="M1 6 C4 1.500 10 1 13 4 L17 1.500 V10.500 L13 8 C10 11 4 10.500 1 6 Z" fill="#F2B56B" stroke="#C98636" stroke-width="1"/><circle cx="5" cy="5" r="1" fill="#7A4B16"/></svg>`;
const heart = c => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 20.500s-8-4.900-8-10.700A4.300 4.300 0 0 1 12 7.600a4.300 4.300 0 0 1 8 2.200c0 5.800-8 10.700-8 10.700z" fill="${c}"/></svg>`;
const anger = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 9c3 0 4-1 4-4M19 9c-3 0-4-1-4-4M5 15c3 0 4 1 4 4M19 15c-3 0-4 1-4 4" fill="none" stroke="#FF5A5F" stroke-width="2.800" stroke-linecap="round"/></svg>`;
const note = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18V5.500l10-2V15" fill="none" stroke="#fff" stroke-width="2.400" stroke-linecap="round" stroke-linejoin="round"/><circle cx="6.500" cy="18" r="3" fill="#fff"/><circle cx="16.500" cy="15.500" r="3" fill="#fff"/></svg>`;
/* ---------- game props. Each is anchored with its bottom edge on the ledge. ---------- */
const COIN = `<circle cx="9" cy="9" r="8" fill="#F5C542" stroke="#C99A1E" stroke-width="1.2"/><circle cx="9" cy="9" r="5.6" fill="none" stroke="#FFE08A" stroke-width=".8"/><path d="M4.6 9 C6.2 6.9 9.2 6.7 10.9 8.4 L13.2 6.8 V11.2 L10.9 9.6 C9.2 11.3 6.2 11.1 4.6 9 Z" fill="#C9921C"/><circle cx="6.6" cy="8.6" r=".6" fill="#FFF4D0"/><path d="M4.2 5.6 A6 6 0 0 1 7.6 3.3" fill="none" stroke="#fff" stroke-width="1.1" stroke-linecap="round" opacity=".7"/>`;
const coin = () => `<svg viewBox="0 0 18 18" aria-hidden="true">${COIN}</svg>`;
/* the top-bar pill icon: same coin on a 24 grid (reads well at 16px) */
const coinIcon = `<svg class="coin-ic" viewBox="0 0 24 24" aria-hidden="true"><g transform="translate(1.5 1.5) scale(1.1667)">${COIN}</g></svg>`;
/* angle in radians: the strands turn as the ball rolls */
const yarn = (angle = 0) => `<svg viewBox="0 0 22 22" aria-hidden="true"><path d="M5 18.5 C2 19.5 1.5 21.5 4.5 21.6" fill="none" stroke="#E0738E" stroke-width="1.2" stroke-linecap="round"/><circle cx="11" cy="11" r="9.6" fill="#F08DAA"/><g transform="rotate(${(angle * 57.29578).toFixed(1)} 11 11)" fill="none" stroke="#D9657F" stroke-width="1.1" stroke-linecap="round"><path d="M3.5 8 Q11 4 18.5 9"/><path d="M2.6 12.5 Q11 7.5 19.2 13.5"/><path d="M4.5 16.8 Q11 11.5 17.2 17.4"/><path d="M8 2.2 Q5.5 11 9.5 20.4"/></g><path d="M5.6 6.4 A7.4 7.4 0 0 1 10 3.4" fill="none" stroke="#fff" stroke-width="1.4" stroke-linecap="round" opacity=".55"/></svg>`;
const mouse = () => `<svg viewBox="0 0 26 16" aria-hidden="true"><path d="M20.5 11.5 C24.5 11 25.8 13.6 23.5 15 C22 15.8 20.5 15 19.5 14.2" fill="none" stroke="#E7A3AE" stroke-width="1.2" stroke-linecap="round"/><path d="M3 11.2 C3.5 7 7.5 4.6 12.5 4.8 C17.5 5 21.5 8 21.5 12 C21.5 14.6 19 15.4 13 15.4 C7 15.4 3.2 14.6 3 11.2 Z" fill="#A9ABB6"/><path d="M5 13.8 C9 15 16 15 20.6 13.6" fill="none" stroke="#8D8F9B" stroke-width=".9" opacity=".7"/><circle cx="9.6" cy="5.4" r="3.2" fill="#A9ABB6"/><circle cx="9.6" cy="5.4" r="1.9" fill="#F2B8C0"/><circle cx="2.8" cy="11.2" r="1.3" fill="#EE8E9C"/><circle cx="6.8" cy="9.2" r=".9" fill="#2B2D36"/><path d="M11 6.8 Q14.5 5.6 18 7.4" fill="none" stroke="#fff" stroke-width="1" stroke-linecap="round" opacity=".5"/></svg>`;
/* box: the back layer goes under the cat, the front layer over it */
const box = front => `<svg viewBox="0 0 110 64" aria-hidden="true">${front
  ? '<path d="M6 31 H104 L102 64 H8 Z" fill="#D9A766"/><path d="M6 31 H104 L97 38 H13 Z" fill="#E6BB80"/><path d="M50 38 H60 V64 H50 Z" fill="#EBCB98" opacity=".7"/><path d="M8 40 L9 62" fill="none" stroke="#C08A4E" stroke-width="2" opacity=".5"/><ellipse cx="55" cy="48" rx="9" ry="2.8" fill="#A87439"/><path d="M14 33 H96" fill="none" stroke="#F6D7A6" stroke-width="1.2" stroke-linecap="round" opacity=".8"/>'
  : '<path d="M9 30 L3 9 L31 5 L35 27 Z" fill="#C48E52"/><path d="M101 30 L107 10 L80 5 L75 27 Z" fill="#BD884C"/><path d="M9 22 H101 V34 H9 Z" fill="#9C6A36"/><path d="M12 24 H98" fill="none" stroke="#7E5326" stroke-width="1" opacity=".6"/>'}</svg>`;
const bed = front => `<svg viewBox="0 0 120 38" aria-hidden="true">${front
  ? '<path d="M2 19 C2 31 28 37.5 60 37.5 C92 37.5 118 31 118 19 C113 25 92 28 60 28 C28 28 7 25 2 19 Z" fill="#7FB4E6"/><path d="M10 27 C26 33 94 33 110 27" fill="none" stroke="#fff" stroke-width="1.3" stroke-linecap="round" opacity=".45"/><g fill="#5F93CC" opacity=".55"><circle cx="40" cy="34" r="1.2"/><circle cx="60" cy="35.2" r="1.2"/><circle cx="80" cy="34" r="1.2"/></g>'
  : '<ellipse cx="60" cy="19" rx="58" ry="15" fill="#6A9AD2"/><ellipse cx="60" cy="23" rx="46" ry="9.5" fill="#A9CCF0"/><path d="M26 21 Q60 14 94 21" fill="none" stroke="#fff" stroke-width="1.2" opacity=".35"/>'}</svg>`;
let rope = ''; for (let y = 22; y <= 106; y += 8) rope += `M13 ${y} L27 ${y - 5} `;
const post = () => `<svg viewBox="0 0 40 118" aria-hidden="true"><rect x="2" y="108" width="36" height="10" rx="3" fill="#B98A5E"/><path d="M5 110.5 H35" fill="none" stroke="#fff" stroke-width="1" stroke-linecap="round" opacity=".35"/><rect x="13" y="14" width="14" height="95" fill="#D8B98A"/><rect x="23" y="14" width="4" height="95" fill="#C7A576" opacity=".6"/><path d="${rope}" fill="none" stroke="#BF9B66" stroke-width="1.3"/><rect x="0" y="6" width="40" height="10" rx="4" fill="#8FB8E8"/><path d="M4 8.5 H36" fill="none" stroke="#fff" stroke-width="1.2" stroke-linecap="round" opacity=".5"/><path d="M34 16 V37" fill="none" stroke="#E7A3AE" stroke-width="1"/><circle cx="34" cy="40" r="3.2" fill="#F08DAA"/></svg>`;
const perch = () => `<svg viewBox="0 0 120 84" aria-hidden="true"><rect x="16" y="2" width="88" height="58" rx="6" fill="#fff" opacity=".92"/><rect x="21" y="7" width="78" height="48" rx="3" fill="#BFE3FF"/><circle cx="38" cy="22" r="6" fill="#FFE08A"/><path d="M21 46 Q45 34 66 44 T99 40 V55 H21 Z" fill="#9ED6A0"/><path d="M70 23 C70 19 76 17.5 78.5 20.5 C80.5 18 86 19.5 85.5 23 Z" fill="#fff"/><path d="M60 7 V55 M21 31 H99" fill="none" stroke="#fff" stroke-width="3"/><path d="M27 50 L41 10" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round" opacity=".35"/><path d="M20 76 V84 L32 76 Z M100 76 V84 L88 76 Z" fill="#A9794D"/><rect x="0" y="66" width="120" height="10" rx="4" fill="#C89A68"/><path d="M4 68.5 H116" fill="none" stroke="#fff" stroke-width="1" stroke-linecap="round" opacity=".4"/><rect x="8" y="57" width="104" height="11" rx="5.5" fill="#F08DAA"/><path d="M16 60 H104" fill="none" stroke="#fff" stroke-width="1.2" stroke-linecap="round" opacity=".45"/></svg>`;
/* natural sizes (viewBox px; scale by the cat's u) and where the cat's feet go above the ledge */
const sizes = { bowl: [44, 22], coin: [18, 18], yarn: [22, 22], mouse: [26, 16], box: [110, 64], bed: [120, 38], post: [40, 118], perch: [120, 84] };
const seats = { box: 4, bed: 8, post: 112, perch: 27 };
return { cat, bowl, treat, heart, anger, note, coin, coinIcon, yarn, mouse, box, bed, post, perch, sizes, seats };
})();
