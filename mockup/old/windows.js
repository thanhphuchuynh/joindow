"use strict";
// Fit windows together. Every window lives in a group; a lone window is a group of one.
// A group's tree is either { el } or { dir: "row" | "col", a, b, r } where r is a's share.
const GAP = 8, MIN = { row: 190, col: 130 };
const layer = $("#windows"), slot = document.createElement("div");
slot.id = "slot"; slot.hidden = true; layer.append(slot);
let groups = [], topZ = 1;

const area = () => ({ x: 14, y: 44, w: innerWidth - 28, h: innerHeight - 142 });
const clamp = (v, lo, hi) => Math.max(lo, Math.min(Math.max(lo, hi), v));
const leaves = t => t.el ? [t] : [...leaves(t.a), ...leaves(t.b)];
const groupOf = el => groups.find(g => leaves(g.tree).some(l => l.el === el));
const minOf = (t, dir) => t.el ? MIN[dir] : t.dir === dir ? minOf(t.a, dir) + minOf(t.b, dir) + GAP : Math.max(minOf(t.a, dir), minOf(t.b, dir));
const swap = (t, from, to) => t === from ? to : t.el ? t : { ...t, a: swap(t.a, from, to), b: swap(t.b, from, to) };
function without(t, el) {
  if (t.el) return t.el === el ? null : t;
  const a = without(t.a, el), b = without(t.b, el);
  return a && b ? { ...t, a, b } : a || b;
}
// Visit each part of a tree with its rectangle, keeping every window above its minimum size.
function walk(t, x, y, w, h, onLeaf, onSplit) {
  if (t.el) return onLeaf(t, { x, y, w, h });
  const row = t.dir === "row", total = (row ? w : h) - GAP;
  const first = clamp(total * t.r, minOf(t.a, t.dir), total - minOf(t.b, t.dir));
  onSplit?.(t, { x, y, w, h, first, total });
  if (row) { walk(t.a, x, y, first, h, onLeaf, onSplit); walk(t.b, x + first + GAP, y, total - first, h, onLeaf, onSplit); }
  else { walk(t.a, x, y, w, first, onLeaf, onSplit); walk(t.b, x, y + first + GAP, w, total - first, onLeaf, onSplit); }
}
const setRect = (el, r) => Object.assign(el.style, { left: r.x + "px", top: r.y + "px", width: r.w + "px", height: r.h + "px" });
function fitArea(g) {
  const a = area();
  g.w = clamp(g.w, minOf(g.tree, "row"), a.w); g.h = clamp(g.h, minOf(g.tree, "col"), a.h);
  g.x = clamp(g.x, a.x, a.x + a.w - g.w); g.y = clamp(g.y, a.y, a.y + a.h - g.h);
}
function layout(g) {
  const joined = !g.tree.el;
  if (joined && !g.frame) {
    g.frame = document.createElement("div"); g.frame.className = "frame";
    g.frame.innerHTML = `<i class="grab"></i><i class="corner"></i>`;
    layer.append(g.frame); frameEvents(g);
  }
  if (!joined && g.frame) { g.frame.remove(); g.frame = null; }
  if (g.frame) { setRect(g.frame, { x: g.x - GAP, y: g.y - GAP, w: g.w + GAP * 2, h: g.h + GAP * 2 }); g.frame.style.zIndex = g.z * 3; }
  const bars = (g.bars ||= new Map()), used = new Set();
  walk(g.tree, g.x, g.y, g.w, g.h, (l, r) => { setRect(l.el, r); l.el.style.zIndex = g.z * 3 + 1; }, (t, r) => {
    let bar = bars.get(t);
    if (!bar) { bar = document.createElement("div"); bar.className = "bar split-" + t.dir; bar.tabIndex = 0; bar.setAttribute("role", "separator"); bar.setAttribute("aria-orientation", t.dir === "row" ? "vertical" : "horizontal"); bar.setAttribute("aria-label", "Resize windows"); layer.append(bar); bars.set(t, bar); barEvents(g, t, bar); }
    t.box = r; used.add(t); bar.style.zIndex = g.z * 3 + 2;
    bar.setAttribute("aria-valuenow", Math.round(r.first / r.total * 100));
    setRect(bar, t.dir === "row" ? { x: r.x + r.first - 2, y: r.y, w: GAP + 4, h: r.h } : { x: r.x, y: r.y + r.first - 2, w: r.w, h: GAP + 4 });
  });
  for (const [t, bar] of bars) if (!used.has(t)) { bar.remove(); bars.delete(t); }
}
function raise(g) { g.z = ++topZ; layout(g); }
function dropGroup(g) { g.frame?.remove(); g.bars?.forEach(b => b.remove()); groups = groups.filter(x => x !== g); }
function takeOut(el) {
  const g = groupOf(el), rest = without(g.tree, el);
  if (rest) { g.tree = rest; layout(g); } else dropGroup(g);
}

