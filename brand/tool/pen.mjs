// Alice's pen: turns a few points into a smooth, slightly uneven line, like the A in the logo.
const r = n => Math.round(n * 10) / 10
const noise = (seed, t) => Math.sin(t * 1.7 + seed * 12.9) * .5 + Math.sin(t * 3.1 + seed * 7.3) * .32 + Math.sin(t * 5.3 + seed * 3.7) * .18
/** A smooth line through every point. A point written [x, y, 1] is a corner. `shake` is how far the hand drifts, `seed` picks the take. */
export function line(p, { shake = 1.1, seed = 1, hold = () => false } = {}) {
  // `hold`: points that must stay put, so a line can carry on in the next picture
  p = p.map((q, i) => hold(q) ? q : [q[0] + noise(seed, i * 1.3) * shake, q[1] + noise(seed + 5, i * 1.3) * shake, q[2]])
  let d = `M${r(p[0][0])} ${r(p[0][1])}`
  for (let i = 0; i < p.length - 1; i++) {
    const b = p[i], c = p[i + 1], a = b[2] || !i ? b : p[i - 1], e = c[2] || i + 2 >= p.length ? c : p[i + 2], k = 1 / 6
    d += `C${r(b[0] + (c[0] - a[0]) * k)} ${r(b[1] + (c[1] - a[1]) * k)} ${r(c[0] - (e[0] - b[0]) * k)} ${r(c[1] - (e[1] - b[1]) * k)} ${r(c[0])} ${r(c[1])}`
  }
  return d
}
/** Roughly how long a line is, so everything is drawn at the same pace. */
export const long = p => p.slice(1).reduce((n, q, i) => n + Math.hypot(q[0] - p[i][0], q[1] - p[i][1]), 0)
