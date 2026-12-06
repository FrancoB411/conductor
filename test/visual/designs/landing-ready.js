// The landing page's first paint (conductor#248, the Card's Design): the page shows only the centered wing mark until
// both faces of Inter and the hero picture are ready, then fades in. A source that never answers does not hold the page:
// after 3 seconds it fades in anyway. Card 46 builds the same on the real page.
(() => {
  const root = document.documentElement
  const hero = document.querySelector(".study-scene img")
  const ready = Promise.all([
    document.fonts.load("1em Inter"),
    document.fonts.load("italic 1em Inter"),
    hero ? hero.decode().catch(() => {}) : null,
  ])
  const late = new Promise((done) => setTimeout(done, 3000))
  Promise.race([ready, late]).then(() => requestAnimationFrame(() => root.removeAttribute("data-loading")))
})()
