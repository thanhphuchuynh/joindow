'use strict'
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)]
const tag = (t, cls = '', html = '') => { const e = document.createElement(t); if (cls) e.className = cls; e.innerHTML = html; return e }
const esc = t => t.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]))
const clamp = (v, a, b) => Math.max(a, Math.min(v, Math.max(a, b)))
const inside = (r, x, y, m = 0) => x >= r.x - m && x <= r.x + r.w + m && y >= r.y - m && y <= r.y + r.h + m
const use = id => `<svg viewBox="0 0 64 64" aria-hidden="true"><use href="#${id}"/></svg>`
const PATH = {
  min: 'M3 8h10', max: 'M9.500 3H13v3.500M13 3 9.300 6.700M6.500 13H3V9.500M3 13l3.700-3.700', rest: 'M13 6.500H9.500V3M9.500 6.500 13.200 2.800M3 9.500h3.500V13M6.500 9.500 2.800 13.200',
  x: 'm4 4 8 8M12 4l-8 8', pin: 'M5.500 2.500h5l-.7 4L12 9.500H4l2.200-3zM8 9.500V14', tick: 'm3 8.500 3.200 3.200L13 5', back: 'M10 3 5 8l5 5',
  swap: 'M2.500 5.500h10M10 3l2.500 2.500L10 8M13.500 10.500h-10M6 8l-2.500 2.500L6 13', shrink: 'M13.500 6.500h-4v-4M9.500 6.500l4-4M2.500 9.500h4v4M6.500 9.500l-4 4',
  person: 'M2.500 5V4A1.500 1.500 0 0 1 4 2.500h1M11 2.500h1A1.500 1.500 0 0 1 13.500 4v1M13.500 11v1a1.500 1.500 0 0 1-1.500 1.500h-1M5 13.500H4A1.500 1.500 0 0 1 2.500 12v-1M8 7.500a1.700 1.700 0 1 0 0-3.400 1.700 1.700 0 0 0 0 3.400M4.800 11.500c.3-1.700 1.600-2.500 3.200-2.500s2.900.8 3.200 2.500',
  text: 'M2.500 5V2.500H5M11 2.500h2.500V5M13.500 11v2.500H11M5 13.500H2.500V11M5.500 6h5M5.500 8.200h5M5.500 10.400h3', cut: 'M5.800 5.600 13 12.500M5.800 10.400 13 3.500M4.300 6.300a1.900 1.900 0 1 0 0-3.800 1.900 1.900 0 0 0 0 3.800M4.300 13.500a1.900 1.900 0 1 0 0-3.800 1.900 1.900 0 0 0 0 3.800',
  gif: 'M4.500 5.500h7a1.500 1.500 0 0 1 1.500 1.500v5a1.500 1.500 0 0 1-1.500 1.500h-7A1.500 1.500 0 0 1 3 12V7a1.500 1.500 0 0 1 1.500-1.500M4.500 3.200h7M7 7.800v3.400l2.800-1.700z', docs: 'M6 5.500h6A1.500 1.500 0 0 1 13.500 7v5.500A1.500 1.500 0 0 1 12 14H7.500A1.500 1.500 0 0 1 6 12.500zM10 5.500v-2A1.500 1.500 0 0 0 8.500 2H4a1.500 1.500 0 0 0-1.500 1.500V9A1.500 1.500 0 0 0 4 10.500h2', crop: 'M4.500 1.500v10h10M1.500 4.500h10v10', hide: 'M2 8s2.300-4 6-4c1.200 0 2.200.4 3.100 1M14 8s-2.300 4-6 4c-1.200 0-2.200-.4-3.100-1M3 13 13 3', page: 'M4 2.500h5l3.500 3.500v6.500a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-9a1 1 0 0 1 1-1M9 2.500V6h3.500',
  speed: 'M3.200 12.200a6 6 0 1 1 9.600 0M8 9l2.800-3', camera: 'M3 5h2l1-1.500h4L11 5h2a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1M8 11a2.200 2.200 0 1 0 0-4.400A2.200 2.200 0 0 0 8 11', sound: 'M3 6.500v3M5.500 4.500v7M8 2.500v11M10.500 5v6M13 6.500v3', mute: 'M2.500 6.200h2L8 3.500v9L4.500 9.800h-2zM10.800 6.300l3 3.400M13.800 6.300l-3 3.400',
  list: 'm2.500 4.500 1.200 1.200L5.800 3.500M2.500 11l1.200 1.200L5.800 10M8.500 5h5M8.500 11.500h5', split: 'M3 2.500h10v4H3zM3 9.500h10v4H3z', turn: 'M4 7h7v6.500H4zM5 4.500A5 5 0 0 1 13.500 6M13.800 3.300V6.200H11', photo: 'M3 3h10a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1M2.200 11.500 6 8l3 2.700L11 9l2.800 2.500M10.500 6.200v.1',
  lock: 'M4.500 7h7A1.300 1.300 0 0 1 12.800 8.300v3.900a1.300 1.300 0 0 1-1.300 1.300h-7a1.300 1.300 0 0 1-1.300-1.300V8.300A1.300 1.300 0 0 1 4.500 7M5.300 7V5.200a2.700 2.700 0 0 1 5.400 0V7'
}
const icon = n => `<svg class="i" viewBox="0 0 16 16" aria-hidden="true"><path d="${PATH[n]}"/></svg>`

/* ---------- what's on the desktop ---------- */
const GAP = 8, RIM = 8, MENU = 32
const APPS = { notes: 'Notes', browser: 'Browser', music: 'Music', mail: 'Mail' }
const WINS = {
  trip: ['notes', 'Trip plan', `<h2>Trip plan</h2><div class="sel"><div class="ck y"><i></i>Book the hotel</div><div class="ck y"><i></i>Check the train times</div><div class="ck"><i></i>Pack the camera</div><div class="ck"><i></i>Ask Anna about dinner</div><p style="margin-top:12px">Hotel: 12 River Street<br>Gate opens at 18:45</p></div>`],
  town: ['browser', 'Old Town guide', `<div class="url">oldtown.example</div><svg class="hero"><use href="#town"/></svg><h2>Places to visit</h2><p class="sel">The river walk, the night market and the harbour are all close together. Start before sunset.</p>`],
  trains: ['browser', 'Train times', `<div class="url">trains.example</div><h2>To Old Town</h2><div class="trains sel"><b>16:10</b><span>Platform 2</span><em>On time</em><b>16:40</b><span>Platform 5</span><em>On time</em><b>17:10</b><span>Platform 2</span><em>On time</em></div>`],
  song: ['music', 'Music', `<div class="mus"><svg class="album" viewBox="0 0 150 150"><use href="#cover"/></svg><b>Evening Drive</b><p>Harbour Lights</p><div class="prog"><i></i></div></div>`],
  msg: ['mail', 'New message', `<div class="to"><span>To:</span>Anna</div><textarea aria-label="Message" placeholder="Write a message"></textarea>`]
}
const fresh = () => ({
  w: Object.fromEntries(Object.keys(WINS).map(id => [id, { f: { x: 0, y: 0, w: 300, h: 300 }, min: id === 'trains', closed: id === 'msg' }])),
  g: {}, order: [],
  saved: [{ name: 'Work', tree: { a: 'row', r: .58, x: 'msg', y: { a: 'col', r: .5, x: 'town', y: 'trip' } }, w: 900, h: 480 }, { name: 'Relax', tree: { a: 'row', r: .36, x: 'song', y: 'town' }, w: 780, h: 440 }],
  clip: [{ t: 'See you at 9:30 by the station', a: 'mail', w: '2 min ago' }, { t: 'https://oldtown.example/night-market', a: 'browser', w: '8 min ago' }, { t: 'Harbour.jpg', a: 'folder', w: '12 min ago', img: 1 }, { t: '#E5447C', a: 'browser', w: '25 min ago', col: '#E5447C' }, { t: 'Gate opens at 18:45', a: 'notes', w: '1 hour ago' }, { t: '12 River Street, Old Town', a: 'notes', w: 'yesterday', pin: 1 }],
  files: [{ n: 'Harbour.jpg', k: 'photo', s: '4.2 MB' }, { n: 'Sailing.mov', k: 'video', s: '86 MB' }, { n: 'Guide.pdf', k: 'pdf', s: '7.4 MB' }]
})
let S = fresh(), gid = 1
const stage = $('#stage'), E = { w: {}, g: {} }
const G = id => Object.keys(S.g).find(g => leaves(S.g[g].tree).includes(id))
const keyOf = id => { const g = G(id); return g ? 'g:' + g : 'w:' + id }
const shown = id => { const w = S.w[id], g = G(id); return !w.min && !w.closed && !(g && S.g[g].min) }
const plate = g => { const f = S.g[g].f; return { x: f.x - RIM, y: f.y - RIM, w: f.w + 2 * RIM, h: f.h + 2 * RIM } }
/* Room for windows once the glass, the group's controls and the Dock have theirs. */
const area = () => ({ x: RIM + 6, y: MENU + 58, w: innerWidth - 2 * RIM - 12, h: innerHeight - MENU - 58 - 96 })
const snap = () => JSON.stringify(S)
function back(s) { S = JSON.parse(s); render(); files(); if ($('#clip').classList.contains('on')) rows(); if ($('#card').classList.contains('on')) card() }

