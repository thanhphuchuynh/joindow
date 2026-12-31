'use strict'
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)]
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), mix = (a, b, t) => a + (b - a) * t, ease = t => t * t * (3 - 2 * t)

/* ---------- "Join" and "window" become Joindow ---------- */
{
  const stage = $('#stage'), left = $('#left'), right = $('#right'), shared = $('.shared'), svg = $('#glass'), say = $('#say'), cap = $('#cap'), toggle = $('#toggle')
  const calm = matchMedia('(prefers-reduced-motion: reduce)'), RIM = 10, GAP = 8, TOUCH = .45
  stage.classList.add('live')
  /* How far along it is, and how far each window or the whole group has been dragged. Each follows its goal like a spring. */
  const spring = (v = 0) => ({ v, goal: v, speed: 0 })
  const s = { k: spring(calm.matches ? 1 : 0), lx: spring(), ly: spring(), rx: spring(), ry: spring(), gx: spring(), gy: spring() }
  let em, W, small, far, big, H, drag = null, shift = false, frame = 0, last = 0, touch = matchMedia('(hover: none)').matches

  function measure() {
    W = stage.clientWidth; small = W < 700
    shared.style.width = ''
    const w = e => e.getBoundingClientRect().width / 100 / (e.closest('b').scale || 1), [l, r] = $$('b', stage)
    for (const b of [l, r]) { b.style.transform = 'none'; b.scale = 1 }
    em = { join: w(l), win: w(shared), dow: w(r.children[1]) }
    const pad = small ? 18 : 36
    // Joined, it fills the page. Apart, both still fit, except on a phone, where the second one waits half outside.
    big = Math.min((W - 2 * RIM - GAP - 4 * pad) / (em.join + em.dow), innerHeight * (small ? .3 : .33), 330)
    far = small ? big * .78 : Math.min((W - 2 * RIM - 4 * pad - W * .085) / (em.join + em.win + em.dow), big)
    H = Math.round(big * 1.02 + (small ? 44 : 62)) + 2 * RIM
    stage.style.height = H + 'px'
    stage.pad = pad
  }

  /* Where both windows are when it's this far along, before any dragging. First they come close, then the letters meet. */
  function place(k) {
    const near = ease(clamp(k / .55, 0, 1)), one = ease(clamp((k - .5) / .5, 0, 1)), f = mix(far, big, one), pad = stage.pad
    const lw = 2 * pad + em.join * f, rw = 2 * pad + (em.dow + em.win * (1 - one)) * f, h = f * 1.02 + (small ? 44 : 62) * mix(.86, 1, one), gap = mix(small ? W * .13 : W * .085, GAP, near)
    const x = small ? RIM : (W - lw - gap - rw) / 2, y = (H - h) / 2
    return { one, f, l: { x, y, w: lw, h }, r: { x: x + lw + gap, y, w: rw, h } }
  }
  const moved = () => { const p = place(clamp(s.k.v, 0, 1.03)); p.l.x += s.lx.v + s.gx.v; p.l.y += s.ly.v + s.gy.v; p.r.x += s.rx.v + s.gx.v; p.r.y += s.ry.v + s.gy.v; return p }

  /* How close they are, side by side: nothing, reaching out, or connected. */
  function meeting(a, b) {
    const reach = Math.max(70, W * .08), across = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y), gap = b.x >= a.x ? b.x - a.x - a.w : a.x - b.x - b.w
    return across > a.h * .35 && gap > -60 && gap < reach ? 1 - Math.max(0, gap - GAP) / (reach - GAP) : 0
  }

  function draw() {
    const p = moved(), { l, r, one, f } = p, pad = stage.pad
    for (const [e, b, em0] of [[left, l], [right, r]]) {
      e.style.transform = `translate(${b.x}px,${b.y}px)`; e.style.width = b.w + 'px'; e.style.height = b.h + 'px'
      $('b', e).style.transform = `translate(${pad}px,${b.h - f * 1.02 - (small ? 8 : 12)}px) scale(${f / 100})`
    }
    stage.style.setProperty('--one', one)
    shared.style.width = em.win * 100 * (1 - one) + 'px'; shared.style.opacity = clamp(1 - one * 1.7, 0, 1)
    // The glass around them, and the bridge between.
    const A = l.x <= r.x ? l : r, B = A === l ? r : l, grow = b => ({ x: b.x - RIM, y: b.y - RIM, w: b.w + 2 * RIM, h: b.h + 2 * RIM }), a = grow(A), b = grow(B), R = 22 + RIM
    const t = one > 0 || drag?.reach || s.k.goal === 1 && s.k.v < 1 ? Math.max(meeting(l, r), one) : 0
    const y0 = Math.max(a.y, b.y), y1 = Math.min(a.y + a.h, b.y + b.h), m = (y0 + y1) / 2, half = (y1 - y0) / 2, room = Math.max(0, half - R)
    const x0 = a.x + a.w - 2 - R * one, x1 = b.x + 2 + R * one, gap = x1 - x0
    let d = ''
    if (t > 0 && room > 8 && gap > 0) {
      const base = mix(Math.min(room, 40 + room * t), half, one)
      if (t < TOUCH) { const out = gap / 2 * (t / TOUCH) ** 1.6; for (const [x, o] of [[x0, out], [x1, -out]]) d += `M${x} ${m - base}C${x} ${m - base * .45} ${x + o} ${m - base * .4} ${x + o} ${m}C${x + o} ${m + base * .4} ${x} ${m + base * .45} ${x} ${m + base}Z` }
      else { const q = (t - TOUCH) / (1 - TOUCH), wa = mix(Math.min(base * .94, 7 + (base - 7) * q), half, one), c = (x0 + x1) / 2; d = `M${x0} ${m - base}C${x0} ${m - wa} ${x0 + gap * .2} ${m - wa} ${c} ${m - wa}C${x1 - gap * .2} ${m - wa} ${x1} ${m - wa} ${x1} ${m - base}L${x1} ${m + base}C${x1} ${m + wa} ${x1 - gap * .2} ${m + wa} ${c} ${m + wa}C${x0 + gap * .2} ${m + wa} ${x0} ${m + wa} ${x0} ${m + base}Z` }
    }
    for (const g of $$('g', svg)) { [a, b].forEach((q, i) => { const e = g.children[i]; for (const [n, v] of [['x', q.x], ['y', q.y], ['width', q.w], ['height', q.h], ['rx', R]]) e.setAttribute(n, v) }); g.children[2].setAttribute('d', d) }
    // Shown only while there's a reason for glass.
    svg.style.opacity = t > 0 ? 1 : 0
    return t
  }

  function step(now) {
    const dt = Math.min(.032, (now - last) / 1000 || .016); last = now
    let still = true
    for (const n in s) {
      const q = s[n], soft = n === 'k'
      if (calm.matches) { q.v = q.goal; q.speed = 0; continue }
      // Joining takes its time, so the glass can be seen.
      q.speed += ((q.goal - q.v) * (soft ? 34 : 210) - q.speed * (soft ? 10.4 : 24)) * dt; q.v += q.speed * dt
      if (Math.abs(q.goal - q.v) < (soft ? .0008 : .1) && Math.abs(q.speed) < (soft ? .004 : 2)) { q.v = q.goal; q.speed = 0 } else still = false
    }
    if (drag) { follow(); still = false }
    draw()
    if (still) frame = 0; else frame = requestAnimationFrame(step)
  }
  const wake = () => { if (!frame) { last = performance.now(); frame = requestAnimationFrame(step) } }
  const set = (q, v) => { q.v = q.goal = v; q.speed = 0 }

  function tell() {
    const joined = s.k.goal === 1, near = drag?.reach && !joined, drags = touch ? 'Drag' : 'and drag'
    toggle.textContent = joined ? 'Pull them apart' : 'Join them'
    say.textContent = near ? (drag.on ? 'Let go to join' : 'Bring them closer') : joined ? `${drags} one to take it out` : `${drags} one beside the other`
    $('#hold').hidden = cap.hidden = touch || !!near
  }
  function join(on) { s.k.goal = on ? 1 : 0; for (const n of ['lx', 'ly', 'rx', 'ry', 'gx', 'gy']) s[n].goal = 0; tell(); wake() }

  /* A normal drag moves the group. With Shift, or a finger, one window comes out or joins again. */
  function follow() {
    const { x, y, own } = drag, free = shift || drag.finger
    if (s.k.goal === 1) {
      if (free && Math.hypot(x - drag.x0, y - drag.y0) > 26) { s.k.goal = 0; s.gx.goal = s.gy.goal = 0; drag.out = true; tell() }
      else { set(s.gx, (x - drag.x0) * .9); set(s.gy, clamp((y - drag.y0) * .9, -40, 60)); return }
    }
    const p = place(clamp(s.k.v, 0, 1)), b = own === left ? p.l : p.r, [ox, oy] = own === left ? [s.lx, s.ly] : [s.rx, s.ry]
    set(ox, x - drag.fx * b.w - b.x - s.gx.v); set(oy, clamp(y - drag.fy * b.h - b.y - s.gy.v, -60, 90))
    const now = moved(), t = meeting(now.l, now.r)
    drag.reach = free && s.k.v < .4 && (!drag.out || (drag.away ||= t === 0)); const on = drag.reach && t >= TOUCH
    if (on !== drag.on || drag.reach !== drag.told) { drag.on = on; drag.told = drag.reach; tell() }
  }
  function grab(e) {
    if (e.button) return
    touch = e.pointerType === 'touch'; shift = e.shiftKey
    const own = e.currentTarget, b = own.getBoundingClientRect()
    if (!touch) e.preventDefault()
    drag = { own, x: e.clientX, y: e.clientY, x0: e.clientX, y0: e.clientY, fx: (e.clientX - b.x) / b.width, fy: (e.clientY - b.y) / b.height, finger: touch }
    // The windows are placed from the stage's corner, the pointer from the page's.
    const o = stage.getBoundingClientRect(); for (const n of ['x', 'x0']) drag[n] -= o.x; for (const n of ['y', 'y0']) drag[n] -= o.y
    own.setPointerCapture(e.pointerId); own.classList.add('held'); right.style.zIndex = own === right ? 2 : 1; left.style.zIndex = own === left ? 2 : 1
    clearTimeout(opening); tell(); wake()
  }
  function move(e) { if (!drag) return; const o = stage.getBoundingClientRect(); drag.x = e.clientX - o.x; drag.y = e.clientY - o.y; shift = e.shiftKey }
  function drop(e) {
    if (!drag) return
    if (e.type === 'pointerup') { move(e); follow() }
    const d = drag; drag = null; d.own.classList.remove('held')
    if (s.k.goal === 1) return join(true)
    if (d.on) return join(true)
    // It stays where you leave it, as long as it can still be reached.
    const p = place(0); for (const [q, b] of [[s.lx, p.l], [s.rx, p.r]]) q.goal = clamp(q.v, 40 - b.w - b.x, W - 40 - b.x)
    tell(); wake()
  }
  for (const e of [left, right]) { e.addEventListener('pointerdown', grab); e.addEventListener('pointermove', move); e.addEventListener('pointerup', drop); e.addEventListener('pointercancel', drop) }
  toggle.onclick = () => { clearTimeout(opening); join(s.k.goal !== 1) }
  for (const t of ['keydown', 'keyup']) addEventListener(t, e => { if (e.key === 'Shift') shift = t === 'keydown' })

  measure(); draw(); tell()
  addEventListener('resize', () => { measure(); draw() })
  document.fonts.ready.then(() => { measure(); draw() })
  /* It joins once by itself, with the key pressed, as you would do it. */
  let opening = 0
  if (!calm.matches) opening = setTimeout(() => { cap.classList.add('down'); opening = setTimeout(() => { join(true); setTimeout(() => cap.classList.remove('down'), 1100) }, 260) }, 1100)
}

