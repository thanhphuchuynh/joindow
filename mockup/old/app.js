"use strict";
// Interactive mockup only: all files, windows and edits here are simulated.
const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const panel = $("#panel"), tail = $("#tail"), desk = $("#desk"), toastEl = $("#toast");

/* ---------- Data ---------- */
let nextId = 100;
const items = [
  { id: 1, name: "Work", kind: "folder", parent: 0 },
  { id: 2, name: "Personal", kind: "folder", parent: 0 },
  { id: 3, name: "Clients", kind: "folder", parent: 1 },
  { id: 4, name: "Finance", kind: "folder", parent: 1 },
  { id: 5, name: "Northwind", kind: "folder", parent: 3 },
  { id: 6, name: "Harbour Studio", kind: "folder", parent: 3 },
  { id: 7, name: "Contracts", kind: "folder", parent: 5 },
  { id: 8, name: "Invoices", kind: "folder", parent: 5 },
  { id: 9, name: "2026", kind: "folder", parent: 4 },
  { id: 10, name: "Travel", kind: "folder", parent: 2 },
  { id: 11, name: "Recipes", kind: "folder", parent: 2 },
  { id: 20, name: "Fern.heic", kind: "photo", parent: 0, mb: 4.2 },
  { id: 21, name: "Harbour walk.mov", kind: "video", parent: 0, mb: 86 },
  { id: 22, name: "Proposal.pdf", kind: "pdf", parent: 0, mb: 3.8 },
  { id: 23, name: "Terms.pdf", kind: "pdf", parent: 0, mb: 1.1 },
];
const shots = [
  { name: "Invoice 0148", text: "invoice total due northwind", when: "2 min ago" },
  { name: "Train times", text: "platform departure 09:42", when: "Today", k: "#287f83" },
  { name: "Error message", text: "build failed line 42", when: "Today", k: "#b43d4c" },
  { name: "Paint colours", text: "sage green sample", when: "Yesterday", k: "#719456" },
  { name: "Map to venue", text: "street entrance parking", when: "Yesterday", k: "#3b72a8" },
  { name: "From Linh’s iPhone", text: "airdrop beach", when: "AirDrop, Monday", k: "#d09c31" },
];
const icons = {
  folder: '<path d="M2 5h5l2 2h9v10H2z"/>', convert: '<path d="M3 7h12l-3-3M17 13H5l3 3"/>', resize: '<path d="M4 9V4h5M16 11v5h-5M4 4l12 12"/>',
  cut: '<circle cx="10" cy="7" r="3"/><path d="M4 17c0-7 12-7 12 0" stroke-dasharray="2 2.5"/>', text: '<path d="M4 6V4h12v2M10 4v12M7 16h6"/>',
  trim: '<path d="M5 3v14M15 3v14M5 7h10M5 13h10"/>', shrink: '<path d="M8 3v5H3M12 17v-5h5M8 8 3 3M12 12l5 5"/>', gif: '<rect x="2" y="5" width="16" height="10" rx="2"/><path d="m9 8 3 2-3 2z"/>',
  join: '<rect x="3" y="3" width="9" height="11"/><path d="M8 17h9V7"/>', lock: '<rect x="4" y="9" width="12" height="8" rx="2"/><path d="M7 9V6a3 3 0 0 1 6 0v3"/>',
  plus: '<path d="M10 4v12M4 10h12"/>', globe: '<circle cx="10" cy="10" r="7"/><path d="M3 10h14M10 3c5 5 5 9 0 14-5-5-5-9 0-14"/>',
  note: '<path d="M4 3h12v14H4zM7 7h6M7 11h4"/>', mail: '<path d="M2 5h16v11H2zM2 6l8 6 8-6"/>', music: '<path d="M7 15V4l9-2v11"/><circle cx="5" cy="15" r="2"/><circle cx="14" cy="13" r="2"/>',
  cloud: '<path d="M5 15a3 3 0 0 1 0-7 5 5 0 0 1 10 0 3.500 3.500 0 0 1 0 7z"/>',
  side: '<rect x="2" y="4" width="16" height="12" rx="2"/><path d="M10 4v12"/>', main: '<rect x="2" y="4" width="16" height="12" rx="2"/><path d="M12 4v12M12 10h6"/>',
  stack: '<rect x="2" y="4" width="16" height="12" rx="2"/><path d="M2 10h16"/>', apart: '<rect x="2" y="8" width="9" height="9" rx="2"/><path d="M12 8l5-5M13 3h4v4"/>',
  timer: '<circle cx="10" cy="11" r="6"/><path d="M10 8v3l2 2M8 2h4"/>',
};
const icon = n => `<svg viewBox="0 0 20 20" aria-hidden="true">${icons[n]}</svg>`;
const apps = [
  { name: "Files", icon: "folder", c: "#287f83", wins: ["Downloads", "Northwind", "Receipts (minimised)"] },
  { name: "Browser", icon: "globe", c: "#3b72a8", wins: ["Swift documentation", "Train tickets", "Issue tracker", "Weather"] },
  { name: "Notes", icon: "note", c: "#b7791f", wins: ["Launch checklist", "Meeting notes"] },
  { name: "Mail", icon: "mail", c: "#52636f", wins: ["Inbox", "New message"] },
  { name: "Music", icon: "music", c: "#b43d4c", wins: ["Evening playlist"] },
];
const features = { edit: "Quick file edits", folder: "Drop into folders", dock: "Find a window", shelf: "Screenshot shelf", menu: "Tidy menu bar", fit: "Fit windows together" };
const enabled = Object.fromEntries(Object.keys(features).map(k => [k, true]));
const actions = {
  photo: [["convert", "Convert", "PNG, JPEG or WebP"], ["resize", "Resize", "Make a smaller copy"], ["cut", "Remove background", "Keep the subject"], ["text", "Copy text", "Read words in the photo"]],
  video: [["trim", "Trim", "Pick a start and end"], ["shrink", "Compress", "Fit under a size"], ["gif", "Make a GIF", "Loop a short clip"]],
  pdf: [["join", "Combine", "Add another PDF"], ["shrink", "Shrink", "Make it easier to send"], ["lock", "Add password", "Lock a copy"]],
};