/* ---------- layouts: a tree of splits, the same as in the app ---------- */
const leaves = n => typeof n === 'string' ? [n] : [...leaves(n.x), ...leaves(n.y)]
const need = (n, a, gap = GAP) => typeof n === 'string' ? (a === 'row' ? 180 : 130) : n.a === a ? need(n.x, a) + need(n.y, a) + gap : Math.max(need(n.x, a), need(n.y, a))
function lay(n, b, gap = GAP, real = true, out = { r: {}, bars: [] }) {
  if (typeof n === 'string') { out.r[n] = b; return out }
  const row = n.a === 'row', len = row ? b.w : b.h, total = len - gap
  let f = n.eq ? (len - gap * (n.eq - 1)) / n.eq : total * n.r
  if (real) f = Math.round(clamp(f, need(n.x, n.a), total - need(n.y, n.a)))
  out.bars.push({ n, row, total, x: row ? b.x + f : b.x, y: row ? b.y : b.y + f, w: row ? gap : b.w, h: row ? b.h : gap, f })
  lay(n.x, row ? { ...b, w: f } : { ...b, h: f }, gap, real, out)
  lay(n.y, row ? { ...b, x: b.x + f + gap, w: total - f } : { ...b, y: b.y + f + gap, h: total - f }, gap, real, out)
  return out
}
const without = (n, id) => { if (typeof n === 'string') return n === id ? null : n; const x = without(n.x, id), y = without(n.y, id); return x && y ? { ...n, x, y, eq: undefined } : x || y }
const swapped = (n, a, b) => typeof n === 'string' ? (n === a ? b : n === b ? a : n) : { ...n, x: swapped(n.x, a, b), y: swapped(n.y, a, b) }
const same = (a, b) => typeof a === 'string' || typeof b === 'string' ? a === b : a.a === b.a && Math.abs(a.r - b.r) < .06 && same(a.x, b.x) && same(a.y, b.y)
const line = (ids, a) => ids.length === 1 ? ids[0] : { a, eq: ids.length, r: 1 / ids.length, x: ids[0], y: line(ids.slice(1), a) }
const split = (a, r, x, y) => ({ a, r, x, y })
function layouts(ids) {
  const [a, ...rest] = ids, half = Math.ceil(ids.length / 2)
  if (ids.length === 2) return { 'Halves': line(ids, 'row'), 'Wide left': split('row', .64, ...ids), 'Wide right': split('row', .36, ...ids), 'Top and bottom': line(ids, 'col') }
  if (ids.length === 3) return { 'One large': split('row', .6, a, line(rest, 'col')), 'Columns': line(ids, 'row'), 'Rows': line(ids, 'col'), 'Wide top': split('col', .55, a, line(rest, 'row')) }
  return { 'Grid': split('col', .5, line(ids.slice(0, half), 'row'), line(ids.slice(half), 'row')), 'One large': split('row', .58, a, line(rest, 'col')), 'Columns': line(ids, 'row') }
}
function map(tree) {
  const { r } = lay(tree, { x: 0, y: 0, w: 880, h: 560 }, 34, false)
  return '<span class="map">' + Object.entries(r).map(([id, b]) => `<i style="left:${b.x / 8.8}%;top:${b.y / 5.6}%;width:${b.w / 8.8}%;height:${b.h / 5.6}%">${use(WINS[id][0])}</i>`).join('') + '</span>'
}

/* ---------- drawing ---------- */
function makeWin(id) {
  const [app, title, body] = WINS[id], e = tag('section', 'win', `<div class="tb"><div class="lights">${[['Close', 'x'], ['Minimise', 'min'], ['Fill the screen', 'max']].map(([t, i]) => `<button aria-label="${t} ${title}"><svg viewBox="0 0 12 12"><path d="${{ x: 'm4 4 4 4M8 4 4 8', min: 'M3.300 6h5.400', max: 'M4 8V5.500L6.500 8zM8 4v2.500L5.500 4z' }[i]}"/></svg></button>`).join('')}</div><span>${title}</span></div><div class="bd">${body}</div>`)
  e.dataset.w = id; e.setAttribute('aria-label', APPS[app] + ', ' + title)
  e.addEventListener('pointerdown', () => front(keyOf(id)))
  $('.tb', e).onpointerdown = v => titleDown(v, id)
  $('.tb', e).ondblclick = v => { if (!v.target.closest('.lights')) zoom(id) }
  $$('.lights button', e).forEach((b, i) => b.onclick = () => [closeWin, minOne, zoom][i](id))
  stage.append(e); return e
}
function makePlate(g) {
  const p = tag('div', 'plate glass', ['l', 'r', 't', 'b', 'tl', 'tr', 'bl', 'br'].map(k => `<u class="e-${k}" data-e="${k}"></u>`).join(''))
  p.dataset.g = g; stage.append(p)
  p.onpointerdown = e => { if (e.target.dataset.e) edgeDrag(e, g, e.target.dataset.e) }
  return { p, bars: [] }
}
const put = (e, b) => { const s = e.style; s.left = b.x + 'px'; s.top = b.y + 'px'; s.width = b.w + 'px'; s.height = b.h + 'px' }
/* Sends something into its place in the Dock, or lets it fade if it was closed. */
function away(e, box, whole, key) {
  if (e.classList.contains('gone')) return
  const t = key && $(`#dock [data-k="${key}"]`), s = e.style
  s.transformOrigin = `${whole.x + whole.w / 2 - box.x}px ${whole.y + whole.h / 2 - box.y}px`
  if (t) { const r = t.getBoundingClientRect(); s.translate = `${r.x + r.width / 2 - whole.x - whole.w / 2}px ${r.y + r.height / 2 - whole.y - whole.h / 2}px`; s.scale = r.width / whole.w } else { s.translate = 'none'; s.scale = .9 }
  e.classList.add('gone'); e.inert = true
}
function here(e) { if (!e.classList.contains('gone')) return; void e.offsetWidth; e.classList.remove('gone'); e.inert = false; e.style.translate = e.style.scale = '' }
function render(anim = true) {
  stage.classList.toggle('anim', anim); document.body.classList.toggle('anim', anim)
  const top = S.order.filter(k => k[0] === 'g' ? !S.g[k.slice(2)]?.min : shown(k.slice(2))).at(-1)
  dock()
  for (const g in E.g) if (!S.g[g]) { const { p, bars } = E.g[g]; delete E.g[g]; p.classList.add('gone'); bars.forEach(b => b.remove()); setTimeout(() => p.remove(), 350) }
  for (const g in S.g) {
    const o = S.g[g], el = E.g[g] ??= makePlate(g), { r, bars } = lay(o.tree, o.f), z = 10 + S.order.indexOf('g:' + g) * 8, box = plate(g)
    for (const id in r) S.w[id].f = r[id]
    put(el.p, box); el.p.style.zIndex = z
    o.min ? away(el.p, box, box, 'g:' + g) : here(el.p)
    while (el.bars.length > bars.length) el.bars.pop().remove()
    bars.forEach((b, i) => {
      if (!el.bars[i]) { const e = tag('div'); e.dataset.g = g; e.onpointerdown = v => gapDrag(v, g, i); e.ondblclick = () => { const n = lay(S.g[g].tree, S.g[g].f).bars[i].n; n.r = .5; n.eq = undefined; render() }; stage.append(e); el.bars[i] = e }
      const e = el.bars[i]; e.className = `gap ${b.row ? 'row' : 'col'}${o.min ? ' gone' : ''}${e.classList.contains('held') ? ' held' : ''}`
      put(e, b.row ? { ...b, x: b.x - 3, w: b.w + 6 } : { ...b, y: b.y - 3, h: b.h + 6 }); e.style.zIndex = z + 2
    })
  }
  for (const id in S.w) {
    const w = S.w[id], e = E.w[id] ??= makeWin(id), g = G(id), k = keyOf(id)
    if (!e.classList.contains('lift')) { put(e, w.f); e.style.zIndex = 11 + S.order.indexOf(k) * 8 }
    e.dataset.g = g || ''; e.classList.toggle('free', !g); e.classList.toggle('front', k === top)
    g && S.g[g].min ? away(e, w.f, plate(g), 'g:' + g) : w.min ? away(e, w.f, w.f, 'w:' + id) : w.closed ? away(e, w.f, w.f) : here(e)
  }
  placeCtl()
}
function front(k) { if (S.order.at(-1) === k) return; S.order = [...S.order.filter(v => v !== k), k]; render(false) }

