// The theme of every page, set before the first paint (first_paint.js; conductor#46). It moved here from an inline
// script of the generated root layout, so the content security policy allows no inline script.
//
// The theme is the one the reader chose (localStorage "phx:theme"); with no choice, or "system", it follows the system
// (conductor#364). The theme switch (theme_switch/1) sends "phx:set-theme"; a change in another tab sends "storage".
const root = document.documentElement
const systemTheme = () => (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light")

const stored = () => {
  try {
    return localStorage.getItem("phx:theme")
  } catch {
    return null
  }
}

const show = (theme) => {
  root.setAttribute("data-theme", theme === "system" ? systemTheme() : theme)
  root.setAttribute("data-theme-source", theme === "system" ? "system" : "user")
}

const setTheme = (theme) => {
  try {
    if (theme === "system") localStorage.removeItem("phx:theme")
    else localStorage.setItem("phx:theme", theme)
  } catch {}
  show(theme)
}

show(stored() || "system")
if (root.hasAttribute("data-splash")) root.setAttribute("data-loading", "")

window.addEventListener("storage", (e) => e.key === "phx:theme" && show(e.newValue || "system"))
window.addEventListener("phx:set-theme", (e) => setTheme(e.target.dataset.phxTheme))
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => {
  if (root.getAttribute("data-theme-source") === "system") root.setAttribute("data-theme", systemTheme())
})