/* ---------- File artwork ---------- */
function art(f) {
  if (f.kind === "folder") return `<svg viewBox="0 0 80 62" stroke="none"><path fill="#3d8f99" d="M4 13q0-6 6-6h20l8 8h32q6 0 6 6v30H4z"/><rect x="4" y="20" width="72" height="38" rx="6" fill="#79bfc0"/></svg>`;
  if (f.kind === "photo") return `<svg viewBox="0 0 80 60" stroke="none">${f.nobg ? "" : '<rect width="80" height="60" rx="4" fill="#edc98d"/><path fill="#c98258" d="M0 46h80v10a4 4 0 0 1-4 4H4a4 4 0 0 1-4-4z"/>'}<path fill="#286447" d="M40 38C20 36 18 22 20 14c12 2 20 10 20 24 0-18 6-28 20-32 4 18-4 30-20 32"/><path fill="#4c8b5b" d="M40 38c-8-10-8-22-1-32 8 10 8 22 1 32"/><path fill="#f5eee4" d="M29 36h22l-4 18H33z"/><text x="40" y="47" text-anchor="middle" font-size="5" font-weight="700" fill="#174a4c">FERN</text></svg>`;
  if (f.kind === "video") return `<svg viewBox="0 0 80 54" stroke="none"><rect width="80" height="54" rx="5" fill="#102e3b"/><path fill="#6faab0" d="M6 6h68v42H6z"/><path fill="#285d6e" d="M6 34q18-8 34 0t34-2v16H6z"/><path fill="#f6eedb" d="m38 13 14 18H38zM35 18v13H25zM22 33h34l-5 6H28z"/></svg>`;
  if (f.kind === "shot") return `<svg viewBox="0 0 80 54" stroke="none"><rect width="80" height="54" rx="4" fill="#edf3ef"/><path fill="#ff7448" d="M8 9h22v5H8z"/><path fill="#a9bfb8" d="M8 21h62v4H8zM8 31h46v4H8zM8 41h54v4H8z"/></svg>`;
  return `<svg viewBox="0 0 48 60" stroke="none"><path fill="#f7faf8" d="M2 4q0-3 3-3h27l14 14v41q0 3-3 3H5q-3 0-3-3z"/><path fill="#c9d5d0" d="M32 1v14h14z"/><path fill="#cb493b" d="M9 23h18v5H9z"/><path fill="#a9bfb8" d="M9 34h30v3H9zM9 41h24v3H9z"/>${f.locked ? '<circle cx="36" cy="49" r="9" fill="#174a4c"/><path fill="#fff" d="M32 48h8v6h-8zM33 48v-2a3 3 0 0 1 6 0v2h-1.500v-2a1.500 1.500 0 0 0-3 0v2z"/>' : ""}</svg>`;
}
const byId = id => items.find(i => i.id === id);
const kids = id => items.filter(i => i.parent === id);
const path = id => { const out = []; for (let f = byId(id); f; f = byId(f.parent)) out.unshift(f.name); return out.join(" / "); };
const size = f => f.mb >= 1 ? `${+f.mb.toFixed(1)} MB` : `${Math.max(1, Math.round((f.mb || .4) * 1000))} KB`;