/* ---------- one drag at a time; Shift can be pressed or let go at any moment ---------- */
let dragging = false, mouse = { x: 0, y: 0 }
function track(e, move, up) {
  if (e.button) return; e.preventDefault(); document.activeElement?.blur?.(); shut(); dragging = true
  let x = e.clientX, y = e.clientY, sh = e.shiftKey, moved = false
  const m = v => { x = v.clientX; y = v.clientY; sh = v.shiftKey; if (!moved && Math.hypot(x - e.clientX, y - e.clientY) < 3) return; if (!moved) hush(); moved = true; move(x, y, sh) }
  const k = v => { if (v.key === 'Escape') return end(true); if (v.key === 'Shift') { sh = v.type === 'keydown'; if (moved) move(x, y, sh) } }
  const end = c => { ['pointermove', 'pointerup', 'pointercancel', 'keydown', 'keyup', 'blur'].forEach((n, i) => removeEventListener(n, [m, u, c1, k, k, c1][i])); dragging = false; tip(); up(x, y, sh, c, moved) }
  const u = () => end(false), c1 = () => end(true)
  addEventListener('pointermove', m); addEventListener('pointerup', u); addEventListener('pointercancel', c1); addEventListener('keydown', k); addEventListener('keyup', k); addEventListener('blur', c1)
}
function tip(t, x, y, go) { const e = $('#tip'); e.classList.toggle('on', !!t); if (!t) return; e.textContent = t; e.classList.toggle('go', !!go); e.style.left = Math.min(x + 18, innerWidth - e.offsetWidth - 10) + 'px'; e.style.top = Math.min(y + 20, innerHeight - 44) + 'px' }

function titleDown(e, id) {
  if (e.target.closest('.lights')) return
  front(keyOf(id)); G(id) ? memberDrag(e, id) : freeDrag(e, id)
}
const keepIn = f => { const a = area(); f.y = clamp(f.y, MENU + 6, innerHeight - 60); f.x = clamp(f.x, 60 - f.w, innerWidth - 60); return f }
const keepGroup = g => { const o = S.g[g], a = area(), p = o.f; p.w = Math.min(Math.max(p.w, need(o.tree, 'row')), a.w); p.h = Math.min(Math.max(p.h, need(o.tree, 'col')), a.h); p.x = clamp(p.x, a.x, innerWidth - p.w - RIM - 6); p.y = clamp(p.y, a.y, innerHeight - p.h - RIM - 6) }
function moveGroup(e, g, done) {
  const s = snap(), f = { ...S.g[g].f }
  track(e, (x, y) => { const o = S.g[g]; o.restore = null; o.f.x = f.x + x - e.clientX; o.f.y = Math.max(MENU + 14, f.y + y - e.clientY); render(false) }, (x, y, sh, c, moved) => { if (c) return back(s); if (moved) { keepGroup(g); render(); did('control') } })
}

/* A window in a group: moves the whole group, or with Shift, lifts out of it. */
function memberDrag(e, id) {
  const before = snap(), el = E.w[id], slot = $('.slot') || stage.appendChild(tag('div', 'slot'))
  let g = G(id), o = { x: e.clientX, y: e.clientY }, f = { ...S.g[g].f }, r = { ...S.w[id].f }, lifted = false, target = null, free = null
  const drop = () => { lifted = false; target = null; el.classList.remove('lift'); el.style.transformOrigin = ''; slot.className = 'slot' }
  track(e, (x, y, sh) => {
    if (free) return free.move(x, y, sh)
    if (!sh) {
      if (lifted) { drop(); o = { x, y }; f = { ...S.g[g].f }; render(); return tip() }
      S.g[g].restore = null; S.g[g].f.x = f.x + x - o.x; S.g[g].f.y = Math.max(MENU + 14, f.y + y - o.y); return render(false)
    }
    if (!lifted) { r = { ...S.w[id].f }; o = { x, y }; lifted = true; el.style.transformOrigin = `${x - r.x}px ${y - r.y}px`; el.style.zIndex = 3000; el.classList.add('lift') }
    if (!inside(plate(g), x, y, 26)) {
      drop(); takeOut(id); const w = S.w[id], k = clamp((o.x - r.x) / r.w, .1, .9); w.f = { ...r, w: Math.min(r.w, 420), h: Math.min(r.h, 380) }; w.f.x = x - w.f.w * k; w.f.y = y - (o.y - r.y); g = null; render(); setTimeout(() => dragging && render(false), 60)
      free = freeMove(id, x, y, true); return free.move(x, y, sh)
    }
    el.style.left = r.x + x - o.x + 'px'; el.style.top = r.y + y - o.y + 'px'
    target = leaves(S.g[g].tree).find(v => v !== id && inside(S.w[v].f, x, y)) || null
    slot.className = 'slot on' + (target ? ' swap' : ''); put(slot, target ? S.w[target].f : r); slot.style.zIndex = 2990
    tip(target ? 'Let go to swap' : 'Drop on a window to swap, or drag outside', x, y, target)
  }, (x, y, sh, c, moved) => {
    if (free) return free.up(c, before)
    const t = target; drop(); if (c) return back(before)
    if (t) { S.g[g].tree = swapped(S.g[g].tree, id, t); render(); toast(`Swapped ${name(id)} and ${name(t)}`, before); did('swap') } else { if (moved && g) keepGroup(g); render() }
  })
}
const name = id => APPS[WINS[id][0]]
function takeOut(id) {
  const g = G(id); if (!g) return
  const o = S.g[g], rest = without(o.tree, id), at = S.order.indexOf('g:' + g)
  if (typeof rest === 'string') { delete S.g[g]; S.order.splice(at, 1, 'w:' + rest) } else { o.tree = rest; o.lay = null }
  S.order.push('w:' + id)
}

function freeDrag(e, id) { const s = snap(), f = freeMove(id, e.clientX, e.clientY); track(e, f.move, (x, y, sh, c, moved) => moved || c ? f.up(c, s) : 0) }
/* Moving a free window. With Shift, glass reaches out to whatever is near. */
function freeMove(id, x0, y0, taken) {
  const w = S.w[id], s = { ...w.f }; let meet = null, clear = !taken; w.restore = null
  return {
    move(x, y, sh) {
      w.f = { ...s, x: s.x + x - x0, y: Math.max(MENU + 2, s.y + y - y0) }
      meet = null; let best = 0
      if (sh) for (const k of [...S.order].reverse()) {
        if (k === 'w:' + id) continue
        const v = k.slice(2), isG = k[0] === 'g'; if (isG ? S.g[v].min : !shown(v)) continue
        const m = meeting(w.f, isG ? S.g[v].f : S.w[v].f); if (m && m.t > best) { best = m.t; meet = { ...m, k, f: isG ? S.g[v].f : S.w[v].f } }
      }
      if (!meet) clear = true; else if (!clear) meet = null
      liquid(meet, w.f); render(false)
      const on = meet?.t >= TOUCH
      tip(sh ? on ? 'Let go to join' : meet ? 'A little closer' : taken ? 'Let go to take it out' : 'Bring it beside a window to join' : '', x, y, on)
    },
    up(c, before) { liquid(); if (c) return back(before); if (meet?.t >= TOUCH) return join(id, meet, before); keepIn(w.f); render(); if (taken) toast(`${name(id)} is out of the group`, before) }
  }
}
function join(id, m, before) {
  const add = S.w[id].f, row = m.e === 'l' || m.e === 'r', first = m.e === 'l' || m.e === 't', isG = m.k[0] === 'g', key = m.k.slice(2), t = { ...m.f }
  const own = row ? t.w : t.h, extra = row ? add.w : add.h, tree = isG ? S.g[key].tree : key
  if (row) { t.w += extra + GAP; if (first) t.x -= extra + GAP } else { t.h += extra + GAP; if (first) t.y -= extra + GAP }
  const n = split(row ? 'row' : 'col', (first ? extra : own) / (own + extra), first ? id : tree, first ? tree : id), g = isG ? key : String(gid++)
  if (need(n, 'row') > area().w || need(n, 'col') > area().h) { render(); return toast('There isn’t enough room to join another window') }
  S.g[g] = { ...(S.g[g] || {}), tree: n, f: t, restore: null, lay: null, min: false }
  S.order = [...S.order.filter(k => k !== m.k && k !== 'w:' + id), 'g:' + g]
  keepGroup(g); render(); toast('Joined', before); did('join')
}

