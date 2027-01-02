// The pictures of one screen, with the measures of the part that is pressed.
// window.SCREEN comes from web.py. A box is [name, kind, x, y, width, height, in, state],
// a text is [box, x, line, width, words, style], and all lengths are points.
(() => {
  const S = window.SCREEN, $ = id => document.getElementById(id), form = $("choose"), stage = $("stage")
  const STATES = { chosen: "Chosen", main: "The main button", alarm: "An alarm", off: "Off", pointer: "The pointer is on it", pressed: "Pressed", focus: "Selected with the keyboard" }
  const esc = t => String(t).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c])
  const names = list => list.map(x => x.name)
  const devices = names(S.sizes), moments = S.moments.length ? names(S.moments) : [""]
  const now = { device: "", moment: "", light: "day", zoom: "fit", whole: false, part: "" }

  // The address says what is shown, so each choice has its own link.
  function read() {
    const a = new URLSearchParams(location.hash.slice(1)), one = (k, all, other) => all.includes(a.get(k)) ? a.get(k) : other
    now.device = one("device", devices, innerWidth < 700 && devices.includes("phone") ? "phone" : devices[0])
    now.moment = one("moment", moments, moments.includes("open") ? "open" : moments[0])
    now.light = one("light", ["day", "night"], "day")
    now.zoom = one("zoom", ["fit", "real"], "fit")
    now.whole = a.get("whole") === "1"
    now.part = a.get("part") || ""
  }
  const link = other => {
    const n = { ...now, ...other }, a = new URLSearchParams({ device: n.device, moment: n.moment, light: n.light })
    if (n.zoom === "real") a.set("zoom", "real")
    if (n.whole) a.set("whole", "1")
    if (n.part) a.set("part", n.part)
    return "#" + a
  }
  const key = (d, m) => d + "/" + m
  const shotNow = () => now.whole && S.shots[key(now.device, now.moment) + "/all"] || S.shots[key(now.device, now.moment)]
  const at = () => now.light === "night" ? 1 : 0

  // One picture: the chart, the screen with its clear ground, and the device over it.
  function picture(s, words, lazy) {
    return `<span class="mini ${now.light}" style="--w:${s.w};--h:${s.h}"><img class="map" src="img/map-${now.light}.webp" alt=""><img class="shot" src="img/${s.f[at()]}" width="${s.w}" height="${s.h}" alt="${esc(words)}"${lazy ? ' loading="lazy"' : ""}>${s.o[at()] ? `<svg viewBox="0 0 ${s.w} ${s.h}" aria-hidden="true">${s.o[at()]}</svg>` : ""}</span>`
  }

  // What a part is called: its first words, or else its name in the file
  // What a part is called that has no words of its own
  const NAMES = { top: "Chart bar", boat: "Boat bar", less: "Zoom out", closer: "Zoom in", over: "Rows below the chart bar", says: "Above the boat bar" }
  const label = (s, b) => s.t.filter((t, i, all) => t[0] === b[0] && t[5] === all.find(o => o[0] === b[0])[5]).map(t => t[4]).join(" ") || NAMES[b[0]] || b[0].replace(/-(sign|phone)$/, "").replace(/-/g, " ").replace(/^./, c => c.toUpperCase())
  const kind = b => S.kinds[b[1]] || b[1][0].toUpperCase() + b[1].slice(1)
  const shown = s => s.b.filter(b => b[4] > 1 && b[5] > 1)
  const overlap = (a, b, c, d) => Math.min(b, d) - Math.max(a, c) > 0

  // The free space on each side: to the nearest neighbor in the same group, or else to the edge of the group.
  function spaces(s, b) {
    const [, , x, y, w, h, where] = b, out = s.b.find(o => o[0] === where), box = out ? out.slice(2, 6) : [0, 0, s.w, s.h]
    const near = { left: [x - box[0]], right: [box[0] + box[2] - x - w], top: [y - box[1]], foot: [box[1] + box[3] - y - h] }
    for (const k in near) near[k].push(out ? "the edge of " + label(s, out) : "the edge of the window")
    for (const o of shown(s)) {
      if (o === b || o[6] !== where) continue
      const [, , X, Y, W, H] = o, take = (k, d) => { if (d >= 0 && d < near[k][0]) near[k] = [d, label(s, o)] }
      if (overlap(y, y + h, Y, Y + H)) { take("left", x - X - W); take("right", X - x - w) }
      if (overlap(x, x + w, X, X + W)) { take("top", y - Y - H); take("foot", Y - y - h) }
    }
    return near
  }

  // The measures. They are as big on a small picture as on a big one, and no label covers another.
  function measures(s, b) {
    const k = stage.querySelector(".mini").getBoundingClientRect().width / s.w, u = 1 / k
    const [, , x, y, w, h] = b, near = spaces(s, b), placed = [[x, y, w, h]], low = []
    let lines = "", labels = ""
    const line = (c, x1, y1, x2, y2) => { lines += `<path class="halo" d="M${x1} ${y1}L${x2} ${y2}" stroke-width="${4 * u}"/><path class="${c}" d="M${x1} ${y1}L${x2} ${y2}" stroke-width="${2 * u}"/>` }
    const put = (c, text, px, py, free) => {
      const W = (text.length * 7 + 10) * u, H = 18 * u, steps = []
      for (let r = 0; r < 14; r++) for (const [dx, dy] of [[0, -1], [0, 1], [-1, 0], [1, 0], [-1, -1], [1, -1], [-1, 1], [1, 1]]) steps.push([px + dx * r * 10 * u, py + dy * r * 10 * u])
      const keep = (v, a, z) => Math.max(a, Math.min(z, v))
      let best = null
      for (const [cx, cy] of steps) {
        const X = keep(cx - W / 2, 2 * u, s.w - W - 2 * u), Y = keep(cy - H / 2, 2 * u, s.h - H - 2 * u)
        best ||= [X, Y]
        if (!placed.slice(free ? 1 : 0).some(p => overlap(X, X + W, p[0], p[0] + p[2]) && overlap(Y, Y + H, p[1], p[1] + p[3]))) { best = [X, Y]; break }
      }
      const [X, Y] = best
      placed.push([X, Y, W, H])
      if (Math.hypot(X + W / 2 - px, Y + H / 2 - py) > 14 * u) lines += `<path class="${c} thin" d="M${px} ${py}L${X + W / 2} ${Y + H / 2}" stroke-width="${u}"/>`
      labels += `<rect class="${c}" x="${X}" y="${Y}" width="${W}" height="${H}" rx="${3 * u}"/><text x="${X + W / 2}" y="${Y + 13 * u}" font-size="${12 * u}" text-anchor="middle">${esc(text)}</text>`
    }
    const mx = x + w / 2, my = y + h / 2
    for (const [name, x1, y1, x2, y2] of [["left", x - near.left[0], my, x, my], ["right", x + w, my, x + w + near.right[0], my], ["top", mx, y - near.top[0], mx, y], ["foot", mx, y + h, mx, y + h + near.foot[0]]])
      if (near[name][0] > 0) { line("green", x1, y1, x2, y2); low.push([near[name][0], (x1 + x2) / 2, (y1 + y2) / 2]) }
    lines += `<rect class="halo" x="${x}" y="${y}" width="${w}" height="${h}" fill="none" stroke-width="${4 * u}"/><rect class="red" x="${x}" y="${y}" width="${w}" height="${h}" fill="none" stroke-width="${2 * u}"/>`
    for (const t of s.t) if (t[0] === b[0]) line("violet", t[1], t[2] + 1, t[1] + t[3], t[2] + 1)
    put("red", String(w), mx, y - 12 * u); put("red", String(h), x - 16 * u, my)
    for (const [n, px, py] of low) put("green", String(n), px, py)
    return `<g class="lines">${lines}</g><g class="labels">${labels}</g>`
  }

  function partWords(s, b) {
    if (!b) return "<p>Press a part to see its measures.</p>"
    const [name, , x, y, w, h, , state] = b, near = spaces(s, b), texts = s.t.filter(t => t[0] === name)
    return `<h2 class="small">${esc(label(s, b))}</h2><p>${esc(kind(b))}${STATES[state] ? ". " + STATES[state] : ""}. Its name in the design file is <code>${esc(name)}</code>.</p>
<dl><dt><i class="key red"></i>Size</dt><dd>${w} wide, ${h} high</dd><dt>Place</dt><dd>${x} from the left, ${y} from the top</dd>
<dt><i class="key green"></i>Free space</dt><dd><ul>${[["left", "Left"], ["right", "Right"], ["top", "Above"], ["foot", "Below"]].map(([k, t]) => `<li>${t} ${near[k][0]} to ${esc(near[k][1])}</li>`).join("")}</ul></dd>
${texts.length ? `<dt><i class="key violet"></i>Text</dt><dd><ul>${texts.map(t => `<li>${esc(t[4])}: ${esc(S.styles[t[5]] || "")} (${esc(t[5])})</li>`).join("")}</ul></dd>` : ""}</dl>`
  }

  function choose(name) {
    now.part = name
    history.replaceState(null, "", link())
    mark()
  }
  function mark() {
    const s = shotNow()
    if (!s) return
    const b = s.b.find(b => b[0] === now.part), svg = stage.querySelector("svg.measures")
    svg.querySelector(".draw").innerHTML = b ? measures(s, b) : ""
    $("part").innerHTML = partWords(s, b)
    for (const r of $("parts").querySelectorAll("button")) r.setAttribute("aria-pressed", r.dataset.part === now.part)
  }

  function show() {
    const s = shotNow(), size = S.sizes.find(z => z.name === now.device), moment = S.moments.find(m => m.name === now.moment), for_ = moment ? moment.for : S.name
    form.device.value = now.device; form.moment.value = now.moment; form.light.value = now.light; form.zoom.value = now.zoom; form.whole.checked = now.whole
    $("whole").hidden = !S.shots[key(now.device, now.moment) + "/all"]
    const i = moments.indexOf(now.moment)
    $("before").disabled = i === 0; $("after").disabled = i === moments.length - 1
    $("said").textContent = `${for_}. ${size.title}, ${size.w} by ${size.h}, for a ${size.hand}.` + (now.light === "night" ? " The app has the same colors at dusk and at night. The chart here is the one for the night." : "")
    stage.className = "stage " + now.zoom
    stage.tabIndex = now.zoom === "real" ? 0 : -1
    if (!s) { stage.innerHTML = "<p>This screen has no picture for this choice.</p>"; $("part").innerHTML = $("parts").innerHTML = "" } else {
      stage.style.setProperty("--w", s.w); stage.style.setProperty("--h", s.h)
      stage.innerHTML = picture(s, `${S.name}, ${for_}, ${size.title}`)
      stage.querySelector(".mini").insertAdjacentHTML("beforeend", `<svg class="measures" viewBox="0 0 ${s.w} ${s.h}" aria-hidden="true">${shown(s).map(b => `<rect class="hit" data-part="${esc(b[0])}" x="${b[2]}" y="${b[3]}" width="${b[4]}" height="${b[5]}"/>`).join("")}<g class="draw"></g></svg>`)
      $("parts").innerHTML = shown(s).map(b => `<tr><td><button type="button" data-part="${esc(b[0])}">${esc(label(s, b))}</button><small>${esc(kind(b))}</small></td>${b.slice(2, 6).map(n => `<td>${n}</td>`).join("")}</tr>`).join("")
      mark()
    }
    const card = (d, m, title, chosen) => { const s = S.shots[key(d, m)]; return s ? `<li><a href="${esc(link({ device: d, moment: m, part: "" }))}"${chosen ? ' aria-current="true"' : ""}>${picture(s, "", true)}<span>${esc(title)}</span></a></li>` : "" }
    $("each-moment").innerHTML = S.moments.map(m => card(now.device, m.name, m.for, m.name === now.moment)).join("")
    $("each-moment").className = "minis" + (size.w > size.h ? " wide" : "")
    $("each-device").innerHTML = S.sizes.map(z => card(z.name, now.moment, z.title, z.name === now.device)).join("")
  }
  function go(change) {
    Object.assign(now, change)
    history.replaceState(null, "", link())
    show()
  }

  const option = (v, t) => `<option value="${esc(v)}">${esc(t)}</option>`
  form.device.innerHTML = S.sizes.map(z => option(z.name, `${z.title} (${z.w} by ${z.h})`)).join("")
  form.moment.innerHTML = S.moments.map(m => option(m.name, m.for)).join("")
  form.addEventListener("submit", e => e.preventDefault())
  form.addEventListener("change", () => go({ device: form.device.value, moment: form.moment.value, light: form.light.value, zoom: form.zoom.value, whole: form.whole.checked }))
  const step = n => { const m = moments[moments.indexOf(now.moment) + n]; if (m !== undefined) go({ moment: m }) }
  $("before").addEventListener("click", () => step(-1))
  $("after").addEventListener("click", () => step(1))
  addEventListener("keydown", e => {
    if (e.altKey || e.ctrlKey || e.metaKey || e.shiftKey || e.target.closest("select")) return
    const arrows = !e.target.closest("input, .stage.real, .scroll")   // There the arrows have their own use
    if (e.key === "ArrowLeft" && arrows) step(-1); else if (e.key === "ArrowRight" && arrows) step(1); else if (e.key === "Escape" && now.part) choose(""); else return
    e.preventDefault()
  })
  const press = e => { const b = e.target.closest("[data-part]"); if (b) choose(b.dataset.part === now.part ? "" : b.dataset.part) }
  stage.addEventListener("click", press)
  $("parts").addEventListener("click", press)
  $("copy").addEventListener("click", async () => {
    history.replaceState(null, "", link())
    try { await navigator.clipboard.writeText(location.href); $("copy").textContent = "Copied" } catch { $("copy").textContent = "Copy the address of this page" }
    setTimeout(() => { $("copy").textContent = "Copy a link to this view" }, 2500)
  })
  addEventListener("hashchange", () => { read(); show(); $("viewer").scrollIntoView() })
  let wide = 0
  new ResizeObserver(() => { const w = stage.clientWidth; if (w !== wide) { wide = w; mark() } }).observe(stage)
  read()
  $("viewer").hidden = false
  show()
})()