function render(freshId) {
  const h = innerHeight - 140, rows = Math.max(3, Math.floor(h / 104));
  desk.innerHTML = kids(0).map((f, i) => {
    const x = f.x ?? innerWidth - 126 - Math.floor(i / rows) * 116, y = f.y ?? 14 + (i % rows) * 104;
    return `<button class="item ${f.id === freshId ? "fresh" : ""}" data-id="${f.id}" style="left:${x}px;top:${y}px"><span class="thumb">${art(f)}</span><span class="name">${esc(f.name)}</span></button>`;
  }).join("");
}

/* ---------- Panel ---------- */
let state = null, closeTimer, toastTimer;
function open(type, anchor, side, width, html, extra = {}) {
  clearTimeout(closeTimer);
  $$(".on").forEach(e => e.classList.remove("on"));
  const fresh = !state || state.type !== type || state.anchor !== anchor;
  state = { type, anchor, side, width, rect: anchor.getBoundingClientRect(), ...extra };
  if (anchor.matches("#edge,.app,.status button")) anchor.classList.add("on");
  panel.style.width = width + "px";
  panel.innerHTML = html;
  panel.hidden = false;
  if (fresh) { panel.style.animation = "none"; panel.offsetWidth; panel.style.animation = ""; }
  place();
}
function place() {
  if (!state) return;
  const r = state.rect, w = state.width, h = panel.offsetHeight, gap = 12;
  let side = state.side;
  if (side === "auto") side = r.left - w - gap > 10 ? "left" : "right";
  const cx = r.left + r.width / 2, cy = side === "left" || side === "right" ? Math.min(r.top + 40, r.top + r.height / 2) : 0;
  let x, y;
  if (side === "left") [x, y] = [r.left - w - gap, cy - 50];
  if (side === "right") [x, y] = [r.right + gap, cy - (r.height > 200 ? h / 2 : 50)];
  if (side === "up") [x, y] = [cx - w / 2, r.top - h - gap];
  if (side === "down") [x, y] = [cx - w / 2, r.bottom + gap];
  x = Math.max(10, Math.min(innerWidth - w - 10, x));
  y = Math.max(36, Math.min(innerHeight - h - 10, y));
  panel.style.left = x + "px"; panel.style.top = y + "px";
  const vertical = side === "up" || side === "down";
  const ty = r.height > 200 ? y + h / 2 : cy;
  panel.style.setProperty("--ox", vertical ? cx - x + "px" : side === "left" ? "100%" : "0%");
  panel.style.setProperty("--oy", vertical ? (side === "up" ? "100%" : "0%") : ty - y + "px");
  Object.assign(tail.style, vertical
    ? { display: "block", left: cx - 11 + "px", top: (side === "up" ? y + h - 2 : y - 2) + "px", width: "22px", height: "4px" }
    : { display: "block", left: (side === "left" ? x + w - 2 : x - 2) + "px", top: ty - 11 + "px", width: "4px", height: "22px" });
}
function close() {
  clearTimeout(closeTimer); state = null; panel.hidden = true; tail.style.display = "none";
  $$(".on,.item.target").forEach(e => e.classList.remove("on", "target"));
}
const closeSoon = () => { clearTimeout(closeTimer); closeTimer = setTimeout(close, 320); };
function done(step) { $(`[data-step=${step}]`)?.classList.add("done"); }
function toast(msg, undo) {
  clearTimeout(toastTimer);
  toastEl.innerHTML = `<span>${esc(msg)}</span>${undo ? "<button>Undo</button>" : ""}`;
  toastEl.hidden = false;
  if (undo) $("button", toastEl).onclick = () => { undo(); render(); toast("Undone"); };
  toastTimer = setTimeout(() => toastEl.hidden = true, undo ? 8000 : 2600);
}
const head = (title, sub, back) => `<div class="head">${back ? `<button class="back" data-back aria-label="Back">‹</button>` : ""}<div><b>${esc(title)}</b>${sub ? `<small>${esc(sub)}</small>` : ""}</div></div>`;