/* ---------- the glass that stretches between two windows ---------- */
const REACH = 96, TOUCH = .45
function meeting(m, s) {
  const across = Math.min(m.y + m.h, s.y + s.h) - Math.max(m.y, s.y), along = Math.min(m.x + m.w, s.x + s.w) - Math.max(m.x, s.x), c = []
  if (across > Math.max(70, Math.min(m.h, s.h) * .35)) c.push(['r', m.x - s.x - s.w], ['l', s.x - m.x - m.w])
  if (along > Math.max(70, Math.min(m.w, s.w) * .35)) c.push(['b', m.y - s.y - s.h], ['t', s.y - m.y - m.h])
  const [e, d] = c.filter(v => v[1] > -46 && v[1] < REACH).sort((a, b) => Math.abs(a[1]) - Math.abs(b[1]))[0] || []
  return e && { e, t: clamp(1 - Math.max(0, d - GAP) / (REACH - GAP), 0, 1) }
}
function liquid(meet, moving) {
  let L = $('#liquid'); if (!L) { L = tag('div', '', '<div></div><svg><g filter="url(#rimf)" fill="#fff" fill-opacity=".85"><rect/><rect/><path/></g></svg>'); L.id = 'liquid'; stage.append(L) }
  L.classList.toggle('on', !!meet); if (!meet) return
  const M = 60, a = meet.f, b = moving, x = Math.min(a.x, b.x) - M, y = Math.min(a.y, b.y) - M, w = Math.max(a.x + a.w, b.x + b.w) + M - x, h = Math.max(a.y + a.h, b.y + b.h) + M - y
  put(L, { x, y, w, h }); L.style.zIndex = 9 + Math.min(...[meet.k, 'w:'].map(k => S.order.indexOf(k)).filter(i => i >= 0)) * 8
  const side = meet.e === 'l' || meet.e === 'r', grow = f => ({ x: f.x - x - RIM, y: f.y - y - RIM, w: f.w + 2 * RIM, h: f.h + 2 * RIM }), A = grow(a), B = grow(b), turn = f => side ? f : { x: f.y, y: f.x, w: f.h, h: f.w }
  const p = turn(A), q = turn(B), [l, r] = p.x + p.w / 2 < q.x + q.w / 2 ? [p, q] : [q, p], x0 = l.x + l.w - 2, x1 = r.x + 2, gap = x1 - x0, y0 = Math.max(p.y, q.y), y1 = Math.min(p.y + p.h, q.y + q.h), m = (y0 + y1) / 2, room = Math.max(0, (y1 - y0) / 2 - 24)
  const P = (...n) => { let o = ''; for (let i = 0; i < n.length; i += 2) o += side ? `${n[i]} ${n[i + 1]} ` : `${n[i + 1]} ${n[i]} `; return o }
  let d = ''
  if (gap > 4 && room > 8) {
    const t = meet.t, base = Math.min(room, 46 + 150 * t)
    if (t < TOUCH) { const out = gap / 2 * (t / TOUCH) ** 1.6; for (const [X, o, v] of [[x0, out, base], [x1, -out, -base]]) d += `M${P(X, m - v)}C${P(X, m - v * .45, X + o, m - v * .4, X + o, m)}C${P(X + o, m + v * .4, X, m + v * .45, X, m + v)}Z` }
    else { const k = (t - TOUCH) / (1 - TOUCH), wa = Math.min(base * .94, 7 + (base - 7) * k), mid = (x0 + x1) / 2; d = `M${P(x0, m - base)}C${P(x0, m - wa, x0 + gap * .2, m - wa, mid, m - wa)}C${P(x1 - gap * .2, m - wa, x1, m - wa, x1, m - base)}L${P(x1, m + base)}C${P(x1, m + wa, x1 - gap * .2, m + wa, mid, m + wa)}C${P(x0 + gap * .2, m + wa, x0, m + wa, x0, m + base)}Z` }
  }
  const s = $('g', L); [A, B].forEach((f, i) => { const e = s.children[i]; for (const [n, v] of [['x', f.x], ['y', f.y], ['width', f.w], ['height', f.h], ['rx', 24]]) e.setAttribute(n, v) }); s.children[2].setAttribute('d', d)
  // One outline, all drawn the same way round: browsers only cut blurred glass to shape along a single path.
  const R = 24, box = f => { const g = turn(f), X = g.x + g.w, Y = g.y + g.h, K = .448 * R; return `M${P(g.x + R, g.y)}L${P(X - R, g.y)}C${P(X - K, g.y, X, g.y + K, X, g.y + R)}L${P(X, Y - R)}C${P(X, Y - K, X - K, Y, X - R, Y)}L${P(g.x + R, Y)}C${P(g.x + K, Y, g.x, Y - K, g.x, Y - R)}L${P(g.x, g.y + R)}C${P(g.x, g.y + K, g.x + K, g.y, g.x + R, g.y)}Z` }
  const cut = `path("${box(A)}${box(B)}${d}")`; L.firstChild.style.clipPath = L.firstChild.style.webkitClipPath = cut
}

/* ---------- resizing ---------- */
function gapDrag(e, g, i) {
  front('g:' + g); const s = snap(), b = lay(S.g[g].tree, S.g[g].f).bars[i], el = E.g[g].bars[i]; el.classList.add('held')
  track(e, (x, y) => { const n = lay(S.g[g].tree, S.g[g].f).bars[i].n; n.eq = undefined; n.r = clamp(b.f + (b.row ? x - e.clientX : y - e.clientY), need(n.x, n.a), b.total - need(n.y, n.a)) / b.total; S.g[g].lay = null; render(false) }, (x, y, sh, c) => { el.classList.remove('held'); c ? back(s) : render() })
}
function edgeDrag(e, g, k) {
  front('g:' + g); const s = snap(), f = { ...S.g[g].f }, a = area(), W = need(S.g[g].tree, 'row'), H = need(S.g[g].tree, 'col')
  track(e, (x, y) => {
    const dx = x - e.clientX, dy = y - e.clientY, o = S.g[g].f; S.g[g].restore = null
    if (k.includes('l')) { o.x = clamp(f.x + dx, a.x, f.x + f.w - W); o.w = f.x + f.w - o.x } if (k.includes('r')) o.w = clamp(f.w + dx, W, a.x + a.w - f.x)
    if (k.includes('t')) { o.y = clamp(f.y + dy, a.y, f.y + f.h - H); o.h = f.y + f.h - o.y } if (k.includes('b')) o.h = clamp(f.h + dy, H, innerHeight - RIM - 6 - f.y)
    render(false)
  }, (x, y, sh, c) => c ? back(s) : did('control'))
}
function fill(g) { const o = S.g[g]; if (o.restore) { o.f = o.restore; o.restore = null; keepGroup(g) } else { o.restore = { ...o.f }; o.f = { ...area() } } front('g:' + g); render(); did('control') }
function zoom(id) { const g = G(id); if (g) return fill(g); const w = S.w[id]; if (w.restore) { w.f = w.restore; w.restore = null } else { const a = area(); w.restore = { ...w.f }; w.f = { x: 8, y: MENU + 8, w: innerWidth - 16, h: a.y + a.h - MENU } } render() }

/* ---------- opening, closing and minimising ---------- */
function minOne(id) { const s = snap(), g = G(id); if (g) takeOut(id); S.w[id].min = true; render(); if (g) toast(`${name(id)} left the group`, s) }
function closeWin(id) { const s = snap(), g = G(id); if (g) takeOut(id); S.w[id].closed = true; S.w[id].min = false; render(); if (g) toast(`${name(id)} left the group`, s) }
function minGroup(g) { S.g[g].min = true; ctlHide(true); render(); did('control') }
function openWin(id) {
  const w = S.w[id], g = G(id), was = shown(id); if (g) S.g[g].min = false; w.min = w.closed = false
  if (!was && !g) keepIn(w.f)
  const k = keyOf(id); if (!S.order.includes(k)) S.order.push(k); S.order = [...S.order.filter(v => v !== k), k]; render()
}
function openSaved(v) {
  leaves(v.tree).forEach(id => { takeOut(id); Object.assign(S.w[id], { min: false, closed: false, restore: null }); S.order = S.order.filter(k => k !== 'w:' + id) })
  const g = String(gid++), a = area(), w = Math.min(v.w, a.w), h = Math.min(v.h, a.h)
  S.g[g] = { tree: structuredClone(v.tree), f: { x: Math.round(a.x + (a.w - w) / 2), y: Math.round(a.y + (a.h - h) / 2.6), w, h }, lay: null }; S.order.push('g:' + g); keepGroup(g); render()
}