/* ---------- the keys on the page move with the real one ---------- */
{
  const caps = $$('.cap')
  addEventListener('keydown', e => { if (e.key === 'Shift') caps.forEach(c => c.classList.add('down')) })
  const up = () => caps.forEach(c => c.classList.remove('down'))
  addEventListener('keyup', e => { if (e.key === 'Shift') up() }); addEventListener('blur', up)
}

/* ---------- the list chooses what the desktop shows ---------- */
{
  const demo = $('#demo'); let ready = false, wish = null
  const go = k => demo.contentWindow.postMessage({ go: k }, '*')
  // The desktop only hears ⇧ while it has the keyboard.
  demo.addEventListener('pointerenter', () => demo.focus({ preventScroll: true }))
  demo.addEventListener('load', () => { ready = true; if (wish) setTimeout(() => go(wish), 60) })
  for (const b of $$('[data-go]')) b.onclick = () => { wish = b.dataset.go; demo.loading = 'eager'; if (ready) go(wish); demo.scrollIntoView({ block: 'center' }); demo.focus({ preventScroll: true }) }
  addEventListener('message', e => { if (e.source === demo.contentWindow) $$(`[data-go="${CSS.escape(String(e.data?.did))}"]`).forEach(b => (b.closest('li') ?? b).classList.add('done')) })
}