/* ---------- 1. Quick edits ---------- */
function openEdit(f, anchor) {
  if (!enabled.edit) return toast("Quick file edits are off in Mor settings");
  if (!actions[f.kind]) return toast("Quick edits work on photos, videos and PDFs");
  open("edit", anchor, "auto", 278, head(f.name, size(f)) + `<div class="preview ${f.nobg ? "clear" : ""}">${art(f)}</div>` +
    actions[f.kind].map(([k, t, d]) => `<button class="row" data-act="${k}">${icon(k)}<span>${t}<small>${d}</small></span></button>`).join(""), { file: f });
}
const chipSets = {
  convert: ["PNG", "JPEG", "WebP"], resize: ["75%", "50%", "25%"],
  shrink: { video: ["50 MB", "25 MB", "10 MB"], pdf: ["Best", "Balanced", "Smallest"] }, gif: ["Small", "Medium", "Large"],
};
function openAction(k) {
  const { file: f, anchor } = state, title = actions[f.kind].find(a => a[0] === k)[1];
  if (k === "text") { close(); done("edit"); return toast("Copied “FERN” from the photo"); }
  let body = `<div class="preview ${k === "cut" || f.nobg ? "clear" : ""}">${art(k === "cut" ? { ...f, nobg: true } : f)}</div>`, disabled = "";
  const chips = Array.isArray(chipSets[k]) ? chipSets[k] : chipSets[k]?.[f.kind];
  if (chips) body += `<div class="chips">${chips.map((c, i) => `<button data-chip="${c}" aria-pressed="${i === (k === "convert" ? 0 : 1)}">${c}</button>`).join("")}</div>`;
  if (k === "trim") body += `<label class="range">Start<input id="from" type="range" max="41" value="6"><output>0:06</output></label><label class="range">End<input id="to" type="range" min="1" max="42" value="24"><output>0:24</output></label>`;
  if (k === "lock") { body += `<input class="search" id="pass" type="password" placeholder="Password" aria-label="Password" autocomplete="new-password">`; disabled = "disabled"; }
  if (k === "join") {
    const others = kids(0).filter(i => i.kind === "pdf" && i !== f);
    body += others.length ? `<p class="tip">Add to the end:</p><div class="chips">${others.slice(0, 3).map((o, i) => `<button data-chip="${esc(o.name)}" aria-pressed="${!i}">${esc(o.name)}</button>`).join("")}</div>` : `<p class="tip">Put another PDF on the desktop first.</p>`;
    if (!others.length) disabled = "disabled";
  }
  open("edit", anchor, "auto", 278, head(title, f.name, true) + body + `<button class="go" data-save ${disabled}>Save a copy</button>`, { file: f, act: k });
  $("#pass")?.focus();
}
function saveEdit() {
  const { file: f, act: k } = state, chip = $('[aria-pressed=true]', panel)?.dataset.chip;
  const dot = f.name.lastIndexOf("."), base = f.name.slice(0, dot);
  let ext = f.name.slice(dot + 1), suffix = "", extra = {}, mb = f.mb;
  if (k === "convert") ext = { PNG: "png", JPEG: "jpg", WebP: "webp" }[chip];
  if (k === "resize") { suffix = " " + chip; mb *= (parseInt(chip) / 100) ** 2; }
  if (k === "cut") { suffix = " cutout"; ext = "png"; extra.nobg = true; }
  if (k === "trim") { suffix = " trimmed"; mb *= ($("#to").value - $("#from").value) / 42; }
  if (k === "shrink") { suffix = " small"; mb = f.kind === "video" ? Math.min(mb, parseInt(chip) * .96) : mb * { Best: .7, Balanced: .45, Smallest: .2 }[chip]; }
  if (k === "gif") { ext = "gif"; mb = { Small: 2, Medium: 5, Large: 11 }[chip]; }
  if (k === "join") { suffix = " combined"; mb += items.find(i => i.name === chip).mb; }
  if (k === "lock") { suffix = " locked"; extra.locked = true; }
  let name = `${base}${suffix}.${ext}`, n = 2;
  while (items.some(i => i.parent === f.parent && i.name === name)) name = `${base}${suffix} ${n++}.${ext}`;
  const copy = { ...f, ...extra, id: nextId++, name, mb, x: undefined, y: undefined };
  items.push(copy); close(); render(copy.id); done("edit");
  toast(`Saved ${name}, ${size(copy)}`, () => items.splice(items.indexOf(copy), 1));
}