/* ---------- the group's controls ---------- */
let ctlG = null, ctlT = null
const ctl = $('#ctl')
ctl.innerHTML = `<button class="rb" data-a="min" aria-label="Minimise group" title="Minimise">${icon('min')}</button><button class="rb" data-a="fill"></button><span class="grip"></span><button class="rb t" data-a="lay">Layout</button><button class="rb t" data-a="save">Save</button><button class="rb t" data-a="sep">Separate</button>`
function placeCtl() {
  if (!ctlG) return; if (!S.g[ctlG] || S.g[ctlG].min) return ctlHide(true)
  const p = plate(ctlG), full = !!S.g[ctlG].restore, b = $('[data-a=fill]', ctl); if (b.dataset.f !== String(full)) { b.dataset.f = full; b.innerHTML = icon(full ? 'rest' : 'max'); b.title = full ? 'Back to its size' : 'Fill the screen'; b.setAttribute('aria-label', b.title) }
  ctl.style.left = clamp(p.x + p.w / 2 - ctl.offsetWidth / 2, 6, innerWidth - ctl.offsetWidth - 6) + 'px'; ctl.style.top = Math.max(MENU + 2, p.y - 46) + 'px'
}
function ctlShow(g) { clearTimeout(ctlT); ctlT = null; if (ctlG !== g) { ctlG = g; ctl.style.transition = 'none'; placeCtl(); void ctl.offsetWidth; ctl.style.transition = '' } placeCtl(); ctl.classList.add('on') }
function ctlHide(now) { clearTimeout(ctlT); ctlT = null; const f = () => { ctl.classList.remove('on'); ctlG = null; shut('#card', '#clip', '#edit') }; now ? f() : ctlT = setTimeout(f, 220) }
addEventListener('pointermove', e => {
  mouse = { x: e.clientX, y: e.clientY }; if (dragging) return
  const t = e.target.closest ? e.target : document.body
  if (t.closest('#ctl,#lay,#save') || $('#lay.on,#save.on')) { clearTimeout(ctlT); ctlT = null; return }
  const over = t.closest('.win,.plate,.gap,.pop,#dock,.g,#menu,.file'), g = S.order.filter(k => k[0] === 'g' && !S.g[k.slice(2)].min).map(k => k.slice(2)).reverse().find(g => { const p = plate(g); return e.clientX > p.x && e.clientX < p.x + p.w && e.clientY > p.y - 52 && e.clientY < p.y + RIM + 40 && (!over || over.dataset.g === g) })
  if (g) ctlShow(g); else if (ctl.classList.contains('on') && !ctlT) ctlHide()
})
ctl.onfocusin = () => { if (ctlG) ctlShow(ctlG) }
ctl.onpointerdown = e => { if (!e.target.closest('button')) { front('g:' + ctlG); moveGroup(e, ctlG) } }
ctl.ondblclick = e => { if (!e.target.closest('button')) fill(ctlG) }
ctl.onclick = e => {
  const b = e.target.closest('button'), g = ctlG; if (!b) return; front('g:' + g)
  const a = b.dataset.a; if (a === 'min') minGroup(g); if (a === 'fill') fill(g); if (a === 'lay') layCard(g, b); if (a === 'save') saveCard(g, b)
  if (a === 'sep') { const s = snap(), ids = leaves(S.g[g].tree); delete S.g[g]; S.order = S.order.filter(k => k !== 'g:' + g).concat(ids.map(i => 'w:' + i)); const m = (ids.length - 1) / 2; ids.forEach((i, n) => { const f = S.w[i].f; f.x += (n - m) * 28; f.y += (n - m) * 14; f.w -= 14; keepIn(f) }); ctlHide(true); render(); toast('Separated', s) }
}

/* ---------- cards ---------- */
const POPS = ['#lay', '#save', '#card', '#clip', '#edit', '#peek']
function shut(...keep) { POPS.forEach(p => { if (!keep.includes(p)) $(p).classList.remove('on') }); $$('#ctl .rb.on,#app.on').forEach(b => { if (!keep.length) b.classList.remove('on') }); if (!keep.includes('#peek')) $('#dock').classList.remove('pk') }
function pop(p, x, y, ox, oy) { const e = $(p); shut(p); hush(); e.style.left = clamp(x, 10, innerWidth - e.offsetWidth - 10) + 'px'; e.style.top = clamp(y, MENU + 6, innerHeight - e.offsetHeight - 10) + 'px'; const r = { x: parseFloat(e.style.left), y: parseFloat(e.style.top) }; e.style.transformOrigin = `${ox - r.x}px ${oy - r.y}px`; e.classList.add('on') }
const below = (p, b) => { const r = b.getBoundingClientRect(), w = $(p).offsetWidth; $$('#ctl .rb').forEach(v => v.classList.remove('on')); pop(p, r.x + r.width / 2 - w / 2, r.bottom + 13, r.x + r.width / 2, r.y + r.height / 2); b.classList.add('on') }
addEventListener('pointerdown', e => { if (!e.target.closest('.pop,#ctl,#app,.g,#toast')) shut() })
addEventListener('keydown', e => { if (e.key === 'Escape' && !dragging) { const c = $('#clip.on'); shut(); if (c) refocus() } })

function layCard(g, b) {
  if ($('#lay.on')) return shut()
  const e = $('#lay'), all = layouts(leaves(S.g[g].tree)); e.innerHTML = '<div class="pics"></div>'
  for (const n in all) { const p = tag('button', 'pic' + (same(S.g[g].tree, all[n]) ? ' on' : ''), map(all[n]) + n); p.onclick = () => { S.g[g].tree = structuredClone(all[n]); S.g[g].lay = n; keepGroup(g); render(); $$('.pic', e).forEach(v => v.classList.toggle('on', v === p)); did('layout') }; e.firstChild.append(p) }
  below('#lay', b)
}
function saveCard(g, b) {
  if ($('#save.on')) return shut()
  const e = $('#save'), ids = leaves(S.g[g].tree); e.innerHTML = '<form><input class="fld" aria-label="Group name" maxlength="28"><button class="rb blue">Save</button></form>'
  const i = $('input', e); i.value = [...new Set(ids.map(name))].join(', ').replace(/, ([^,]*)$/, ' and $1').slice(0, 28)
  $('form', e).onsubmit = v => { v.preventDefault(); const s = snap(), n = i.value.trim() || 'My group', f = S.g[g].f; S.saved = S.saved.filter(x => x.name !== n).concat({ name: n, tree: structuredClone(S.g[g].tree), w: f.w, h: f.h }); shut(); toast(`Saved “${n}”`, s); $('#app').classList.add('on'); setTimeout(() => $('#card.on') || $('#app').classList.remove('on'), 1200); did('save') }
  below('#save', b); i.focus(); i.select()
}
function card() {
  const e = $('#card'); e.innerHTML = '<div class="me"><img src="icon.svg" alt="">Joindow</div><h3>Saved groups</h3>' + (S.saved.length ? '' : '<p class="none">Point at the top of a group and click Save to keep it here.</p>')
  S.saved.forEach(v => { const ids = leaves(v.tree), r = tag('div', 'sv', `<button>${map(v.tree)}<span><strong>${esc(v.name)}</strong><small>${ids.map(name).join(', ')}</small></span></button><button class="xb" aria-label="Delete ${esc(v.name)}" title="Delete">${icon('x')}</button>`); r.children[0].onclick = () => { shut(); openSaved(v) }; r.children[1].onclick = () => { const s = snap(); S.saved = S.saved.filter(x => x !== v); card(); toast(`Deleted “${v.name}”`, s) }; e.append(r) })
  e.append(tag('div', 'keys', '<span>Join or swap windows</span><kbd>⇧ drag</kbd><span>See an app’s windows</span><kbd>⇧ point at Dock</kbd><span>Edit a file</span><kbd>⇧ twice on it</kbd><span>Clipboard</span><kbd>⇧ twice elsewhere</kbd>'))
}
$('#app').onclick = () => { if ($('#card.on')) return shut(); card(); const r = $('#app').getBoundingClientRect(); pop('#card', r.right - 270, MENU + 8, r.x + r.width / 2, 10); $('#app').classList.add('on') }

