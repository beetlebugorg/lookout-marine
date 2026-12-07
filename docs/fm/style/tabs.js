// The tabs of the pages: each <div class="tabs"> gets a row of buttons, one
// for each <div class="tab" data-label>, and shows one tab at a time. The
// tabs of one data-group change together, on the page and from page to
// page (localStorage), as the tabs of Docusaurus did. With no script, each
// tab shows, with its label above it.
const key = (g) => `tabs:${g}`;
const sets = [...document.querySelectorAll("div.tabs")];
function show(set, value) {
  const tabs = [...set.querySelectorAll(":scope > div.tab")];
  if (!tabs.some((t) => t.dataset.value === value)) value = tabs[0] && tabs[0].dataset.value;
  for (const t of tabs) t.hidden = t.dataset.value !== value;
  for (const b of set.querySelectorAll(":scope > .tab-list > button")) {
    const on = b.dataset.value === value;
    b.setAttribute("aria-selected", String(on));
    b.tabIndex = on ? 0 : -1;
  }
}
function choose(group, value) {
  try { if (group) localStorage.setItem(key(group), value); } catch (e) { /* no storage */ }
  for (const s of sets) if (s.dataset.group === group) show(s, value);
}
sets.forEach((set, n) => {
  const tabs = [...set.querySelectorAll(":scope > div.tab")];
  const list = document.createElement("div");
  list.className = "tab-list";
  list.setAttribute("role", "tablist");
  tabs.forEach((t, i) => {
    const b = document.createElement("button");
    b.type = "button";
    b.setAttribute("role", "tab");
    b.id = `tab-${n}-${i}`;
    b.dataset.value = t.dataset.value;
    b.textContent = t.dataset.label;
    t.setAttribute("role", "tabpanel");
    t.setAttribute("aria-labelledby", b.id);
    b.addEventListener("click", () => {
      if (set.dataset.group) choose(set.dataset.group, t.dataset.value); else show(set, t.dataset.value);
    });
    b.addEventListener("keydown", (e) => {
      const d = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
      if (!d) return;
      e.preventDefault();
      const next = list.children[(i + d + tabs.length) % tabs.length];
      next.focus();
      next.click();
    });
    list.append(b);
  });
  set.prepend(list);
  set.classList.add("tabs-on");
  let value = null;
  try { value = set.dataset.group ? localStorage.getItem(key(set.dataset.group)) : null; } catch (e) { value = null; }
  show(set, value);
});
