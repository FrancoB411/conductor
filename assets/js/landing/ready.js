// The landing page's first paint (conductor#46, the Card's Design): while the root holds data-loading, landing.css
// shows only the centered wing mark. This module waits until both faces of Inter and the hero picture are ready, then
// removes data-loading, and the page fades in. A file that never answers does not hold the page: after 3 seconds the
// page fades in anyway.
//
// first_paint.js runs it in the head, before the body exists, so it waits for the parsed page before it looks for the
// hero picture. The design test/visual/designs/landing.html loads the same file.
const root = document.documentElement
const parsed = () =>
  document.readyState === "loading"
    ? new Promise((done) => document.addEventListener("DOMContentLoaded", done, { once: true }))
    : Promise.resolve()

if (root.hasAttribute("data-loading")) {
  const ready = parsed().then(() => {
    const hero = document.querySelector(".study-scene img")
    return Promise.all([
      document.fonts.load("1em Inter"),
      document.fonts.load("italic 1em Inter"),
      hero ? hero.decode().catch(() => {}) : null,
    ])
  })
  const late = new Promise((done) => setTimeout(done, 3000))
  Promise.race([ready, late]).then(() => requestAnimationFrame(() => root.removeAttribute("data-loading")))
}