/* ---------- Dock ---------- */
function thumb(id, W, H) {
  const f = S.w[id].f, k = Math.min(W / f.w, H / f.h), b = tag('div', 'thumb'), c = (E.w[id] ??= makeWin(id)).cloneNode(true)
  b.style.cssText = `width:${f.w * k}px;height:${f.h * k}px`; c.className = 'win front'; c.style.cssText = `left:0;top:0;width:${f.w}px;height:${f.h}px;transform:scale(${k});transform-origin:0 0`; c.removeAttribute('data-w'); c.removeAttribute('data-g'); c.inert = true
  const t = $('textarea', c); if (t) t.value = $('textarea', E.w[id]).value; b.append(c); return b
}
function groupThumb(g, W, H) {
  const o = S.g[g], p = { w: o.f.w + 40, h: o.f.h + 40 }, k = Math.min(W / p.w, H / p.h), b = tag('div', 'gt'), { r } = lay(o.tree, { x: 20, y: 20, w: o.f.w, h: o.f.h }); b.style.cssText = `width:${p.w * k}px;height:${p.h * k}px`
  for (const id in r) { S.w[id].f = { ...r[id], x: r[id].x - 20 + o.f.x, y: r[id].y - 20 + o.f.y }; const t = thumb(id, r[id].w * k, r[id].h * k); t.style.left = r[id].x * k + 'px'; t.style.top = r[id].y * k + 'px'; b.append(t) } return b
}
let tilesKey = '', over = null, peekT
const dockEl = $('#dock'), of = a => Object.keys(WINS).filter(id => WINS[id][0] === a && !S.w[id].closed)
function dock() {
  if (!dockEl.children.length) {
    for (const a in APPS) { const b = tag('button', 'ap', use(a) + `<span class="lb glass">${APPS[a]}</span>`); b.dataset.app = a; b.setAttribute('aria-label', APPS[a]); dockEl.append(b); b.onclick = () => { shut(); const ids = Object.keys(WINS).filter(i => WINS[i][0] === a), v = ids.filter(shown); if (v.length) front(keyOf(v[0])); else openWin(ids.find(i => S.w[i].min) || ids[0]) }; b.onpointerenter = e => { over = a; clearTimeout(peekT); if (e.shiftKey) peek(a); else if ($('#peek.on')) peek(a) }; b.onpointerleave = () => { over = null; peekHide() } }
    dockEl.append(tag('span', 'ln')); const t = tag('div'); t.id = 'tiles'; dockEl.append(t)
  }
  $$('.ap', dockEl).forEach(b => b.classList.toggle('run', of(b.dataset.app).length > 0))
  const list = [...Object.keys(S.g).filter(g => S.g[g].min).map(g => 'g:' + g), ...Object.keys(S.w).filter(id => S.w[id].min).map(id => 'w:' + id)], T = $('#tiles')
  if (list.join() === tilesKey) return; tilesKey = list.join()
  $$('.tl', T).forEach(e => { if (!list.includes(e.dataset.k)) e.remove() })
  list.forEach(k => { if ($(`[data-k="${k}"]`, T)) return; const v = k.slice(2), isG = k[0] === 'g', label = isG ? leaves(S.g[v].tree).map(name).join(', ') : WINS[v][1], b = tag('button', 'tl'); b.dataset.k = k; b.setAttribute('aria-label', 'Open ' + label); b.append(isG ? groupThumb(v, 92, 48) : thumb(v, 66, 46), tag('span', 'lb glass', label)); b.onclick = () => { isG ? openWin(leaves(S.g[v].tree)[0]) : openWin(v) }; T.append(b) })
}
/* Hold Shift and point at an app. The card stays while the mouse is on it, so Shift can be let go. */
function peek(a) {
  const e = $('#peek'), ids = of(a), b = $(`[data-app=${a}]`).getBoundingClientRect(), r = tag('div', 'rw'); e.replaceChildren(r)
  if (!ids.length) r.append(tag('p', 'none', `${APPS[a]} has no open windows`))
  ids.forEach(id => { const g = G(id), t = tag('div', 'pt'), m = tag('button', '', `<div class="bx"></div><strong>${WINS[id][1]}</strong><small>${S.w[id].min || g && S.g[g].min ? 'In the Dock' : g ? 'In a group' : 'Open'}</small>`), c = tag('button', 'cl', icon('x')); c.setAttribute('aria-label', 'Close ' + WINS[id][1]); c.title = 'Close window'; $('.bx', m).append(thumb(id, 188, 118)); m.onclick = () => { shut(); openWin(id); did('dock') }; c.onclick = () => { closeWin(id); of(a).length ? peek(a) : shut() }; t.append(m, c); r.append(t) })
  shut('#peek'); hush(); e.style.left = clamp(b.x + b.width / 2, e.offsetWidth / 2 + 10, innerWidth - e.offsetWidth / 2 - 10) + 'px'; e.classList.add('on'); dockEl.classList.add('pk'); if (ids.length) did('dock')
}
function peekHide() { clearTimeout(peekT); peekT = setTimeout(() => { $('#peek').classList.remove('on'); dockEl.classList.remove('pk') }, 200) }
$('#peek').onpointerenter = () => clearTimeout(peekT); $('#peek').onpointerleave = peekHide

/* ---------- Shift twice, with nothing in between: on a file it edits, anywhere else it's the clipboard ---------- */
let tapped = 0, clean = false, tabbed = false
addEventListener('pointermove', () => tabbed = false, true)
addEventListener('keydown', e => { if (e.key === 'Tab') tabbed = true; if (e.key !== 'Shift') { clean = false; tapped = 0 } else if (!e.repeat) { clean = true; if (over && !dragging) peek(over) } }, true)
addEventListener('pointerdown', () => { clean = false; tapped = 0 }, true)
addEventListener('keyup', e => { if (e.key !== 'Shift' || !clean || dragging || over) return; const n = performance.now(), two = n - tapped < 420; tapped = two ? 0 : n; if (two) twice() }, true)
/* The same press closes whichever card is open. */
function twice() {
  if ($('#edit.on')) return shut(); if ($('#clip.on')) return clip()
  const f = (tabbed ? document.activeElement : document.elementFromPoint(mouse.x, mouse.y))?.closest('.file'); f && DO[S.files.find(v => v.n === f.dataset.n)?.k] ? edit(f.dataset.n) : clip()
}

