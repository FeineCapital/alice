// Winter on the page. Flakes fall, settle on real edges, and can be rolled into snowballs and thrown.
// Runs from December to February. Add ?snow to the address to see it any time. Take out this file and its script tag to remove it.
{
const winter = [11, 0, 1].includes(new Date().getMonth()) || /[?&]snow\b/.test(location.search)
const calm = matchMedia('(prefers-reduced-motion:reduce)').matches, dark = matchMedia('(prefers-color-scheme:dark)')
const saved = (() => { try { return localStorage.getItem('snow') } catch { return null } })()
if (winter) start(saved ? saved === 'on' : !calm)

function start(on) {
  const COL = 4, rnd = (a, b) => a + Math.random() * (b - a), clamp = (v, a, b) => Math.max(a, Math.min(b, v))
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

  // ---------- what snow can lie on: how deep it gets, and how far the rounded corners cut in
  const EDGES = [['section.band', 42, 0], ['.mac', 33, 13], ['.get', 15, 6], ['.tabs button:not(#pause)', 9, 13], ['.card', 20, 9], ['.shot', 26, 14], ['.says li', 6.5, 0], ['.list li', 6, 0], ['details', 6, 0], ['.laptop', 16, 0]]
  let W = 0, H = 0, dpr = 1, drifts = [], bands = [], shades = []
  const same = (a, b) => getComputedStyle(a).backgroundColor === getComputedStyle(b).backgroundColor
  function find() {
    drifts = []
    for (const [sel, deep, cut] of EDGES) if (deep) for (const el of document.querySelectorAll(sel)) {
      // A section on the same color as the one above has no edge to see
      const prev = el.previousElementSibling
      if (sel === 'section.band' && (el.id === 'settings' || prev && prev.matches('.band') && same(el, prev))) continue
      drifts.push({ el, deep, cut, x: 0, y: 0, w: 0, h: [], cv: null, c: null, dirty: true })
    }
    drifts.push({ el: null, deep: 58, cut: 0, x: 0, y: 0, w: 0, h: [], cv: null, c: null, dirty: true })     // the very bottom of the page
  }
  function measure() {
    W = document.documentElement.clientWidth; H = innerHeight; dpr = Math.min(devicePixelRatio || 1, W < 700 ? 1.75 : 2)
    if (sky.width !== Math.round(W * dpr) || sky.height !== Math.round(H * dpr)) { sky.width = Math.round(W * dpr); sky.height = Math.round(H * dpr) }
    const sy = scrollY, page = document.body.scrollHeight
    bands = [...document.querySelectorAll('header,section.band,footer,nav')].map(e => { const r = e.getBoundingClientRect(), c = getComputedStyle(e).backgroundColor.match(/[\d.]+/g)?.map(Number) || []; const clear = c.length > 3 && c[3] === 0; return { a: r.top + sy, b: r.bottom + sy, light: clear ? !dark.matches : c[0] * .3 + c[1] * .59 + c[2] * .11 > 195 } })
    shades = [...document.querySelectorAll('.mac,.card,.get,.wait .shape')].map(e => { const r = e.getBoundingClientRect(); return { l: r.left, r: r.right, a: r.top + sy, b: r.bottom + sy } })
    for (const d of drifts) {
      let x = 0, y = page, w = W
      if (d.el) {
        const r = d.el.getBoundingClientRect(); x = r.left + d.cut; y = r.top + sy; w = r.width - d.cut * 2
        if (d.el.matches('.laptop')) { x = r.left + r.width * .085; w = r.width * .83; y += r.height * .052 }
        if (!r.width) w = 0
      }
      d.x = x; d.y = y; d.w = w      // first, since how deep it may lie depends on the width
      const n = Math.max(0, Math.ceil(w / COL) + 1)
      if (n !== d.h.length) {      // keep what has fallen when the page changes size
        const old = d.h; d.h = Array.from({ length: n }, (_, i) => old.length > 1 ? old[Math.round(i / Math.max(1, n - 1) * (old.length - 1))] : 0)
        if (!old.length) dust(d)
      }
      const over = d.over = Math.min(6, 1.5 + d.deep * .14), low = d.low = Math.ceil(over + 9), pad = Math.ceil(d.deep * 1.9 + 16 + low), cw = Math.max(1, Math.round(w)), key = cw + 'x' + pad + 'x' + dpr
      if (!d.cv) { d.cv = document.createElement('canvas'); d.c = d.cv.getContext('2d'); layer.append(d.cv) }
      if (d.key !== key) { d.key = key; d.pad = pad; d.cv.width = Math.round(cw * dpr); d.cv.height = Math.round(pad * dpr); d.cv.style.width = cw + 'px'; d.cv.style.height = pad + 'px' }
      d.cv.style.left = x + 'px'; d.cv.style.top = y - pad + low + 'px'; d.dirty = true; puffs(d)
    }
  }
  /** The first light dusting, uneven like the real thing. */
  function dust(d) { const s = rnd(0, 99); for (let i = 0; i < d.h.length; i++) d.h[i] = room(d, i) * (.3 + .1 * Math.sin(i * .07 + s) + .06 * Math.sin(i * .21 + s * 2)) }
  /** Deepest it may get here: rolling, like wind left it, and rounding off softly toward the ends. */
  function room(d, i) {
    if (d.w < 2) return 0
    const x = i * COL, s = d.seed ??= rnd(0, 99), reach = d.el && !d.el.matches('section') ? Math.min(d.w * .32, d.deep * 3.4) : 60, t = clamp(Math.min(x, d.w - x) / reach, 0, 1)
    const waves = .74 + .15 * Math.sin(x * .011 + s) + .09 * Math.sin(x * .031 + s * 2.3) + .05 * Math.sin(x * .083 + s * 3.1)
    return Math.max(1, d.deep * waves * (d.el && !d.el.matches('section') ? Math.sin(t * Math.PI / 2) : .55 + .45 * Math.sin(t * Math.PI / 2)))
  }
  let since = performance.now()
  function drop(d, x, mass, wide = 2) {
    if (wide === 3) mass *= 1 + 2.4 * Math.exp((since - performance.now()) / 35000)
    const c = Math.round((x - d.x) / COL); let sum = 0
    for (let k = -wide * 2; k <= wide * 2; k++) sum += Math.exp(-k * k / (wide * wide))
    for (let k = -wide * 2; k <= wide * 2; k++) { const i = c + k; if (i >= 0 && i < d.h.length) { const m = room(d, i) * (wide > 3 ? 1.7 : 1), left = clamp(1 - d.h[i] / Math.max(.1, m), 0, 1); d.h[i] = Math.min(m, d.h[i] + mass / COL * Math.exp(-k * k / (wide * wide)) / sum * (wide > 3 ? 1 : left)) } }
    // Steep sides slide down
    for (let r = 0; r < 2; r++) for (let i = Math.max(1, c - wide * 3); i < Math.min(d.h.length, c + wide * 3); i++) { const s = d.h[i] - d.h[i - 1]; if (Math.abs(s) > 2.2) { const m = (Math.abs(s) - 2.2) * .5 * Math.sign(s); d.h[i] -= m; d.h[i - 1] += m } }
    d.dirty = true
  }
  const lightAt = (y, x = -1) => !shades.some(s => x > s.l && x < s.r && y > s.a && y < s.b) && (bands.find(b => y >= b.a && y < b.b)?.light ?? !dark.matches)
  /** The soft lumps a drift is made of. They stay where they are, and only grow as snow comes down. */
  function puffs(d) {
    if (d.puffs && d.puffW === d.w) return
    d.puffW = d.w; d.puffs = []; const step = 4 + d.deep * .22
    for (let x = rnd(0, step); x < d.w; x += rnd(step * .35, step * 1.5)) d.puffs.push({ x, k: .5 + Math.random() ** 1.7 * 1.15, lift: rnd(-.12, .75), sag: rnd(.25, 1), dust: Math.random() < .5 ? { dx: rnd(-7, 7), up: rnd(.5, 3.4), r: rnd(.5, 1.15) } : null })
  }
  // One soft shadow, drawn once and reused for every lump
  const shade = document.createElement('canvas'); shade.width = shade.height = 64
  { const c = shade.getContext('2d'), f = c.createRadialGradient(36, 44, 0, 34, 42, 22); f.addColorStop(0, 'rgba(150,173,200,.34)'); f.addColorStop(.5, 'rgba(158,180,206,.17)'); f.addColorStop(1, 'rgba(158,180,206,0)'); c.fillStyle = f; c.fillRect(0, 0, 64, 64) }
  function paint(d) {
    const c = d.c, n = d.h.length, base = d.pad - d.low; d.dirty = false; d.seen = performance.now()
    c.setTransform(dpr, 0, 0, dpr, 0, 0); c.clearRect(0, 0, d.w + 2, d.pad + 2)
    if (n < 3 || !d.h.some(v => v > .25)) return
    // Rounded off, so no single flake shows as a spike
    const h = i => { let a = 0, w = 0; for (let k = -4; k <= 4; k++) { const v = d.h[clamp(i + k, 0, n - 1)], q = 5 - Math.abs(k); a += v * q; w += q } return a / w }
    const soft = d.h.map((_, i) => h(i)), at = x => soft[clamp(Math.round(x / COL), 0, n - 1)], light = lightAt(d.y - 6)
    const p = new Path2D(); p.moveTo(0, base); p.lineTo(0, base - soft[0])
    let px = 0, py = base - soft[0]
    for (let i = 1; i < n; i++) { const x = Math.min(d.w, i * COL), y = base - soft[i]; p.quadraticCurveTo(px, py, (px + x) / 2, (py + y) / 2); px = x; py = y }
    p.lineTo(px, py); p.lineTo(px, base)
    // It hangs over the edge a little, more where it lies deeper
    let qx = px, qy = base
    for (let k = d.puffs.length - 1; k >= 0; k--) { const f = d.puffs[k], y = base + Math.min(d.over, at(f.x) * .3) * f.sag; p.quadraticCurveTo(qx, qy, (qx + f.x) / 2, (qy + y) / 2); qx = f.x; qy = y }
    p.quadraticCurveTo(qx, qy, 0, base); p.closePath()
    const lumps = []
    for (const f of d.puffs) { const v = at(f.x); if (v < 1.1) continue; const r = Math.min(v * .6, 4 + d.deep * .3) * f.k, y = Math.min(base - v + r * (.45 + f.lift), base + d.over * .4 - r); lumps.push([f.x, y, r, v]); p.moveTo(f.x + r, y); p.arc(f.x, y, r, 0, 7) }
    const fill = c.createLinearGradient(0, base - d.deep, 0, base + d.over); fill.addColorStop(0, '#fff'); fill.addColorStop(.55, '#fbfcfe'); fill.addColorStop(1, light ? '#dce6f0' : '#d5e0eb')
    // A blurred rim instead of a line around it
    c.save(); c.shadowColor = light ? 'rgba(104,128,158,.42)' : 'rgba(0,0,0,.28)'; c.shadowBlur = (light ? 5 : 6) * dpr; c.shadowOffsetY = 1 * dpr; c.fillStyle = fill; c.fill(p); c.restore()
    c.save(); c.clip(p)
    for (const [x, y, r, v] of lumps) { const q = r * 3.4; c.globalAlpha = clamp(v / 16, .1, .75); c.drawImage(shade, x - q * .5, y - q * .4, q, q * .8) }
    c.globalAlpha = 1; c.restore()
    // Loose flakes resting on top
    c.fillStyle = light ? '#f4f8fc' : '#fff'; c.beginPath()
    for (const f of d.puffs) if (f.dust && at(f.x) > 3) { const x = f.x + f.dust.dx, y = base - at(x) - f.dust.up; c.moveTo(x + f.dust.r, y); c.arc(x, y, f.dust.r, 0, 7) }
    if (light) { c.shadowColor = 'rgba(104,128,158,.6)'; c.shadowBlur = 2 * dpr } c.fill(); c.shadowColor = 'transparent'; c.shadowBlur = 0
  }

  // ---------- falling
  let flakes = [], bits = [], balls = [], wind = 0, gust = 0, mouse = { x: -999, y: -999, vx: 0, vy: 0 }
  const many = () => clamp(Math.round(W * H / 3000), 110, 440)
  const flake = top => { const z = Math.random() ** 1.6; return { x: rnd(-40, W + 40), y: top ? rnd(-60, -4) : rnd(-20, H), z, r: .55 + z * 1.65, v: 20 + z * 46 + rnd(-6, 6), s: rnd(0, 7), w: rnd(.5, 1.5), px: 0, py: 0, lands: z > .22 } }
  function fall(dt, t) {
    gust = Math.sin(t * .13) * 9 + Math.sin(t * .37 + 2) * 6; wind += (gust - wind) * dt * .6
    const sy = scrollY, near = drifts.filter(d => d.w > 2 && d.y > sy - 10 && d.y < sy + H + 30)
    for (const f of flakes) {
      const dx = f.x - mouse.x, dy = f.y - mouse.y, q = dx * dx + dy * dy
      if (q < 9000) { const k = (1 - q / 9000) * dt * 3; f.px += mouse.vx * k; f.py += mouse.vy * k }     // the pointer stirs the air
      f.px *= 1 - dt * 1.6; f.py *= 1 - dt * 1.6
      const was = f.y + sy; f.x += (wind * (.4 + f.z) + Math.sin(t * f.w + f.s) * 9 * (1.2 - f.z) + f.px) * dt; f.y += (f.v + f.py) * dt
      if (f.lands) for (const d of near) {
        if (f.x < d.x || f.x > d.x + d.w) continue
        const top = d.y - (d.h[Math.round((f.x - d.x) / COL)] || 0)
        // Not every flake stops at the first edge, or none would reach the next one
        if (was < top && f.y + sy >= top && Math.random() < (d.w > W * .8 ? .42 : .7)) { drop(d, f.x, 24 + f.r * 20, 3); Object.assign(f, flake(true)); break }
      }
      if (f.y > H + 8 || f.x < -60 || f.x > W + 60) Object.assign(f, flake(true))
    }
    // Everything further down the page gets its share too
    for (const d of drifts) if (!near.includes(d) && d.w > 2 && Math.random() < dt * d.w / 70) drop(d, d.x + rnd(0, d.w), 46, 3)
  }

  // ---------- snowballs, kept in page coordinates
  let held = null, trail = []
  const size = m => Math.sqrt(m / Math.PI) * 1.12
  const ball = (x, y) => ({ x, y, vx: 0, vy: 0, m: 0, r: 0, a: rnd(0, 6), still: false, on: null, lumps: Array.from({ length: 9 }, () => rnd(.93, 1.05)) })
  const under = (x, y) => balls.findLast(b => Math.hypot(b.x - x, b.y - y) < b.r + 9)
  /** The drift at this point, if there is enough snow here to pick up. */
  const pile = (x, y, reach = 13) => drifts.find(d => { if (d.w < 2 || x < d.x || x > d.x + d.w) return false; const h = d.h[Math.round((x - d.x) / COL)] || 0; return h > .3 && y > d.y - h - reach && y < d.y + 2 })
  function scoop(x, y) {
    const reach = 9 + held.r * .75
    for (const d of drifts) {
      if (d.w < 2 || x < d.x - reach || x > d.x + d.w + reach || y < d.y - d.deep * 1.9 - reach - 6 || y > d.y + reach + 8) continue
      const c = Math.round((x - d.x) / COL), k = Math.ceil(reach / COL); let got = 0
      for (let i = Math.max(0, c - k); i <= Math.min(d.h.length - 1, c + k); i++) { const t = d.h[i] * .55 * (1 - Math.abs(i - c) / (k + 1)); d.h[i] -= t; got += t * COL }
      if (got > .1) { held.m = Math.min(5600, held.m + got * .62); d.dirty = true }
    }
    held.r = Math.max(5, size(held.m))
  }
  /** Rolling along a drift, a ball rides on top of the snow instead of sinking into the page. */
  function ride(b, x, y) {
    b.x = x; b.y = y
    for (const d of drifts) {
      if (d.w < 2 || x < d.x || x > d.x + d.w || d.deep < 6) continue
      const top = d.y - (d.h[Math.round((x - d.x) / COL)] || 0) * .6
      if (y > top - b.r && y < d.y + 10) b.y = top - b.r + 1
    }
  }
  function splat(b, d) {
    const n = clamp(Math.round(b.r * 1.7), 10, 70), sp = Math.hypot(b.vx, b.vy)
    for (let i = 0; i < n; i++) { const a = rnd(Math.PI, Math.PI * 2), v = rnd(.12, .5) * Math.min(sp, 1500); bits.push({ x: b.x + rnd(-b.r, b.r) * .6, y: b.y + rnd(-b.r, b.r) * .4, vx: Math.cos(a) * v + b.vx * .22, vy: Math.sin(a) * v * .8, r: rnd(1, 2.4 + b.r * .07), t: rnd(.5, 1.2) }) }
    if (d) drop(d, b.x, b.m * .5, clamp(Math.round(b.r / 3), 4, 16))
    balls = balls.filter(o => o !== b)
  }
  function roll(dt) {
    for (const b of [...balls]) {
      if (b === held) continue
      if (b.on && (!balls.includes(b.on) || b.on === held || !b.on.still)) { b.on = null; b.still = false }
      if (b.still) continue
      const was = b.y + b.r; b.vy += 1750 * dt; b.vx *= 1 - dt * .25; b.x += b.vx * dt; b.y += b.vy * dt; b.a += b.vx * dt / Math.max(8, b.r)
      if (b.x < b.r && b.vx < 0 || b.x > W - b.r && b.vx > 0) { if (Math.abs(b.vx) > 620) { splat(b, null); continue } b.vx *= -.35; b.x = clamp(b.x, b.r, W - b.r) }
      if (b.vy <= 0) continue
      // Onto another snowball, if set down gently
      const o = balls.find(o => o !== b && o !== held && o.still && Math.abs(o.x - b.x) < o.r * .7 && was <= o.y - o.r * .55 && b.y + b.r >= o.y - o.r * .86)
      if (o) { if (b.vy > 560) { splat(b, null); continue } Object.assign(b, { still: true, on: o, vx: 0, vy: 0, y: o.y - o.r * .86 - b.r * .9, x: o.x + clamp(b.x - o.x, -3, 3) }); continue }
      const d = drifts.filter(d => d.w > 2 && b.x > d.x - 2 && b.x < d.x + d.w + 2 && (d.deep > 8 || b.vy > 700)).find(d => { const top = d.y - (d.h[Math.round((b.x - d.x) / COL)] || 0) * .6; return was <= top + 1 && b.y + b.r >= top })
      if (d) {
        if (Math.hypot(b.vx * .6, b.vy) > 640) { splat(b, d); continue }
        b.y = d.y - (d.h[Math.round((b.x - d.x) / COL)] || 0) * .6 - b.r; b.vy = 0; b.vx *= 1 - Math.min(1, dt * 5)
        if (Math.abs(b.vx) < 9) { b.still = true; b.vx = 0; b.base = d }
      } else if (b.y > document.body.scrollHeight + 200) balls = balls.filter(o => o !== b)
    }
    for (const p of bits) { p.t -= dt; p.vy += 1100 * dt; p.x += p.vx * dt; p.y += p.vy * dt }
    bits = bits.filter(p => p.t > 0)
    if (balls.length > 14) balls = balls.slice(-14)
  }

  function draw() {
    const sy = scrollY; g.setTransform(dpr, 0, 0, dpr, 0, 0); g.clearRect(0, 0, W, H)
    for (const f of flakes) f.light = lightAt(f.y + sy, f.x)
    // Two colors: white where the page is dark or orange, a cool gray where it is light
    for (const light of [false, true]) for (const far of [true, false]) {
      g.beginPath(); for (const f of flakes) if (f.z < .35 === far && f.light === light) { g.moveTo(f.x + f.r, f.y); g.arc(f.x, f.y, f.r, 0, 7) }
      g.fillStyle = light ? far ? 'rgba(150,167,188,.42)' : 'rgba(138,157,181,.72)' : far ? 'rgba(255,255,255,.45)' : 'rgba(255,255,255,.9)'; g.fill()
    }
    for (const p of bits) { g.globalAlpha = Math.min(1, p.t * 2.4); g.fillStyle = lightAt(p.y, p.x) ? '#a9b9cb' : '#fff'; g.beginPath(); g.arc(p.x, p.y - sy, p.r, 0, 7); g.fill() } g.globalAlpha = 1
    for (const b of balls) {
      const y = b.y - sy; if (y < -b.r * 2 || y > H + b.r * 2 || b.r < 1) continue
      g.beginPath(); for (let i = 0; i <= 9; i++) { const a = b.a + i / 9 * Math.PI * 2, q = b.r * b.lumps[i % 9], m = b.a + (i + .5) / 9 * Math.PI * 2, x2 = b.x + Math.cos(a) * q, y2 = y + Math.sin(a) * q; if (!i) g.moveTo(x2, y2); else { const pm = b.a + (i - .5) / 9 * Math.PI * 2; g.quadraticCurveTo(b.x + Math.cos(pm) * b.r * 1.07, y + Math.sin(pm) * b.r * 1.07, x2, y2) } }
      g.closePath(); const f = g.createRadialGradient(b.x - b.r * .35, y - b.r * .45, b.r * .1, b.x, y, b.r * 1.1); f.addColorStop(0, '#fff'); f.addColorStop(.6, '#f3f6fa'); f.addColorStop(1, '#c9d5e2'); g.fillStyle = f; g.fill()
      g.strokeStyle = 'rgba(112,133,160,.38)'; g.lineWidth = 1; g.stroke()
    }
  }

  // ---------- hands. Links and buttons keep working: only snow and snowballs can be picked up
  const at = e => ({ x: e.clientX, y: e.clientY + scrollY })
  const root = document.documentElement, near = v => root.classList.toggle('snow-near', v)
  function grab(e) {
    if (!running || e.button || e.target === button || button.contains(e.target)) return false
    const p = at(e), b = under(p.x, p.y)
    if (!b && !pile(p.x, p.y)) return false
    held = b || ball(p.x, p.y); if (!b) balls.push(held)
    Object.assign(held, { still: false, on: null, vx: 0, vy: 0 }); trail = [{ ...p, t: performance.now() }]
    scoop(p.x, p.y); ride(held, p.x, p.y); near(false); root.classList.add('snow-held'); return true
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
    b.vx = clamp((last.x - old.x) / dt, -2600, 2600); b.vy = clamp((last.y - old.y) / dt, -2600, 2600); if (now - last.t > 90) b.vx = b.vy = 0
    held = null; dropped = now; root.classList.remove('snow-held'); if (b.r < 5.5 && b.m < 40) balls = balls.filter(o => o !== b)
  }
  addEventListener('pointerup', let_go, true); addEventListener('pointercancel', let_go, true); addEventListener('blur', let_go)

  // ---------- running
  let running = false, last = 0, frame = 0
  function tick(ms) {
    if (!running) return
    const dt = Math.min(.05, (ms - last) / 1000 || .016); last = ms
    fall(dt, ms / 1000); roll(dt); draw(); mouse.vx *= .9; mouse.vy *= .9
    if (++frame % 2 === 0) { const sy = scrollY, wait = held || bits.length ? 30 : 170; for (const d of drifts) if (d.dirty && ms - (d.seen || 0) > wait && d.y > sy - 60 && d.y - d.pad < sy + H + 200) paint(d) }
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
  if (/[?&]snow=test\b/.test(location.search)) window.snow = { get drifts() { return drifts }, get balls() { return balls }, get flakes() { return flakes }, get bits() { return bits }, deep() { for (const d of drifts) for (let i = 0; i < 900; i++) drop(d, d.x + rnd(0, d.w), 30) } }
}
}
