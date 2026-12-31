'use strict'
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)]
const clamp = (v, a, b) => Math.max(a, Math.min(b, v))
const head = $('#top'), fits = $$('.fit')

/* ---------- each line is as wide as its window ---------- */
/* The typeface itself is stretched, from half to one and a half times its width. */
let lines = []
function measure() {
  lines = fits.flatMap(f => [...f.children].map(e => {
    const [a, b, c] = [50, 100, 150].map(s => { e.style.cssText = `font-size:100px;font-stretch:${s}%`; return e.offsetWidth })
    return { e, f, a, b, c }
  }))
  fit()
}
function fit() {
  // Read every size first, then write, so the browser lays the page out once.
  const sizes = fits.map(f => [f, f.parentElement.clientWidth - 2 * f.offsetLeft, (f.parentElement.clientHeight - 118) / 2 / .86])
  for (const [f, w, h] of sizes) {
    const own = lines.filter(l => l.f === f), size = Math.min(h, ...own.map(l => w / l.a * 100)), want = w / size * 100
    for (const l of own) {
      const s = want < l.b ? 50 + 50 * (want - l.a) / (l.b - l.a) : 100 + 50 * (want - l.b) / (l.c - l.b)
      l.e.style.cssText = `font-size:${size.toFixed(1)}px;font-stretch:${clamp(s, 50, 150).toFixed(1)}%`
    }
  }
}

/* ---------- pulling a gap ---------- */
for (const gap of $$('.gap')) {
  const a = gap.previousElementSibling, b = gap.nextElementSibling, grow = e => parseFloat(getComputedStyle(e).flexGrow), first = [a, b].map(e => e.style.getPropertyValue('--f'))
  let from = null
  const tell = () => gap.setAttribute('aria-valuenow', Math.round(a.offsetWidth / (a.offsetWidth + b.offsetWidth) * 100))
  gap.share = width => {
    const all = a.offsetWidth + b.offsetWidth, sum = grow(a) + grow(b), least = Math.min(260, all / 3), n = clamp(width, least, all - least) / all * sum
    a.style.setProperty('--f', n); b.style.setProperty('--f', sum - n)
    if (head.contains(gap)) fit()
  }
  gap.onpointerdown = e => { if (e.button) return; e.preventDefault(); gap.busy = true; from = [e.clientX, a.offsetWidth]; gap.setPointerCapture(e.pointerId); gap.classList.add('held') }
  gap.onpointermove = e => { if (from) gap.share(from[1] + e.clientX - from[0]) }
  gap.onpointerup = gap.onpointercancel = () => { from = null; gap.classList.remove('held'); tell() }
  gap.ondblclick = () => { [a, b].forEach((e, i) => first[i] ? e.style.setProperty('--f', first[i]) : e.style.removeProperty('--f')); if (head.contains(gap)) fit(); tell() }
  gap.onkeydown = e => { const d = { ArrowLeft: -40, ArrowRight: 40 }[e.key]; if (d) { e.preventDefault(); gap.busy = true; gap.share(a.offsetWidth + d); tell() } }
  tell()
}

document.fonts.load('850 100px Anybody').catch(() => {}).then(() => {
  measure()
  // The first gap moves once by itself, so you can see that they do.
  if (matchMedia('(prefers-reduced-motion: reduce), (max-width: 860px)').matches) return
  const gap = $('.gap', head), all = head.clientWidth, start = gap.previousElementSibling.offsetWidth, t0 = performance.now() + 900
  const stop = () => { gap.busy = true }; addEventListener('resize', stop, { once: true })
  requestAnimationFrame(function step(now) {
    if (gap.busy) return
    const t = clamp((now - t0) / 1900, 0, 1)
    if (t > 0) gap.share(start + all * .2 * Math.sin(t * Math.PI * 2) * (1 - t * .35))
    if (t < 1) requestAnimationFrame(step); else removeEventListener('resize', stop)
  })
})
addEventListener('resize', () => lines.length && fit())

/* ---------- the videos ---------- */
/* Nothing is loaded until the video is on screen, and it stops when it isn't. */
{
  const film = $('#film'), calm = matchMedia('(prefers-reduced-motion: reduce)'), all = $$('[data-film]')
  let seen = false, ours = false, stopped = calm.matches
  const play = () => film.play().catch(() => {})
  const rest = () => { if (!film.paused) { ours = true; film.pause() } }
  film.addEventListener('pause', () => { if (!ours && !film.ended) stopped = true; ours = false })
  film.addEventListener('play', () => { stopped = false })
  new IntersectionObserver(([e]) => {
    seen = e.intersectionRatio > .55
    if (seen && !stopped && !film.ended) play(); else if (!e.isIntersecting) rest()
  }, { threshold: [0, .56] }).observe(film)
  for (const b of all) b.onclick = () => {
    all.forEach(o => o.setAttribute('aria-pressed', o === b))
    rest(); film.poster = b.dataset.film.split('/').pop() + '.jpg'; film.src = b.dataset.film + '.mp4'; play()
    film.scrollIntoView({ block: 'nearest' })
  }
}

/* ---------- the demo ---------- */
/* A picture until someone wants to use it: the real one has a lot of blurred glass, and scrolling past shouldn't pay for that. */
{
  const plate = $('#plate'), usable = matchMedia('(min-width: 861px) and (hover: hover)')
  let demo = null, ready = false, wish = null
  const go = k => demo.contentWindow.postMessage({ go: k }, '*')
  function start() {
    if (demo || !usable.matches) return
    demo = Object.assign(document.createElement('iframe'), { src: 'demo/index.html', title: 'A desktop with Joindow to try' })
    // The desktop only hears ⇧ while it has the keyboard.
    demo.addEventListener('pointerenter', () => demo.focus({ preventScroll: true }))
    demo.addEventListener('load', () => { ready = true; setTimeout(() => { plate.classList.add('on'); demo.focus({ preventScroll: true }); if (wish) go(wish) }, 60) })
    plate.append(demo)
  }
  $('#start').onclick = start
  for (const b of $$('[data-go]')) b.onclick = () => { wish = b.dataset.go; start(); if (ready) { go(wish); demo.focus({ preventScroll: true }) } plate.scrollIntoView({ block: 'center' }) }
  addEventListener('message', e => { if (demo && e.source === demo.contentWindow) $$(`[data-go="${CSS.escape(String(e.data?.did))}"]`).forEach(b => b.classList.add('done')) })
}

/* ---------- the key on the page moves with the real one ---------- */
{
  const key = $('.key'), up = () => key.classList.remove('down')
  addEventListener('keydown', e => { if (e.key === 'Shift') key.classList.add('down') })
  addEventListener('keyup', e => { if (e.key === 'Shift') up() }); addEventListener('blur', up)
}

$('#copy').onclick = async e => {
  const b = e.currentTarget, was = 'Copy the commands'
  try { await navigator.clipboard.writeText($('#lines').textContent); b.textContent = 'Copied' }
  catch { getSelection().selectAllChildren($('#lines')); b.textContent = 'Press ⌘C' }
  setTimeout(() => b.textContent = was, 2200)
}
