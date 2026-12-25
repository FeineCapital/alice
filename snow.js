// Winter on the page. Flakes fall, settle on real edges, and can be rolled into snowballs and thrown.
// Runs from December to February. Add ?snow to the address to see it any time. Take out this file and its script tag to remove it.
{
const winter = [11, 0, 1].includes(new Date().getMonth()) || /[?&]snow\b/.test(location.search)
const calm = matchMedia('(prefers-reduced-motion:reduce)').matches, dark = matchMedia('(prefers-color-scheme:dark)')
const saved = (() => { try { return localStorage.getItem('snow') } catch { return null } })()
if (winter) start(saved ? saved === 'on' : !calm)

function start(on) {
  const COL = 4, TAU = Math.PI * 2, rnd = (a, b) => a + Math.random() * (b - a), clamp = (v, a, b) => Math.max(a, Math.min(b, v))
  const css = document.createElement('style')
  css.textContent = `#drifts{position:absolute;inset:0 0 auto;height:0;z-index:40;pointer-events:none}#drifts canvas{position:absolute;max-width:none}
#sky{position:fixed;inset:0;width:100%;height:100%;z-index:41;pointer-events:none}
#snow{position:fixed;right:max(18px,env(safe-area-inset-right));bottom:max(18px,env(safe-area-inset-bottom));z-index:42;width:46px;height:46px;border-radius:50%;border:1px solid var(--line);background:var(--card);color:var(--ink);cursor:pointer;padding:0;display:grid;place-items:center;box-shadow:0 4px 16px #0000001f;transition:opacity .2s}
#snow svg{width:24px;height:24px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round}#snow[aria-pressed=false]{opacity:.55}#snow:hover{opacity:1}
.snow-near,.snow-near *{cursor:grab!important}.snow-held,.snow-held *{cursor:grabbing!important;user-select:none!important;-webkit-user-select:none!important}
@media print{#drifts,#sky,#snow{display:none}}`
  document.head.append(css)
  const layer = Object.assign(document.createElement('div'), { id: 'drifts' }), sky = Object.assign(document.createElement('canvas'), { id: 'sky' }), g = sky.getContext('2d')
  const button = Object.assign(document.createElement('button'), { id: 'snow', type: 'button', title: 'Snow on or off' })
  button.setAttribute('aria-label', 'Snow')
  button.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 2.6 11.8 21.3M4.1 7.2 20 16.6M20.1 7.4 3.9 16.8M9.6 4.4 12 6.6l2.3-2.1M9.7 19.6l2.2-2.2 2.4 2.1M4.3 10.4l3.1-.9-.8-3.1M19.8 13.6l-3.1.9.8 3.1M17.3 6.3l-.7 3.2 3.1.8M6.6 17.7l.8-3.1-3.2-.9"/></svg>'
  for (const e of [layer, sky]) e.setAttribute('aria-hidden', 'true')
  document.body.append(layer, sky, button)

  // ---------- what snow can lie on, and how deep it gets. Only the big edges, so it stays quiet
  const EDGES = [['section.band', 21], ['.mac', 19], ['.card', 15]]
  let W = 0, H = 0, dpr = 1, drifts = [], bands = [], shades = []
  const same = (a, b) => getComputedStyle(a).backgroundColor === getComputedStyle(b).backgroundColor
  const blank = (el, deep) => ({ el, deep, whole: !el || el.matches('section'), x: 0, y: 0, w: 0, h: [], add: [], goal: [], dip: [], s: rnd(0, 99), cv: null, c: null, dirty: true, moving: 0, seen: 0, idle: 0 })
  function find() {
    drifts = []
    for (const [sel, deep] of EDGES) for (const el of document.querySelectorAll(sel)) {
      // A section on the same color as the one above has no edge to see
      const prev = el.previousElementSibling
      if (sel === 'section.band' && (el.id === 'settings' || prev && prev.matches('.band') && same(el, prev))) continue
      drifts.push(blank(el, deep))
    }
    drifts.push(blank(null, 26))     // the very bottom of the page
  }
  function measure() {
    W = document.documentElement.clientWidth; H = innerHeight; dpr = Math.min(devicePixelRatio || 1, W < 700 ? 1.75 : 2)
    if (sky.width !== Math.round(W * dpr) || sky.height !== Math.round(H * dpr)) { sky.width = Math.round(W * dpr); sky.height = Math.round(H * dpr) }
    const sy = scrollY, page = document.body.getBoundingClientRect().bottom + sy
    bands = [...document.querySelectorAll('header,section.band,footer,nav')].map(e => { const r = e.getBoundingClientRect(), c = getComputedStyle(e).backgroundColor.match(/[\d.]+/g)?.map(Number) || []; const clear = c.length > 3 && c[3] === 0; return { a: r.top + sy, b: r.bottom + sy, light: clear ? !dark.matches : c[0] * .3 + c[1] * .59 + c[2] * .11 > 195 } })
    shades = [...document.querySelectorAll('.mac,.card,.get,.wait .shape')].map(e => { const r = e.getBoundingClientRect(); return { l: r.left, r: r.right, a: r.top + sy, b: r.bottom + sy } })
    for (const d of drifts) {
      let x = 0, y = page, w = W, round = 0
      if (d.el) { const r = d.el.getBoundingClientRect(); x = r.left; y = r.top + sy; w = r.width; if (!d.whole) { round = Math.min(parseFloat(getComputedStyle(d.el).borderTopLeftRadius) || 0, w / 3); x += round * .16; w -= round * .32 } }
      const n = w < 2 ? 0 : Math.ceil(w / COL) + 1
      Object.assign(d, { x, y, w, round })
      // It follows a rounded corner down a little, the way snow lies on one
      d.dip = Array.from({ length: n }, (_, i) => { const q = round - (Math.min(i * COL, w - i * COL) + round * .16); return q > 0 ? round - Math.sqrt(Math.max(0, round * round - q * q)) : 0 })
      // How deep it wants to lie: nearly level, with long, slow swells
      d.goal = Array.from({ length: n }, (_, i) => { const x = i * COL; return d.deep * (.88 + .07 * Math.sin(x / 96 + d.s) + .05 * Math.sin(x / 41 + d.s * 2.3) + .022 * Math.sin(x / 17 + d.s * 3.1)) })
      if (n !== d.h.length) {      // keep what has fallen when the page changes size
        const old = d.h; d.h = d.goal.map((g, i) => old.length > 1 ? old[Math.round(i / Math.max(1, n - 1) * (old.length - 1))] : g * .13); d.add = d.h.map(() => 0)
      }
      const low = d.low = d.el ? Math.ceil(8 + round * .5) : 0, pad = Math.ceil(d.deep * 2.6 + 16 + low), cw = Math.max(1, Math.round(w)), key = cw + 'x' + pad + 'x' + dpr
      if (!d.cv) { d.cv = document.createElement('canvas'); d.c = d.cv.getContext('2d'); layer.append(d.cv) }
      if (d.key !== key) { d.key = key; d.pad = pad; d.cv.width = Math.round(cw * dpr); d.cv.height = Math.round(pad * dpr); d.cv.style.width = cw + 'px'; d.cv.style.height = pad + 'px' }
      d.cv.style.left = x + 'px'; d.cv.style.top = y - pad + low + 'px'; d.dirty = true; d.seen = 0
    }
  }
  const read = (list, x) => { const q = clamp(x / COL, 0, list.length - 1), i = Math.floor(q), a = list[i] || 0; return a + ((list[i + 1] ?? a) - a) * (q - i) }
  /** Ends are rounded, like a blanket and not like a plank. */
  const cap = (d, x) => { if (d.whole) return 1; const r = Math.min(d.w * .25, 4 + d.deep * .95), q = clamp(Math.min(x, d.w - x) / r, 0, 1); return Math.sqrt(1 - (1 - q) * (1 - q)) }
  const deepAt = (d, x) => d.w < 2 ? 0 : read(d.h, x - d.x) * cap(d, x - d.x), floor = (d, x) => d.y + read(d.dip, x - d.x), topAt = (d, x) => floor(d, x) - deepAt(d, x)
  /** Snow arriving somewhere. It swells up softly in `settle` instead of appearing at once. */
  function drop(d, x, mass, wide) {
    const c = (x - d.x) / COL, a = Math.max(0, Math.floor(c - wide * 2.5)), b = Math.min(d.h.length - 1, Math.ceil(c + wide * 2.5)); let sum = 0
    for (let i = a; i <= b; i++) sum += Math.exp(-((i - c) ** 2) / (wide * wide))
    for (let i = a; i <= b; i++) d.add[i] += mass / COL * Math.exp(-((i - c) ** 2) / (wide * wide)) / sum
  }
  /** Rises slowly everywhere at once, and flows from high to low like something soft. */
  function settle(d, dt, flow) {
    const h = d.h, n = h.length; let most = 0; if (n < 3) return
    const rise = 1 - Math.exp(-dt / 100), give = 1 - Math.exp(-dt * 2.6)
    for (let i = 0; i < n; i++) { let up = d.add[i] * give; d.add[i] -= up; if (h[i] < d.goal[i]) up += (d.goal[i] - h[i]) * rise; h[i] = Math.min(h[i] + up, d.deep * 2.4); if (up > most) most = up }
    // Steep sides give way quickly, gentle slopes hardly move
    if (flow) { let push = 0; for (let i = 0; i < n - 1; i++) { const s = (h[i] - h[i + 1]) / COL, q = s * (5 + 150 * clamp(Math.abs(s) - .22, 0, .7)) * dt / COL; h[i] += push - q; push = q; if (Math.abs(q) > most) most = Math.abs(q) } h[n - 1] += push }
    d.moving = most / dt; d.dirty = true
  }
  const lightAt = (y, x = -1) => !shades.some(s => x > s.l && x < s.r && y > s.a && y < s.b) && (bands.find(b => y >= b.a && y < b.b)?.light ?? !dark.matches)

  // Flat, slightly warm white with a little grain in it, like paper
  const grain = tone => {
    const cv = document.createElement('canvas'), n = cv.width = cv.height = 256, c = cv.getContext('2d'); c.fillStyle = tone; c.fillRect(0, 0, n, n)
    for (let i = 0; i < 15000; i++) { const x = rnd(0, n), y = rnd(0, n), m = .5 + .5 * Math.sin(x / n * TAU * 2 + 1.3 * Math.sin(y / n * TAU)) * Math.cos(y / n * TAU * 3 + Math.sin(x / n * TAU)); if (Math.random() < m * m * m) { c.fillStyle = `rgba(74,80,88,${rnd(.015, .07)})`; c.fillRect(x | 0, y | 0, 1, 1) } }
    return cv
  }
  const papers = { false: grain('#ebebea'), true: grain('#f4f6f8') }
  function fillWith(c, light, k = 1) { const p = c.createPattern(papers[light], 'repeat'); p.setTransform(new DOMMatrix().scale(k / dpr)); return p }
  function paint(d) {
    const c = d.c, base = d.pad - d.low, w = d.w; d.dirty = false; d.seen = performance.now()
    c.setTransform(dpr, 0, 0, dpr, 0, 0); c.clearRect(0, 0, w + 2, d.pad + 2)
    if (d.h.length < 3) return
    const light = lightAt(d.y - 6), top = x => base + read(d.dip, x) - read(d.h, x) * cap(d, x), end = d.whole ? 0 : Math.min(w / 4, 4 + d.deep)
    c.beginPath(); let px = 0, py = top(0), x = 0; c.moveTo(0, py)
    while (x < w) { x = Math.min(w, x + (x < end || x >= w - end ? 1 : COL)); const y = top(x); c.quadraticCurveTo(px, py, (px + x) / 2, (py + y) / 2); px = x; py = y }
    c.lineTo(w, py)
    // Underneath it hangs over the edge in a slow wave
    const under = x => { const v = read(d.h, x), k = d.el ? Math.min(1, v / 8) : 0; return base + read(d.dip, x) + k * (2.7 + 1.5 * Math.sin(x / 33 + d.s) + .8 * Math.sin(x / 14.5 + d.s * 1.7)) }
    px = w; py = under(w); x = w; c.lineTo(w, py)
    while (x > 0) { x = Math.max(0, x - (x <= end || x > w - end ? 2 : 6)); const y = under(x); c.quadraticCurveTo(px, py, (px + x) / 2, (py + y) / 2); px = x; py = y }
    c.lineTo(0, py); c.closePath()
    // Only a light page needs a soft edge to tell white from white
    if (light) { c.shadowColor = 'rgba(66,84,108,.4)'; c.shadowBlur = 3.5 * dpr; c.shadowOffsetY = .5 * dpr }
    c.fillStyle = fillWith(c, light); c.fill(); c.shadowColor = 'transparent'; c.shadowBlur = c.shadowOffsetY = 0
  }

  // ---------- falling: few, small and unhurried
  let flakes = [], bits = [], balls = [], resting = [], wind = 0, mouse = { x: -999, y: -999, vx: 0, vy: 0 }
  const many = () => clamp(Math.round(W * H / 8200), 46, 210)
  const flake = top => { const z = Math.random() ** 1.4; return { x: rnd(-40, W + 40), y: top ? rnd(-50, -4) : rnd(-20, H), z, r: .95 + z * 1.35, v: 13 + z * 23 + rnd(-3, 3), s: rnd(0, 7), w: rnd(.25, .8), turn: rnd(0, 3), px: 0, py: 0, shade: Math.min(2, z * 3 | 0) } }
  function fall(dt, t) {
    wind += (Math.sin(t * .09) * 7 + Math.sin(t * .23 + 2) * 4 - wind) * dt * .4
    const sy = scrollY, near = drifts.filter(d => d.w > 2 && d.y > sy - 10 && d.y < sy + H + 30)
    for (const f of flakes) {
      const dx = f.x - mouse.x, dy = f.y - mouse.y, q = dx * dx + dy * dy
      if (q < 8100) { const k = (1 - q / 8100) * dt * 1.3; f.px += mouse.vx * k; f.py += mouse.vy * k }     // the pointer stirs the air
      f.px *= 1 - dt * 1.4; f.py *= 1 - dt * 1.4
      const was = f.y + sy, bob = Math.sin(t * f.w + f.s); f.x += (wind * (.4 + f.z) + bob * 8 + f.px) * dt; f.y += (f.v * (1 - .16 * Math.abs(bob)) + f.py) * dt; f.turn += dt * .5 * bob
      if (f.z > .18) for (const d of near) {
        if (f.x < d.x || f.x > d.x + d.w) continue
        const top = topAt(d, f.x) + 1
        // Not every flake stops at the first edge, or none would reach the next one
        if (was < top && f.y + sy >= top && Math.random() < (d.whole ? .45 : .7)) { drop(d, f.x, 13 * f.r * clamp(1.1 - read(d.h, f.x - d.x) / d.deep, 0, 1), 13); resting.push({ ...f, y: top, t: 1 }); Object.assign(f, flake(true)); break }
      }
      if (f.y > H + 8 || f.x < -60 || f.x > W + 60) Object.assign(f, flake(true))
    }
    for (const f of resting) { f.t -= dt * .9; f.y += dt * 1.2 } resting = resting.filter(f => f.t > 0)      // melting into the rest
    for (const d of drifts) { if (near.includes(d)) settle(d, dt + d.idle, true), d.idle = 0; else if ((d.idle += dt) > .5) { settle(d, d.idle, false); d.idle = 0 } }
  }

  // ---------- snowballs, kept in page coordinates
  let held = null, trail = []
  const size = m => Math.max(3.5, Math.sqrt(m / Math.PI) * 1.1)
  const ball = (x, y) => ({ x, y, tx: x, ty: y, vx: 0, vy: 0, m: 0, r: 2, a: rnd(0, 6), still: false, on: null, base: null, face: 0, lumps: Array.from({ length: 9 }, () => rnd(.965, 1.03)) })
  const under = (x, y) => balls.findLast(b => Math.hypot(b.x - x, b.y - y) < b.r + 9)
  /** The drift at this point, if there is enough snow here to pick up. */
  const pile = (x, y, reach = 13) => drifts.find(d => { if (d.w < 2 || x < d.x || x > d.x + d.w) return false; return read(d.h, x - d.x) > .3 && y > topAt(d, x) - reach && y < floor(d, x) + 5 })
  function scoop(x, y) {
    const reach = 10 + held.r * .7
    for (const d of drifts) {
      if (d.w < 2 || x < d.x - reach || x > d.x + d.w + reach || y < topAt(d, x) - reach - 4 || y > floor(d, x) + reach + 8) continue
      const c = (x - d.x) / COL, k = reach / COL; let got = 0
      for (let i = Math.max(0, Math.ceil(c - k)); i <= Math.min(d.h.length - 1, c + k); i++) { const q = 1 - ((i - c) / k) ** 2, t = d.h[i] * .3 * q * q; got += t * COL * (1 + 2.6 * Math.exp(-d.h[i] / 5)); d.h[i] -= t }      // thin snow packs into a decent ball too
      held.m = Math.min(3400, held.m + got * 1.25)
    }
  }
  /** Rolling along a drift, a ball rides on top of the snow instead of sinking into the page. */
  function ride(b, x, y) {
    for (const d of drifts) if (d.w > 2 && x > d.x && x < d.x + d.w) { const top = floor(d, x) - deepAt(d, x) * .6; if (y > top - b.r && y < d.y + 12) y = top - b.r + 1 }
    b.tx = x; b.ty = y
  }
  function splat(b, d) {
    const n = clamp(Math.round(b.r * 1.1), 8, 34), sp = Math.min(1100, Math.hypot(b.vx, b.vy))
    for (let i = 0; i < n; i++) { const a = rnd(Math.PI, TAU), v = rnd(.08, .36) * sp; bits.push({ x: b.x + rnd(-b.r, b.r) * .7, y: b.y + rnd(-b.r, b.r) * .4, vx: Math.cos(a) * v + b.vx * .14, vy: Math.sin(a) * v * .75, r: rnd(.9, 1.8 + b.r * .05), t: rnd(.7, 1.5) }) }
    if (d) drop(d, b.x, b.m * .6, clamp(b.r / 3, 4, 12))
    balls = balls.filter(o => o !== b)
  }
  const seat = (o, b) => o.y - o.r * .84 - b.r * .8, rest = (d, b) => floor(d, b.x) - Math.min(deepAt(d, b.x), b.sunk ?? 99) * .7 - b.r * .94
  function roll(dt) {
    if (held) { const k = 1 - Math.exp(-dt * 24); held.x += (held.tx - held.x) * k; held.y += (held.ty - held.y) * k }
    for (const b of [...balls]) {
      b.r += (size(b.m) - b.r) * (1 - Math.exp(-dt * 9))
      const head = b.still && b.on && !balls.some(o => o.on === b); b.face = clamp(b.face + (head ? dt * 1.6 : -dt * 4), 0, 1)
      if (b === held) continue
      if (b.on && (!balls.includes(b.on) || b.on === held || !b.on.still)) { b.on = null; b.still = false }
      if (b.still) { const to = b.on ? seat(b.on, b) : b.base ? rest(b.base, b) : b.y; b.y += (to - b.y) * (1 - Math.exp(-dt * 7)); if (b.on) b.a += (Math.round(b.a / TAU) * TAU - b.a) * (1 - Math.exp(-dt * 5)); continue }
      const was = b.y + b.r; b.vy += 1300 * dt; b.vx *= 1 - dt * .3; b.x += b.vx * dt; b.y += b.vy * dt; b.a += b.vx * dt / Math.max(8, b.r)
      if (b.x < b.r && b.vx < 0 || b.x > W - b.r && b.vx > 0) { if (Math.abs(b.vx) > 620) { splat(b, null); continue } b.vx *= -.35; b.x = clamp(b.x, b.r, W - b.r) }
      if (b.vy <= 0) continue
      // Onto another snowball, if set down gently
      const o = balls.find(o => o !== b && o !== held && o.still && Math.abs(o.x - b.x) < o.r * .8 && was <= o.y - o.r * .4 && b.y + b.r >= o.y - o.r * .84)
      if (o) { if (b.vy > 560) { splat(b, null); continue } Object.assign(b, { still: true, on: o, vx: 0, vy: 0, x: o.x + clamp(b.x - o.x, -3, 3) }); continue }
      const d = drifts.filter(d => d.w > 2 && b.x > d.x - 2 && b.x < d.x + d.w + 2).find(d => { const top = floor(d, b.x) - deepAt(d, b.x) * .6; return was <= top + Math.max(8, b.r * .8) && b.y + b.r >= top })
      if (d) {
        if (Math.hypot(b.vx * .6, b.vy) > 620) { splat(b, d); continue }
        b.y = rest(d, b); b.vy = 0; b.vx *= 1 - Math.min(1, dt * 4)
        // Once it stops, a little snow gathers around its foot
        if (Math.abs(b.vx) < 9) { Object.assign(b, { still: true, vx: 0, base: d, sunk: deepAt(d, b.x) }); for (const q of [-1, 1]) drop(d, b.x + q * b.r * .8, b.r * 3.2, Math.max(3, b.r / 5)) }
      } else if (b.y > document.body.scrollHeight + 200) balls = balls.filter(o => o !== b)
    }
    for (const p of bits) { p.t -= dt; p.vy += 620 * dt; p.vx *= 1 - dt; p.x += p.vx * dt; p.y += p.vy * dt }
    bits = bits.filter(p => p.t > 0)
    if (balls.length > 14) balls = balls.slice(-14)
  }

  const SHADES = { true: ['rgba(120,138,162,.36)', 'rgba(120,138,162,.52)', 'rgba(112,131,156,.7)'], false: ['rgba(255,255,255,.3)', 'rgba(255,255,255,.46)', 'rgba(255,255,255,.66)'] }
  const speck = (x, y, f) => { g.moveTo(x + f.r * Math.cos(f.turn), y + f.r * Math.sin(f.turn)); g.ellipse(x, y, f.r, f.r * .7, f.turn, 0, TAU) }
  function draw() {
    const sy = scrollY; g.setTransform(dpr, 0, 0, dpr, 0, 0); g.clearRect(0, 0, W, H)
    for (const f of flakes) f.light = lightAt(f.y + sy, f.x)
    for (const light of [false, true]) for (let k = 0; k < 3; k++) { g.beginPath(); for (const f of flakes) if (f.shade === k && f.light === light) speck(f.x, f.y, f); g.fillStyle = SHADES[light][k]; g.fill() }
    for (const f of resting) { g.globalAlpha = f.t; g.fillStyle = SHADES[!!f.light][f.shade]; g.beginPath(); speck(f.x, f.y - sy, f); g.fill() }
    for (const p of bits) { g.globalAlpha = Math.min(1, p.t * 1.6); g.fillStyle = lightAt(p.y, p.x) ? '#b4c0ce' : '#ebebea'; g.beginPath(); g.arc(p.x, p.y - sy, p.r, 0, TAU); g.fill() } g.globalAlpha = 1
    for (const b of balls) { const y = b.y - sy; if (y > -b.r * 3 && y < H + b.r * 3) snowball(b, b.x, y, lightAt(b.y, b.x)) }
  }
  function snowball(b, x, y, light) {
    const n = b.lumps.length, r = b.r, over = balls.find(o => o.on === b && o.face > 0)
    g.save(); g.translate(x, y); g.lineCap = 'round'
    if (over) {      // two sticks for arms
      g.globalAlpha = over.face; g.strokeStyle = light ? '#7a6a5d' : '#75685d'; g.lineWidth = Math.max(1.2, r * .085)
      for (const q of [-1, 1]) { g.beginPath(); g.moveTo(q * r * .8, -r * .22); g.lineTo(q * r * 1.5, -r * .78); g.moveTo(q * r * 1.27, -r * .6); g.lineTo(q * r * 1.24, -r * .95); g.moveTo(q * r * 1.27, -r * .6); g.lineTo(q * r * 1.62, -r * .56); g.stroke() } g.globalAlpha = 1
    }
    g.save(); g.rotate(b.a); g.beginPath()
    const at = i => { const a = i / n * TAU, q = r * b.lumps[(i + n) % n]; return [Math.cos(a) * q, Math.sin(a) * q] }
    for (let i = 0; i <= n; i++) { const [ax, ay] = at(i), [bx, by] = at((i + 1) % n), mx = (ax + bx) / 2, my = (ay + by) / 2; if (!i) g.moveTo(mx, my); else g.quadraticCurveTo(ax * 1.045, ay * 1.045, mx, my) }
    g.closePath()
    if (light) { g.shadowColor = 'rgba(66,84,108,.4)'; g.shadowBlur = 3.5 * dpr }
    g.fillStyle = fillWith(g, light); g.fill(); g.shadowColor = 'transparent'; g.shadowBlur = 0; g.clip(); g.rotate(-b.a)
    // The faintest shadow down one side. The foot stays plain, so it melts into the snow below
    const f = g.createLinearGradient(r * .1, 0, r, -r * .12); f.addColorStop(0, 'rgba(92,104,120,0)'); f.addColorStop(1, 'rgba(92,104,120,.2)'); g.fillStyle = f; g.fillRect(-r * 1.2, -r * 1.2, r * 2.4, r * 2.4); g.restore()
    if (b.face > 0) {      // the top one gets a face
      g.globalAlpha = b.face; g.fillStyle = '#2c2a28'; g.beginPath(); for (const q of [-.12, .46]) { g.moveTo(r * (q + .1), -r * .24); g.arc(r * q, -r * .24, r * .095, 0, TAU) } g.fill()
      g.fillStyle = '#D97757'; g.beginPath(); g.moveTo(r * .1, -r * .1); g.quadraticCurveTo(r * .5, -r * .16, r * .92, r * .06); g.quadraticCurveTo(r * .5, r * .16, r * .12, r * .14); g.quadraticCurveTo(r * .02, r * .02, r * .1, -r * .1); g.fill()
    }
    g.restore()
  }

  // ---------- hands. Links and buttons keep working: only snow and snowballs can be picked up
  const at = e => ({ x: e.clientX, y: e.clientY + scrollY })
  const root = document.documentElement, near = v => root.classList.toggle('snow-near', v)
  function grab(e) {
    if (!running || e.button || e.target === button || button.contains(e.target)) return false
    const p = at(e), b = under(p.x, p.y)
    if (!b && !pile(p.x, p.y)) return false
    held = b || ball(p.x, p.y); if (!b) balls.push(held)
    Object.assign(held, { still: false, on: null, base: null, sunk: undefined, vx: 0, vy: 0 }); trail = [{ ...p, t: performance.now() }]
    scoop(p.x, p.y); held.tx = held.x; held.ty = held.y; ride(held, p.x, p.y); near(false); root.classList.add('snow-held'); return true
  }
  addEventListener('pointerdown', e => { if (grab(e)) { e.preventDefault(); e.stopPropagation() } }, true)
  for (const k of ['mousedown', 'selectstart', 'dragstart']) addEventListener(k, e => { if (held) e.preventDefault() }, true)
  addEventListener('touchstart', e => { if (held) e.preventDefault() }, { passive: false, capture: true })
  addEventListener('touchmove', e => { if (held) e.preventDefault() }, { passive: false, capture: true })
  addEventListener('click', e => { if (dropped > performance.now() - 60) { e.preventDefault(); e.stopPropagation() } }, true)
  let dropped = 0, stirred = 0
  addEventListener('pointermove', e => {
    const now = performance.now(), gap = Math.max(8, now - stirred); mouse.vx = clamp((e.clientX - mouse.x) / gap * 1000, -900, 900); mouse.vy = clamp((e.clientY - mouse.y) / gap * 1000, -900, 900); if (gap > 200) mouse.vx = mouse.vy = 0
    mouse.x = e.clientX; mouse.y = e.clientY; stirred = now
    const p = at(e)
    if (!held) { near(running && e.pointerType !== 'touch' && !!(under(p.x, p.y) || pile(p.x, p.y, 8))); return }
    // Every step along the way counts, or a quick drag would skip over snow
    const last = trail.at(-1), steps = Math.max(1, Math.ceil(Math.hypot(p.x - last.x, p.y - last.y) / 7))
    for (let i = 1; i <= steps; i++) scoop(last.x + (p.x - last.x) * i / steps, last.y + (p.y - last.y) * i / steps)
    held.a += (p.x - last.x) / Math.max(8, held.r); ride(held, p.x, p.y); trail.push({ ...p, t: now }); if (trail.length > 12) trail.shift()
  }, { passive: true })
  const let_go = e => {
    if (!held) return
    const now = performance.now(), old = trail.find(q => now - q.t < 90) || trail.at(-1), last = trail.at(-1), dt = Math.max(.016, (now - old.t) / 1000), b = held
    b.vx = clamp((last.x - old.x) / dt, -2000, 2000); b.vy = clamp((last.y - old.y) / dt, -2000, 2000); if (now - last.t > 90) b.vx = b.vy = 0
    held = null; dropped = now; root.classList.remove('snow-held'); if (b.m < 40) balls = balls.filter(o => o !== b)
  }
  addEventListener('pointerup', let_go, true); addEventListener('pointercancel', let_go, true); addEventListener('blur', let_go)

  // ---------- running
  let running = false, last = 0
  function tick(ms) {
    if (!running) return
    const dt = Math.min(.05, (ms - last) / 1000 || .016); last = ms
    fall(dt, ms / 1000); roll(dt); draw(); mouse.vx *= .9; mouse.vy *= .9
    // Anything that moves is drawn every frame; slow growth needs far less
    const sy = scrollY; for (const d of drifts) if (d.dirty && (held || d.moving > .5 || ms - d.seen > 90) && d.y > sy - 60 && d.y - d.pad < sy + H + 200) paint(d)
    requestAnimationFrame(tick)
  }
  const wake = () => { const go = want && !document.hidden; if (go && !running) { running = true; last = performance.now(); requestAnimationFrame(tick) } else if (!go) running = false }
  let want = on
  function set(v, keep) {
    want = v; button.setAttribute('aria-pressed', v); layer.style.display = sky.style.display = v ? '' : 'none'; near(false)
    if (keep) try { localStorage.setItem('snow', v ? 'on' : 'off') } catch {}
    if (v) { measure(); flakes = Array.from({ length: many() }, () => flake(false)) }
    wake()
  }
  button.onclick = () => set(!want, true)
  document.addEventListener('visibilitychange', wake)
  find(); let again = 0; const redo = () => { clearTimeout(again); again = setTimeout(() => { if (want) { measure(); const n = many(); while (flakes.length < n) flakes.push(flake(false)); flakes.length = n } }, 60) }
  new ResizeObserver(redo).observe(document.body); addEventListener('resize', redo); dark.addEventListener('change', redo); document.fonts?.ready.then(redo)
  set(on)
  if (/[?&]snow=test\b/.test(location.search)) window.snow = { get drifts() { return drifts }, get balls() { return balls }, get flakes() { return flakes }, get bits() { return bits }, deep(k = 1) { for (const d of drifts) d.h = d.goal.map(v => v * k) } }
}
}