/* ---------- clipboard ---------- */
let sel = 0, field = null
const found = () => { const q = ($('#clip input')?.value || '').trim().toLowerCase(); return [...S.clip.filter(i => i.pin), ...S.clip.filter(i => !i.pin)].filter(i => (i.t + ' ' + (APPS[i.a] || 'Finder')).toLowerCase().includes(q)) }
const refocus = () => { if (field?.isConnected) field.focus() }
function clip() {
  const e = $('#clip'); if (e.classList.contains('on')) { shut(); return refocus() }
  const a = document.activeElement; field = a?.tagName === 'TEXTAREA' ? a : null; sel = 0
  e.innerHTML = `<input class="fld" aria-label="Search what you copied" placeholder="Search what you copied" autocomplete="off" spellcheck="false"><div class="ls" role="listbox"></div><div class="ft"><span>↑↓ Choose</span><span>↩ ${field ? 'Paste' : 'Copy'}</span><button class="rb t">Clear</button></div>`
  const i = $('input', e); i.oninput = () => { sel = 0; rows() }
  i.onkeydown = v => { const n = found().length; if (v.key === 'ArrowDown' || v.key === 'ArrowUp') { v.preventDefault(); if (n) sel = (sel + (v.key === 'ArrowDown' ? 1 : n - 1)) % n; rows(true) } if (v.key === 'Enter') { v.preventDefault(); const it = found()[sel]; it && paste(it) } }
  $('.ft button', e).onclick = () => { const s = snap(); S.clip = S.clip.filter(v => v.pin); rows(); i.focus(); toast('Cleared. Pinned items stay', s) }
  rows(); pop('#clip', mouse.x - 40, mouse.y + 14, mouse.x, mouse.y); i.focus(); did('clip')
}
function rows(scroll) {
  const l = $('#clip .ls'), f = found(); if (!l) return; sel = clamp(sel, 0, f.length - 1); l.replaceChildren(); if (!f.length) return l.append(tag('div', 'empty', S.clip.length ? 'Nothing found' : 'Things you copy appear here'))
  f.forEach((it, n) => {
    const r = tag('div', 'it' + (n === sel ? ' on' : '') + (it.pin ? ' pin' : ''), `<span class="ic">${it.col ? `<span class="sw" style="background:${it.col}"></span>` : use(it.a)}</span><div class="tx">${it.img ? '<svg class="im"><use href="#harbour"/></svg>' : ''}<b>${esc(it.t)}</b><small>${APPS[it.a] || 'Finder'}, ${it.w}</small></div><span class="bt"><button class="pn" tabindex="-1" aria-label="${it.pin ? 'Unpin' : 'Pin'}" title="${it.pin ? 'Unpin' : 'Pin to the top'}">${icon('pin')}</button><button class="rm" tabindex="-1" aria-label="Delete" title="Delete">${icon('x')}</button></span>`)
    r.setAttribute('role', 'option'); r.setAttribute('aria-selected', n === sel)
    r.onpointermove = () => { if (sel === n) return; sel = n; $$('.it', l).forEach((v, k) => { v.classList.toggle('on', k === n); v.setAttribute('aria-selected', k === n) }) }
    r.onclick = e => { const b = e.target.closest('button'); if (!b) return paste(it); if (b.className === 'pn') { it.pin = !it.pin; sel = found().indexOf(it); rows(true) } else { const s = snap(); S.clip = S.clip.filter(v => v !== it); rows(); toast('Deleted', s) } $('#clip input').focus() }
    l.append(r)
  })
  if (scroll) l.children[sel]?.scrollIntoView({ block: 'nearest' })
}
function paste(it) { shut(); if (!field?.isConnected) { navigator.clipboard?.writeText(it.t).catch(() => {}); return toast('Copied. Press ⌘V to paste') } field.focus(); field.setRangeText(it.img ? `[${it.t}]` : it.t, field.selectionStart, field.selectionEnd, 'end') }
function remember(t, a) { t = t.trim(); if (!t) return; const old = S.clip.find(i => i.t === t); S.clip = [{ t, a, w: 'just now', pin: old?.pin }, ...S.clip.filter(i => i !== old)] }
addEventListener('copy', () => { const s = getSelection(), w = document.activeElement?.closest?.('.win') || s.anchorNode?.parentElement?.closest('.win'); if (w) remember(s.toString(), WINS[w.dataset.w][0]) })

/* ---------- files ---------- */
let picked = null
const pic = f => f.k === 'folder' || f.k === 'sound' ? use(f.k === 'sound' ? 'music' : 'folder') : f.k === 'pdf' ? '<svg viewBox="0 0 96 120"><use href="#pdf"/></svg>' : f.cut ? '<svg viewBox="90 60 220 175"><use href="#boat" width="400" height="260"/></svg>' : `<svg viewBox="0 0 156 104"><defs><clipPath id="r6"><rect width="156" height="104" rx="9"/></clipPath></defs><g clip-path="url(#r6)"><use href="#harbour" width="156" height="104"/></g><rect x="1.500" y="1.500" width="153" height="101" rx="8" fill="none" stroke="#fff" stroke-width="3"/>${f.k === 'video' ? '<circle cx="78" cy="52" r="19" fill="#000" fill-opacity=".55"/><path d="m72 42 17 10-17 10z" fill="#fff"/>' : ''}</svg>`
function files(add) {
  $$('.file').forEach(e => e.remove()); const per = Math.max(1, Math.floor((innerHeight - 60 - 90) / 106))
  S.files.forEach((f, i) => { const e = tag('div', 'file' + (picked === f.n ? ' on' : '') + (add === f.n ? ' new' : ''), pic(f) + `<span>${esc(f.n)}</span>`); e.tabIndex = 0; e.dataset.n = f.n; e.style.left = innerWidth - 118 - Math.floor(i / per) * 112 + 'px'; e.style.top = 46 + i % per * 106 + 'px'; e.onpointerdown = () => { picked = f.n; $$('.file').forEach(v => v.classList.toggle('on', v === e)) }; e.onfocus = () => picked = f.n; stage.append(e) })
}
stage.addEventListener('pointerdown', e => { if (e.target === stage) { picked = null; $$('.file.on').forEach(v => v.classList.remove('on')) } })
const SHAPES = ['Square', '4:5', '16:9', '9:16'], QUALITY = ['Best', 'Balanced', 'Smallest']
const DO = {
  photo: { Convert: ['swap', ['PNG', 'HEIC']], Shrink: ['shrink', QUALITY], Resize: ['max', ['75%', '50%', '25%']], Crop: ['crop', SHAPES], 'Remove background': ['person'], 'Hide details': ['hide', ['Place and date', 'Faces too']], 'Copy text': ['text'], 'Make a PDF': ['page'] },
  video: { Trim: ['cut', null, 'range'], Compress: ['shrink', ['50 MB', '25 MB', '10 MB']], 'Make a GIF': ['gif', ['Small', 'Medium', 'Large'], 'range'], Speed: ['speed', ['0.5×', '1.5×', '2×']], 'Convert video': ['swap', ['MP4']], 'Save a picture': ['camera'], 'Just the sound': ['sound'], 'Remove sound': ['mute'] },
  pdf: { Combine: ['docs'], Shrink: ['shrink', QUALITY], 'Pick pages': ['list', null, 'pages'], Split: ['split'], Rotate: ['turn', ['Left', 'Right', 'Around']], 'Copy text': ['text'], 'Make pictures': ['photo', ['JPEG', 'PNG']], 'Add password': ['lock', null, 'pass'] }
}
function edit(n) {
  const f = S.files.find(v => v.n === n)
  const e = $('#edit'), r = $(`.file[data-n="${CSS.escape(f.n)}"]`).getBoundingClientRect(); main(f); pop('#edit', r.x - e.offsetWidth - 12, r.y + r.height / 2 - 130, r.x + r.width / 2, r.y + 36); did('edit')
}
const head = (f, t, s, bk) => `<div class="pv">${pic(f)}</div><div class="nm">${bk ? `<button class="bk" aria-label="Back">${icon('back')}</button>` : ''}<strong>${esc(t)}</strong><small>${s}</small></div>`
function main(f) { const e = $('#edit'); e.innerHTML = head(f, f.n, f.s) + '<div class="acts"></div>'; for (const a in DO[f.k]) { const b = tag('button', 'act', `<i>${icon(DO[f.k][a][0])}</i>${a === 'Convert video' ? 'Convert' : a}`); b.onclick = () => { const [, ch, x] = DO[f.k][a]; ch || x ? options(f, a) : save(f, a) }; $('.acts', e).append(b) } }
function options(f, a) {
  const e = $('#edit'), [, ch, x] = DO[f.k][a], time = v => `0:${String(v).padStart(2, '0')}`; e.innerHTML = head(f, a, 'Saves a copy next to the original', true) + (x === 'range' ? `<label class="rng">Start<input type="range" max="30" value="4"><output>0:04</output></label><label class="rng">End<input type="range" max="30" value="12"><output>0:12</output></label>` : '') + (x === 'pages' ? '<input class="fld" aria-label="Pages" placeholder="1-3, 5" value="1-3">' : '') + (x === 'pass' ? '<input class="fld" type="password" aria-label="Password" placeholder="Password" autocomplete="new-password">' : '') + '<div class="chs"></div>'
  $('.bk', e).onclick = () => { main(f); $('.act', e).focus({ preventScroll: true, focusVisible: false }) }; const c = $('.chs', e), [s, t] = $$('[type=range]', e)
  if (s) { s.oninput = () => { s.value = Math.min(s.value, t.value - 1); s.nextSibling.value = time(s.value) }; t.oninput = () => { t.value = Math.max(t.value, +s.value + 1); t.nextSibling.value = time(t.value) } }
  if (ch) ch.forEach(v => { const b = tag('button', 'ch', v); b.onclick = () => save(f, a, v); c.append(b) })
  else { const b = tag('button', 'ch blue', a === 'Add password' ? 'Lock a copy' : 'Save a copy'), p = $('[type=password]', e); if (p) { b.disabled = true; p.oninput = () => b.disabled = !p.value; p.onkeydown = v => { if (v.key === 'Enter' && p.value) b.click() }; p.focus() } b.onclick = () => save(f, a, t && t.value - s.value); c.append(b) }
}
function save(f, a, v) {
  const e = $('#edit'); $('.pv', e).classList.add('busy'); $('.pv', e).append(tag('span', 'spin')); $$('button,input', e).forEach(b => b.disabled = true)
  setTimeout(() => {
    if (!e.classList.contains('on')) return; shut(); const s = snap()
    if (a === 'Copy text') { if (f.k === 'pdf') { remember('A walk through the Old Town', 'folder'); return toast('Text copied. It’s in your clipboard', s) } remember('HARBOUR LIGHTS, est. 1924', 'folder'); return toast('Text copied. It’s in your clipboard', s) }
    const [, b, x] = f.n.match(/(.*)(\..*)$/), out = { Convert: [b + '.' + (v || '').toLowerCase(), v === 'PNG' ? '9.8 MB' : '2.1 MB'], Resize: [`${b} ${v}${x}`, { '75%': '2.6 MB', '50%': '1.3 MB', '25%': '0.4 MB' }[v]], 'Remove background': [b + ' cutout.png', '1.8 MB'], Trim: [b + ' trimmed' + x, Math.round(v * 2.9) + ' MB'], Compress: [b + ' small.mp4', v], 'Make a GIF': [b + '.gif', { Small: '3 MB', Medium: '8 MB', Large: '19 MB' }[v]], Combine: [b + ' combined.pdf', '11 MB'], Shrink: [b + ' small' + (f.k === 'pdf' ? '.pdf' : '.jpg'), { Best: '4.1 MB', Balanced: '2.6 MB', Smallest: '1.2 MB' }[v]],
      Crop: [b + ' cropped' + x, '2.4 MB'], 'Hide details': [b + ' to share' + x, '4.1 MB'], 'Make a PDF': [b + '.pdf', '1.1 MB', 'pdf'], Speed: [b + (v === '0.5×' ? ' slow' : ' fast') + x, '84 MB'], 'Convert video': [b + '.mp4', '86 MB'], 'Save a picture': [b + ' picture.png', '3.8 MB', 'photo'], 'Just the sound': [b + '.m4a', '2.9 MB', 'sound'], 'Remove sound': [b + ' silent' + x, '83 MB'],
      'Pick pages': [b + ' pages.pdf', '3.2 MB'], Split: [b + ' pages', '7.6 MB', 'folder'], Rotate: [b + ' turned.pdf', f.s], 'Make pictures': [b + ' pictures', '12 MB', 'folder'], 'Add password': [b + ' locked.pdf', f.s] }[a]
    let n = out[0], i = 2; while (S.files.some(q => q.n === n)) n = out[0].replace(/(\.[^.]*)?$/, ` ${i++}$1`)
    S.files.push({ n, k: a === 'Make a GIF' ? 'photo' : out[2] || f.k, s: out[1], cut: a === 'Remove background' || f.cut }); picked = n; files(n); toast(`Saved ${n}, ${out[1]}`, s)
  }, 700)
}