/* ---------- Pointer helpers ---------- */
function track(el, e, onMove, onEnd = () => {}) {
  el.setPointerCapture(e.pointerId); layer.classList.add("live");
  const stop = ev => {
    el.removeEventListener("pointermove", onMove); el.removeEventListener("pointerup", stop); el.removeEventListener("pointercancel", stop);
    layer.classList.remove("live"); onEnd(ev);
  };
  el.addEventListener("pointermove", onMove); el.addEventListener("pointerup", stop); el.addEventListener("pointercancel", stop);
}
function frameEvents(g) {
  g.frame.addEventListener("pointerdown", e => {
    if (e.button) return;
    raise(g);
    const s = { x: g.x, y: g.y, w: g.w, h: g.h }, resize = e.target.matches(".corner"), a = area();
    track(g.frame, e, m => {
      const dx = m.clientX - e.clientX, dy = m.clientY - e.clientY;
      if (resize) { g.w = clamp(s.w + dx, minOf(g.tree, "row"), a.x + a.w - g.x); g.h = clamp(s.h + dy, minOf(g.tree, "col"), a.y + a.h - g.y); }
      else { g.x = s.x + dx; g.y = s.y + dy; fitArea(g); }
      layout(g);
    });
  });
}
function barEvents(g, t, bar) {
  const set = first => { const { total } = t.box; t.r = clamp(first, minOf(t.a, t.dir), total - minOf(t.b, t.dir)) / total; layout(g); };
  bar.addEventListener("pointerdown", e => {
    if (e.button) return;
    const start = t.box.first, axis = t.dir === "row" ? "clientX" : "clientY";
    bar.classList.add("held");
    track(bar, e, m => { set(start + m[axis] - e[axis]); done("fit"); }, () => bar.classList.remove("held"));
  });
  bar.addEventListener("dblclick", () => set(t.box.total / 2));
  bar.addEventListener("keydown", e => {
    const d = { ArrowLeft: -20, ArrowUp: -20, ArrowRight: 20, ArrowDown: 20 }[e.key];
    if (d) { e.preventDefault(); set(t.box.first + d); }
  });
}

/* ---------- Joining ---------- */
// Work out the exact result of dropping `el` at a pointer position, without changing anything.
function plan(el, px, py) {
  if (!enabled.fit) return null;
  const inside = g => px >= g.x && px <= g.x + g.w && py >= g.y && py <= g.y + g.h;
  const g = groups.filter(x => x !== groupOf(el) && inside(x)).sort((a, b) => b.z - a.z)[0];
  if (!g) return null;
  let hitLeaf, box;
  walk(g.tree, g.x, g.y, g.w, g.h, (l, r) => { if (px >= r.x && px <= r.x + r.w && py >= r.y && py <= r.y + r.h) { hitLeaf = l; box = r; } });
  if (!hitLeaf) return null;
  const near = [["left", (px - box.x) / box.w], ["right", (box.x + box.w - px) / box.w], ["top", (py - box.y) / box.h], ["bottom", (box.y + box.h - py) / box.h]].sort((a, b) => a[1] - b[1])[0];
  if (near[1] > .32) return null;
  const dir = near[0] === "left" || near[0] === "right" ? "row" : "col", before = near[0] === "left" || near[0] === "top";
  const leaf = { el }, tree = swap(g.tree, hitLeaf, { dir, r: .5, a: before ? leaf : hitLeaf, b: before ? hitLeaf : leaf });
  const next = { x: g.x, y: g.y, w: g.w, h: g.h, tree }, size = dir === "row" ? "w" : "h", pos = dir === "row" ? "x" : "y";
  if (g.tree.el) { next[size] = g[size] * 2 + GAP; if (before) next[pos] -= g[size] + GAP; }
  fitArea(next);
  if (minOf(tree, "row") > area().w || minOf(tree, "col") > area().h) return null;
  let rect; walk(tree, next.x, next.y, next.w, next.h, (l, r) => { if (l === leaf) rect = r; });
  return { g, next, rect };
}
function join(el, p) { takeOut(el); Object.assign(p.g, p.next); raise(p.g); done("fit"); }

function winEvents(el) {
  $("header", el).addEventListener("pointerdown", e => {
    if (e.button || e.target.closest("button")) return;
    let g = groupOf(el), moving = false, p = null, off;
    raise(g);
    track($("header", el), e, m => {
      if (!moving) {
        if (Math.hypot(m.clientX - e.clientX, m.clientY - e.clientY) < 6) return;
        moving = true;
        const r = el.getBoundingClientRect();
        off = { x: (e.clientX - r.left) / r.width, y: e.clientY - r.top };
        if (!g.tree.el) { takeOut(el); g = { x: r.left, y: r.top, w: 390, h: 250, tree: { el } }; groups.push(g); raise(g); }
        el.classList.add("moving");
      }
      const a = area();
      g.x = m.clientX - g.w * off.x; g.y = clamp(m.clientY - off.y, a.y, innerHeight - 130);
      layout(g);
      p = plan(el, m.clientX, m.clientY);
      slot.hidden = !p;
      if (p) { setRect(slot, p.rect); slot.style.zIndex = g.z * 3; }
    }, ev => {
      el.classList.remove("moving"); slot.hidden = true;
      if (!moving) return;
      if (p && ev.type === "pointerup") join(el, p); else { fitArea(g); layout(g); }
    });
  });
  el.addEventListener("pointerdown", () => { const g = groupOf(el); if (g && g.z !== topZ) raise(g); });
  $("header button", el).onclick = () => { takeOut(el); el.remove(); };
}

