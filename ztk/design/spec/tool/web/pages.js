// The button for a light or a dark page. Without a choice the page follows the system.
const theme = document.getElementById("theme"), root = document.documentElement
theme.hidden = false
theme.addEventListener("click", () => {
  const dark = root.dataset.theme ? root.dataset.theme === "dark" : matchMedia("(prefers-color-scheme: dark)").matches
  root.dataset.theme = dark ? "light" : "dark"
  try { localStorage.setItem("theme", root.dataset.theme) } catch {}
})
// On a phone the menu is wider than the page, so the page of now is brought into it.
const menu = document.querySelector(".parts"), here = menu.querySelector("[aria-current]")
if (here) menu.scrollLeft = here.offsetLeft - menu.offsetLeft - 40
