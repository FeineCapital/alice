// Puts the drawings into docs/index.html, between <!--pen:NAME--> and <!--/pen-->. Run: node brand/tool/draw-page.mjs
import { readFileSync, writeFileSync } from 'fs'
import { line, long } from './pen.mjs'
import { brain, into, out } from './brain.mjs'
import { doodles, moves } from './doodles.mjs'
const file = new URL('../../docs/index.html', import.meta.url)
/** Strokes drawn one after another over `secs`, starting `at` seconds in. */
const strokes = (list, secs, at = 0, take = 1, { shake = 1.1, hold, move = {} } = {}) => {
  const all = list.reduce((n, p) => n + long(p) + 30, 0); let t = at
  return list.map((p, i) => {
    const own = secs * (long(p) + 30) / all, d = line(p, { seed: take + i * .37, shake, hold }), typed = move.type?.indexOf(i) ?? -1
    let s = `<path pathLength="1"${typed >= 0 ? ' class="ty"' : ''} style="--d:${t.toFixed(2)}s;--t:${own.toFixed(2)}s${typed >= 0 ? `;--k:${(typed * .5).toFixed(1)}s` : ''}" d="${d}"/>`
    if (move.run?.includes(i)) s += `<path class="run r${i}" pathLength="1" d="${d}"/>`
    t += own * .92
    return move[i] ? `<g class="mv ${move[i]}">${s}</g>` : s
  }).join('')
}
/** Three takes of the same drawing, shown in turn, so the line feels alive. */
const alive = (list, secs, at, opt) => [1, 2, 3].map(k => `<g class="take">${strokes(list, secs, at, k, opt)}</g>`).join('')
const blob = 'M47 9C65 8 78 20 86 37S94 63 84 74 61 93 47 92 15 76 12 58 22 10 47 9Z'
const big = () => {
  return `<svg class="pen" viewBox="0 0 600 520" aria-hidden="true"><path class="blob" transform="translate(76 4) scale(4.75 4.5)" d="${blob}"/>${alive([into, ...brain, out], 3.6, .1, { shake: 1.7 })}<path class="pulse in" pathLength="1" d="${line(into, { seed: 1, shake: 1.7 })}"/><path class="pulse out" pathLength="1" d="${line(out, { seed: 1 + (brain.length + 1) * .37, shake: 1.7 })}"/></svg>`
}
const small = (name, at = 0) => {
  const { w, h, s } = doodles[name], move = moves[name] ?? {}, joins = ['say', 'hear', 'think', 'done'].includes(name)
  const ink = alive(s, Math.min(1.5, .5 + s.reduce((n, p) => n + long(p), 0) / 900), at, { move, shake: Math.min(1.5, .9 + w / 700), hold: joins ? q => q[0] === 0 || q[0] === w : undefined })
  return `<svg class="pen" viewBox="0 0 ${w} ${h}" aria-hidden="true">${name === 'done' ? `<path class="blob breathe" transform="translate(66 34) scale(1.62)" d="${blob}"/>` : ''}${move.all ? `<g class="mv ${move.all}">${ink}</g>` : ink}</svg>`
}
const digit = name => `<svg class="pen num" viewBox="-20 -14 100 100" aria-hidden="true"><path class="blob" transform="translate(-20 -14)" d="${blob}"/>${alive(doodles[name].s, .6, 0)}</svg>`
let n = 0
const html = readFileSync(file, 'utf8').replace(/<!--pen:(\w+)(?:@([\d.]+))?-->[\s\S]*?<!--\/pen-->/g, (_, name, at) => { n++; return `<!--pen:${name}${at ? '@' + at : ''}-->${name === 'brain' ? big() : /^(one|two|three)$/.test(name) ? digit(name) : small(name, +at || 0)}<!--/pen-->` })
writeFileSync(file, html); console.log(n, 'drawings,', Math.round(html.length / 1024), 'KB')