/* ---------- messages ---------- */
let toastT
const hush = () => { clearTimeout(toastT); $('#toast').classList.remove('on') }
/* While the clipboard is open, its messages sit just above or below it. */
function toast(t, undo) { const e = $('#toast'), b = $('button', e), c = $('#clip.on'); $('span', e).textContent = t; b.hidden = !undo; e.style.left = e.style.top = e.style.bottom = ''
  if (c) { const x = parseFloat(c.style.left), y = parseFloat(c.style.top), h = c.offsetHeight; e.style.left = clamp(x + c.offsetWidth / 2, e.offsetWidth / 2 + 10, innerWidth - e.offsetWidth / 2 - 10) + 'px'; e.style.bottom = 'auto'; e.style.top = (y - 52 > MENU ? y - 52 : y + h + 10) + 'px' }
  b.onclick = () => { e.classList.remove('on'); back(undo) }; e.classList.add('on'); clearTimeout(toastT); const go = () => toastT = setTimeout(() => e.classList.remove('on'), undo ? 5000 : 2800); e.onpointerenter = () => clearTimeout(toastT); e.onpointerleave = go; go() }

/* ---------- starting positions ---------- */
function home() {
  S = Object.assign(fresh(), { saved: S.saved, clip: S.clip, files: S.files }); const W = innerWidth, H = innerHeight, x = Math.round(Math.max(30, W * .045)), y = 108, w = Math.round(Math.min(780, W * .53)), h = Math.round(clamp(H - y - 210, 270, 450)), sw = Math.round(clamp(W * .19, 190, 250))
  S.g[gid] = { tree: split('row', .42, 'trip', 'town'), f: { x, y, w, h }, lay: null }; S.w.song.f = { x: Math.min(x + w + 122, W - sw - 14), y: y + 28, w: sw, h: Math.min(330, h - 20) }
  S.w.trains.f = { x: x + 150, y: y + 60, w: Math.min(420, W * .36), h: Math.min(300, h - 40) }; S.w.msg.f = { x: Math.round(W * .47), y: Math.round(H * .36), w: Math.min(400, Math.round(W * .36)), h: Math.min(320, Math.round(H * .42)) }
  S.order = ['g:' + gid++, 'w:song']; render(false); files()
}

/* ---------- the guide, which isn't part of Joindow ---------- */
const group3 = () => { const g = Object.keys(S.g).find(g => !S.g[g].min); if (g && leaves(S.g[g].tree).length > 2) return front('g:' + g); openSaved({ tree: split('row', .56, 'town', line(['trip', 'song'], 'col')), w: 800, h: 460 }) }
const STEPS = [
  ['join', 'Join two windows', '<kbd>Hold Shift</kbd> and drag Music towards the group. When the glass connects, let go.', home],
  ['control', 'Control the group', 'Point at the top of the group. Drag the handle to move it, or click – to put it in the Dock.', () => Object.keys(S.g).length || home()],
  ['swap', 'Swap or take out', '<kbd>Hold Shift</kbd> and drag a title bar onto another window to swap. Drag it outside to take it out.', group3],
  ['layout', 'Change the layout', 'Point at the top of the group and click Layout. Then click a picture.', group3],
  ['save', 'Save a group', 'Click Save at the top of the group. Open it later from the Joindow icon in the menu bar.', group3],
  ['dock', 'See an app’s windows', '<kbd>Hold Shift</kbd> and point at Browser in the Dock.', () => {}],
  ['clip', 'Use the clipboard', 'Click in the message, then <kbd>press Shift twice</kbd>. Type to search, or click one to paste it.', () => { openWin('msg'); setTimeout(() => $('textarea', E.w.msg).focus(), 60) }],
  ['edit', 'Edit a file', 'Point at Harbour.jpg on the desktop and <kbd>press Shift twice</kbd>.', home]
]
let step = 0, small = false; const ok = new Set()
function did(k) { if (ok.has(k)) return; ok.add(k); guide(); if (parent !== window) parent.postMessage({ did: k }, '*') }
function guide() {
  const g = $('.g'), [k, t, p] = STEPS[step], last = step === STEPS.length - 1, dark = !document.documentElement.classList.contains('light'); g.classList.toggle('did', ok.has(k)); g.classList.toggle('min', small)
  g.innerHTML = `<div class="hd"><small>Try it, ${step + 1} of ${STEPS.length}</small><span><button data-t>${dark ? 'Light' : 'Dark'} mode</button> <button data-h>${small ? 'Show' : 'Hide'}</button></span></div><strong>${ok.has(k) ? icon('tick') : ''}${t}</strong><p>${p}</p><div class="nv"><div class="dots">${STEPS.map(([n, l], i) => `<button data-i="${i}" class="${ok.has(n) ? 'ok' : ''} ${i === step ? 'on' : ''}" aria-label="${l}" title="${l}"></button>`).join('')}</div><button class="nx">${last ? 'Start again' : 'Next'}</button></div>`
  $('[data-t]', g).onclick = () => { document.documentElement.classList.toggle('light'); guide() }; $('[data-h]', g).onclick = () => { small = !small; guide() }
  $$('[data-i]', g).forEach(b => b.onclick = () => go(+b.dataset.i)); $('.nx', g).onclick = () => go(last ? 0 : step + 1)
}
function go(i) { step = i; shut(); ctlHide(true); STEPS[i][3](); guide() }

const clock = () => $('time').textContent = new Date().toLocaleString('en-GB', { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }).replace(',', '')
clock(); setInterval(clock, 10000)
if (matchMedia('(prefers-color-scheme: light)').matches) document.documentElement.classList.add('light')
home(); guide()
/* On the website, the list beside the demo chooses what to try. */
addEventListener('message', e => { const i = e.source === parent ? STEPS.findIndex(s => s[0] === e.data?.go) : -1; if (i >= 0) { small = false; go(i) } })
addEventListener('resize', () => { for (const g in S.g) { S.g[g].restore = null; keepGroup(g) } for (const id in S.w) if (!G(id)) keepIn(S.w[id].f); shut(); render(false); files() })