/* ---------- 2. Folders ---------- */
function openFolder(id, anchor, query = "") {
  const under = root => kids(root).flatMap(c => c.kind === "folder" ? [c, ...under(c.id)] : []);
  const list = query ? under(id).filter(f => f.name.toLowerCase().includes(query.toLowerCase())) : kids(id);
  const f = byId(id), dragging = !!drag?.moving;
  const rows = list.map(c => c.kind === "folder"
    ? `<button class="row" data-folder="${c.id}">${icon("folder")}<span>${esc(c.name)}${query ? `<small>${esc(path(c.parent))}</small>` : ""}</span>${kids(c.id).length ? "›" : ""}</button>`
    : `<div class="row">${icon("note")}<span>${esc(c.name)}</span></div>`).join("");
  open("folder", anchor, "auto", 264, head(f.name, query ? `Matching “${query}”` : path(f.parent) || "Desktop", f.parent !== 0) +
    (rows || `<p class="tip">${query ? "No folder by that name." : "This folder is empty."}</p>`) +
    (dragging ? `<button class="row" data-new="${id}">${icon("plus")}<span>New folder here</span></button><p class="tip">Let go to file it here. Type to search.</p>` : ""), { folder: id, query });
}
function move(f, to, newFolder) {
  const old = { parent: f.parent, x: f.x, y: f.y }, isNew = !items.includes(f);
  let made;
  if (newFolder) {
    let name = "New folder", n = 2;
    while (kids(to).some(i => i.name === name)) name = `New folder ${n++}`;
    made = { id: nextId++, name, kind: "folder", parent: to }; items.push(made); to = made.id;
  }
  if (isNew) items.push(f);
  Object.assign(f, { parent: to, x: undefined, y: undefined });
  render(); done("folder");
  toast(`Moved ${f.name} to ${path(to)}`, () => {
    if (isNew) items.splice(items.indexOf(f), 1); else Object.assign(f, old);
    if (made) items.splice(items.indexOf(made), 1);
  });
}