/* ---------- pulling a gap ---------- */
{
  const box = $('#bento'), panes = $$('.pane', box), names = ['--a', '--b', '--c', '--d']
  $$('.gap', box).forEach((gap, i) => {
    let from = null
    const share = (first, total) => { const w = panes.map(p => p.getBoundingClientRect().width), least = Math.min(130, total / 2); w[i] = clamp(first, least, total - least); w[i + 1] = total - w[i]; w.forEach((v, n) => box.style.setProperty(names[n], v + 'fr')) }
    const now = () => { const a = panes[i].getBoundingClientRect().width; return [a, a + panes[i + 1].getBoundingClientRect().width] }
    gap.onpointerdown = e => { e.preventDefault(); from = [e.clientX, ...now()]; gap.setPointerCapture(e.pointerId); gap.classList.add('held') }
    gap.onpointermove = e => { if (from) share(from[1] + e.clientX - from[0], from[2]) }
    gap.onpointerup = gap.onpointercancel = () => { from = null; gap.classList.remove('held') }
    gap.ondblclick = () => names.forEach(n => box.style.removeProperty(n))
    gap.onkeydown = e => { const d = { ArrowLeft: -24, ArrowRight: 24 }[e.key]; if (d) { e.preventDefault(); const [a, t] = now(); share(a + d, t) } }
  })
  addEventListener('resize', () => names.forEach(n => box.style.removeProperty(n)))
}

$('#copy').onclick = async e => {
  const b = e.currentTarget
  try { await navigator.clipboard.writeText($('#lines').textContent); b.textContent = 'Copied' }
  catch { getSelection().selectAllChildren($('#lines')); b.textContent = 'Press ⌘C' }
  setTimeout(() => b.textContent = 'Copy', 2200)
}