/* ---------- Windows ---------- */
function content(title, note) {
  if (note) return sheet(note);
  if (title === "Launch checklist") return `<ul class="checks">${["Write the readme", "Pick a licence", "Record a short demo", "Ask three people to try it"].map((t, i) => `<li class="${i ? "" : "ticked"}">${t}</li>`).join("")}</ul>`;
  if (title === "Downloads") return `<div class="photos">${[20, 21, 20, 21, 20, 21].map(id => `<span>${art({ kind: id === 20 ? "photo" : "video" })}</span>`).join("")}</div>`;
  return sheet(title);
}
function showWindow(title, note) {
  let el = $$(".win").find(w => w.dataset.title === title);
  if (el) { if (note) $(".body", el).innerHTML = content(title, note); raise(groupOf(el)); return el; }
  el = document.createElement("section");
  el.className = "win"; el.dataset.title = title; el.setAttribute("aria-label", title);
  el.innerHTML = `<header><button aria-label="Close window"></button><b>${esc(title)}</b></header><div class="body">${content(title, note)}</div>`;
  layer.append(el); winEvents(el);
  const n = groups.length % 6, g = { x: Math.max(330, innerWidth / 2 - 230) + n * 28, y: 110 + n * 40, w: 390, h: 250, tree: { el } };
  groups.push(g); fitArea(g); raise(g);
  return el;
}
const layouts = {
  side: els => els.map(el => ({ el })).reduceRight((b, a, i) => ({ dir: "row", r: 1 / (els.length - i), a, b })),
  main: els => ({ dir: "row", r: .62, a: { el: els[0] }, b: els.slice(1).map(el => ({ el })).reduceRight((b, a, i) => ({ dir: "col", r: 1 / (els.length - 1 - i), a, b })) }),
  stack: els => els.map(el => ({ el })).reduceRight((b, a, i) => ({ dir: "col", r: 1 / (els.length - i), a, b })),
};
function fitAll(kind, first) {
  const els = [first, ...$$(".win").filter(w => w !== first)], a = area(), tree = layouts[kind](els);
  if (minOf(tree, "row") > a.w || minOf(tree, "col") > a.h) return toast("Too many windows for that layout");
  const old = groups.map(g => ({ x: g.x, y: g.y, w: g.w, h: g.h, z: g.z, tree: g.tree }));
  const restore = () => { groups.slice().forEach(dropGroup); old.forEach(o => { o.tree = leaves(o.tree).reduce((t, l) => l.el.isConnected ? t : t && without(t, l.el), o.tree); if (o.tree) { groups.push(o); layout(o); } }); $$(".win").filter(w => !groupOf(w)).forEach(el => { const g = { x: 360, y: 120, w: 390, h: 250, z: ++topZ, tree: { el } }; groups.push(g); layout(g); }); };
  groups.slice().forEach(dropGroup);
  const w = Math.min(a.w, 1040), h = Math.min(a.h, 620), g = { x: a.x + (a.w - w) / 2, y: a.y + (a.h - h) / 2, w, h, tree };
  groups.push(g); fitArea(g); raise(g); done("fit");
  toast(`Fitted ${els.length} windows together`, restore);
}
function openFit(el) {
  if (!enabled.fit) return toast("Fit windows is off in Mor settings");
  const n = $$(".win").length, joined = !groupOf(el).tree.el;
  const row = (k, t, d) => `<button class="row" data-fit="${k}">${icon(k)}<span>${t}<small>${d}</small></span></button>`;
  open("fit", $("header", el), "down", 262, head("Fit windows", n > 1 ? `${n} open windows` : "Open another window first") +
    (n > 1 ? row("side", "Side by side", "Equal columns") + (n > 2 ? row("main", "One large", "The rest stacked beside it") : "") + row("stack", "Stacked", "Equal rows") : "") +
    (joined ? row("apart", "Take this one out", "The others fill the space") : ""), { win: el });
}
panel.addEventListener("click", e => {
  const k = e.target.closest("[data-fit]")?.dataset.fit; if (!k) return;
  const el = state.win; close();
  if (k !== "apart") return fitAll(k, el);
  takeOut(el);
  const g = { x: innerWidth - 540, y: 90, w: 390, h: 250, tree: { el } }; groups.push(g); fitArea(g); raise(g);
});
$("#openThree").onclick = () => ["Downloads", "Launch checklist", "Swift documentation"].forEach(t => showWindow(t));
addEventListener("resize", () => groups.forEach(g => { fitArea(g); layout(g); }));
