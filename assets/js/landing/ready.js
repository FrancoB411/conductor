// The first paint of the landing page (conductor#46, the Card's Design) and of the start page (conductor#387): while
// the root holds data-loading, landing.css shows only the centered wing mark. This module waits until both faces of Inter and the hero are ready, then removes
// data-loading, and the page fades in. The hero is the first frame of the motion, or the still picture when the motion
// cannot run (hero-choice.js, conductor#387): the choice is made before the fade. No timer shows the page early: a page
// in a fallback font is a flash, so while Inter is late, or if it never loads, the reader sees only the wing mark (the
// Owner, Sat 2026-12-05: "even if it means starting on just the icon in the middle of the screen till everything loads
// up"). The 3-second limit of hero-choice.js picks motion or still only.
//
// first_paint.js runs it in the head, before the body exists, so it waits for the parsed page before it looks for the
// hero. It waits for the end of the parse (readyState "interactive"), not for DOMContentLoaded, which also waits for
// the deferred app.js: a late or failed app.js then still counts as a motion that draws no first frame. The design
// test/visual/designs/landing.html loads the same file.
import { chooseHero } from "./hero-choice.js"

const root = document.documentElement
const parsed = () =>
  document.readyState === "loading"
    ? new Promise((done) => document.addEventListener("readystatechange", done, { once: true }))
    : Promise.resolve()

// Each face of Inter, loaded: FontFaceSet.load answers with the faces it loaded, and with none or a rejection when the
// file fails, so only a check of the loaded face proves Inter is ready.
const inter = (font) => document.fonts.load(font).then(() => document.fonts.check(font) || Promise.reject())

if (root.hasAttribute("data-loading")) {
  parsed()
    .then(() => {
      const scene = document.querySelector(".study-scene")
      return Promise.all([inter("1em Inter"), inter("italic 1em Inter"), scene ? chooseHero(scene) : null])
    })
    .then(
      () => requestAnimationFrame(() => root.removeAttribute("data-loading")),
      // Inter failed: the wing mark stays.
      () => {},
    )
}