/* ---------- 3. Dock ---------- */
$("#dock").innerHTML = apps.map((a, i) => `<button class="app" data-app="${i}" style="--c:${a.c}" aria-label="${a.name}">${icon(a.icon)}</button>`).join("");
const sheet = (t, k) => `<div class="shot" style="--k:${k || "#ff7448"}">${esc(t)}<i></i><i></i><i></i></div>`;
function openDock(anchor) {
  if (!enabled.dock) return;
  const a = apps[anchor.dataset.app];
  open("dock", anchor, "up", 330, head(a.name, drag?.moving ? "Let go on a window" : `${a.wins.length} ${a.wins.length === 1 ? "window" : "windows"}`) +
    (drag?.moving ? "" : `<input class="search" placeholder="Filter windows" aria-label="Filter windows">`) +
    `<div class="tiles">${a.wins.map(w => `<button class="tile" data-win="${esc(w)}" data-find="${esc(w.toLowerCase())}">${sheet(w, a.c)}<span>${esc(w)}</span></button>`).join("")}</div><p class="tip" data-empty hidden>No matching window.</p>`);
  if (!drag) $(".search", panel).focus();
  done("dock");
}
/* ---------- 4. Shelf ---------- */
function openShelf() {
  if (!enabled.shelf) return;
  open("shelf", $("#edge"), "right", 312, head("Screenshots and AirDrops", "Drag one to the desktop or a folder") +
    `<input class="search" placeholder="Search words inside" aria-label="Search words inside screenshots"><div class="tiles">` +
    shots.map((s, i) => `<button class="tile" data-shot="${i}" data-find="${esc((s.name + " " + s.text).toLowerCase())}">${sheet(s.name, s.k)}<span>${esc(s.name)}</span><small>${s.when}</small></button>`).join("") + `</div><p class="tip" data-empty hidden>No screenshot has those words.</p>`);
  $(".search", panel).focus(); done("shelf");
}

/* ---------- 5. Menu bar and settings ---------- */
function openMenu() {
  if (!enabled.menu) return;
  open("menu", $("#arrow"), "down", 250, head("Tucked away") + [["cloud", "Cloud Drive", "Up to date"], ["timer", "Focus Timer", "18 minutes left"], ["lock", "Password Vault", "Locked"], ["music", "Now Playing", "Evening playlist"]]
    .map(([i, n, d]) => `<button class="row" data-status="${n}">${icon(i)}<span>${n}<small>${d}</small></span></button>`).join(""));
  done("menu");
}
function openSettings() {
  const look = document.documentElement.dataset.look;
  open("settings", $("#mor"), "down", 280, head("Mor") + `<div class="chips">${["glass", "graphite", "light"].map(l => `<button data-look-set="${l}" aria-pressed="${l === look}">${l[0].toUpperCase() + l.slice(1)}</button>`).join("")}</div>` +
    Object.entries(features).map(([k, n]) => `<label class="row"><span>${n}</span><input type="checkbox" data-feature="${k}" ${enabled[k] ? "checked" : ""}></label>`).join(""));
}

/* ---------- Hover ---------- */
let hoverTimer;
function dwell(el, ms, fn) {
  el.addEventListener("pointerenter", () => { if (drag) return; clearTimeout(hoverTimer); hoverTimer = setTimeout(fn, ms); });
  el.addEventListener("pointerleave", () => { clearTimeout(hoverTimer); if (!drag && state?.anchor === el && state.type !== "settings") closeSoon(); });
  el.addEventListener("click", fn);
}
$$(".app").forEach(a => dwell(a, 220, () => openDock(a)));
dwell($("#edge"), 160, openShelf);
dwell($("#arrow"), 180, openMenu);
$("#mor").onclick = openSettings;
panel.addEventListener("pointerenter", () => clearTimeout(closeTimer));
panel.addEventListener("pointerleave", () => { if (!drag && ["dock", "shelf", "menu"].includes(state?.type)) closeSoon(); });

