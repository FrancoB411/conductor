// The side menu of the app pages as the Owner left it on a wide screen (conductor#698), set before the first paint
// (first_paint.js), as the theme is (theme.js).
//
// A saved "closed" (localStorage "phx:side-menu") sets data-side-menu="closed" on the root element. The menu, its
// column and the side-panel icon of ConductorWeb.ScreenComponents follow it in CSS, so a page loads with its menu
// closed and nothing moves. With no choice, or a refused storage, the menu loads open. The hook .SideMenuToggle sends
// "phx:set-side-menu" at a press on a wide app page. The attribute then also holds for a live navigation, which loads
// no script again.
const root = document.documentElement

const stored = () => {
  try {
    return localStorage.getItem("phx:side-menu")
  } catch {
    return null
  }
}

const show = (state) => {
  if (state === "closed") root.setAttribute("data-side-menu", "closed")
  else root.removeAttribute("data-side-menu")
}

show(stored())

window.addEventListener("phx:set-side-menu", ({ detail }) => {
  const state = detail.open ? "open" : "closed"
  try {
    localStorage.setItem("phx:side-menu", state)
  } catch {}
  show(state)
})