/* ---------- Panel events ---------- */
panel.addEventListener("click", e => {
  const b = e.target.closest("button"); if (!b || !state) return;
  const d = b.dataset;
  if (d.act) openAction(d.act);
  else if ("back" in d) state.type === "edit" ? openEdit(state.file, state.anchor) : openFolder(byId(state.folder).parent, state.anchor);
  else if (d.chip) $$("[data-chip]", panel).forEach(c => c.setAttribute("aria-pressed", c === b));
  else if ("save" in d) saveEdit();
  else if (d.folder) openFolder(+d.folder, state.anchor);
  else if (d.win) { close(); showWindow(d.win); }
  else if (d.status) { close(); toast(`${d.status} would open here`); }
  else if (d.lookSet) { document.documentElement.dataset.look = d.lookSet; openSettings(); }
});
panel.addEventListener("input", e => {
  const t = e.target;
  if (t.dataset.feature) { enabled[t.dataset.feature] = t.checked; $("#arrow").hidden = !enabled.menu; state.rect = $("#mor").getBoundingClientRect(); place(); }
  else if (t.id === "pass") $("[data-save]").disabled = !t.value;
  else if (t.type === "range") {
    const a = $("#from"), b = $("#to");
    if (+a.value >= +b.value) t === a ? a.value = b.value - 1 : b.value = +a.value + 1;
    [a, b].forEach(r => r.nextElementSibling.textContent = `0:${r.value.padStart(2, "0")}`);
  } else if (t.classList.contains("search")) {
    const q = t.value.trim().toLowerCase(); let n = 0;
    $$("[data-find]", panel).forEach(x => { x.hidden = !x.dataset.find.includes(q); if (!x.hidden) n++; });
    $("[data-empty]", panel).hidden = n > 0;
    place();
  }
});

/* ---------- Drag ---------- */
let drag = null, springTimer, springKey = null, leaveTimer = null;
document.addEventListener("pointerdown", e => {
  if (e.button) return;
  const it = e.target.closest(".item"), sh = e.target.closest("[data-shot]");
  if (!panel.hidden && !panel.contains(e.target) && !e.target.closest("#edge,.app,.status button")) close();
  if (it) drag = { file: byId(+it.dataset.id), el: it, sx: e.clientX, sy: e.clientY };
  else if (sh) { const s = shots[sh.dataset.shot]; drag = { shot: true, file: { name: s.name + ".png", kind: "shot", mb: .4, id: nextId++ }, el: sh, sx: e.clientX, sy: e.clientY }; }
});
function spring(key, ms, fn) {
  if (key === springKey) return;
  clearTimeout(springTimer); springKey = key;
  if (key) springTimer = setTimeout(fn, ms);
}
function hit(e) { return document.elementFromPoint(e.clientX, e.clientY); }
document.addEventListener("pointermove", e => {
  pointer = e;
  if (!drag) return;
  if (!drag.moving) {
    if (Math.hypot(e.clientX - drag.sx, e.clientY - drag.sy) < 5) return;
    drag.moving = true; drag.el.classList.add("lifted"); close(); clearTimeout(hoverTimer);
    drag.ghost = document.createElement("div"); drag.ghost.className = "ghost thumb"; drag.ghost.innerHTML = art(drag.file); document.body.append(drag.ghost);
  }
  drag.ghost.style.left = e.clientX + "px"; drag.ghost.style.top = e.clientY + "px";
  const el = hit(e), folder = el?.closest(".item"), row = el?.closest("[data-folder],[data-new],[data-win]"), app = el?.closest(".app"), back = el?.closest("[data-back]");
  $$(".target").forEach(x => x.classList.remove("target"));
  const f = folder && byId(+folder.dataset.id), validFolder = f?.kind === "folder" && f !== drag.file;
  if (validFolder) {
    folder.classList.add("target");
    if (state?.anchor !== folder) spring("f" + f.id, 450, () => enabled.folder && openFolder(f.id, folder));
  } else if (row) {
    row.classList.add("target");
    if (row.dataset.folder && +row.dataset.folder !== drag.file.id) spring("r" + row.dataset.folder, 550, () => state && openFolder(+row.dataset.folder, state.anchor));
    else spring(null);
  } else if (back && state?.type === "folder") spring("b" + state.folder, 450, () => state && openFolder(byId(state.folder).parent, state.anchor));
  else if (app) spring("a" + app.dataset.app, 400, () => openDock(app));
  else spring(null);
  const inside = panel.contains(el) || state?.anchor.contains(el);
  if (state && !inside) leaveTimer ??= setTimeout(() => { close(); leaveTimer = null; }, 450);
  else { clearTimeout(leaveTimer); leaveTimer = null; }
});
function endDrag() {
  drag?.ghost?.remove(); drag?.el.classList.remove("lifted"); drag = null;
  spring(null); clearTimeout(leaveTimer); leaveTimer = null;
}
const inTree = (f, to) => { for (let p = byId(to); p; p = byId(p.parent)) if (p === f) return true; return false; };
document.addEventListener("pointerup", e => {
  if (!drag) return;
  const { file, moving, shot } = drag;
  if (!moving) return endDrag();
  const el = hit(e), icon = el?.closest(".item"), win = el?.closest("[data-win]"), row = el?.closest("[data-folder]"), make = el?.closest("[data-new]"), inPanel = panel.contains(el);
  const here = state?.type === "folder" ? state.folder : null, over = icon && byId(+icon.dataset.id);
  endDrag();
  let to = over?.kind === "folder" && over !== file ? over.id : row ? +row.dataset.folder : inPanel ? here : null;
  close();
  if (win) { showWindow(win.dataset.win, `${file.name} added`); return toast(`Dropped ${file.name} into ${win.dataset.win}`); }
  if (to != null) return inTree(file, to) ? toast("A folder can’t go inside itself") : move(file, to, !!make);
  if (inPanel || el?.closest("#dock,.menubar,#guide")) return render();
  if (shot) items.push(file);
  Object.assign(file, { parent: 0, x: Math.max(8, Math.min(innerWidth - 112, e.clientX - 52)), y: Math.max(4, Math.min(innerHeight - 200, e.clientY - 70)) });
  render();
});
document.addEventListener("pointercancel", () => { endDrag(); close(); });

/* ---------- Shortcut and keys ---------- */
let pointer = null, lastAlt = 0;
function trigger(el) {
  const it = el?.closest(".item"), app = el?.closest(".app"), win = el?.closest(".win");
  if (it) { const f = byId(+it.dataset.id); f.kind === "folder" ? enabled.folder && openFolder(f.id, it) : openEdit(f, it); }
  else if (app) openDock(app);
  else if (win) openFit(win);
  else if (el?.closest(".menubar")) openMenu();
  else if (pointer?.clientX < 24) openShelf();
  else toast("Point at a file, folder, window, Dock app or screen edge");
}
addEventListener("keydown", e => {
  if (e.key === "Alt" && !e.repeat) {
    e.preventDefault();
    const now = performance.now();
    if (now - lastAlt < 420) { lastAlt = 0; const f = document.activeElement?.closest(".item:focus-visible"); trigger(f || (pointer && hit(pointer))); }
    else lastAlt = now;
    return;
  }
  lastAlt = 0;
  if (e.key === "Escape") { if (drag) endDrag(); close(); return; }
  if (drag?.moving && state?.type === "folder" && (e.key.length === 1 || e.key === "Backspace")) {
    e.preventDefault(); openFolder(state.folder, state.anchor, e.key === "Backspace" ? state.query.slice(0, -1) : state.query + e.key);
  } else if (e.key === "Enter" && e.target.id === "pass" && e.target.value) saveEdit();
});
document.addEventListener("contextmenu", e => { e.preventDefault(); const it = e.target.closest(".item,.win"); if (it) trigger(it); });
document.addEventListener("dblclick", e => { const it = e.target.closest(".item"); if (it && byId(+it.dataset.id).kind === "folder") trigger(it); });
addEventListener("resize", () => { close(); render(); });
$("#guideToggle").onclick = e => { const c = $("#guide").classList.toggle("closed"); e.target.textContent = c ? "Show" : "Hide"; e.target.setAttribute("aria-expanded", !c); };
const tick = () => $("#time").textContent = new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
tick(); setInterval(tick, 10000); render();
