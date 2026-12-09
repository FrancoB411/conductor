// The choice of the hero scene (conductor#387): the motion, or the still picture of its first frame. The choice is made
// before the page fades in, so the reader never sees one turn into the other, and each load fetches the still picture
// only when the motion cannot run.
//
// - Motion: the motion (hero-motion.js) draws its first frame and sets data-live on the scene.
// - Still: the browser asks for reduced motion, the motion fails (hero-motion.js sets data-failed), or it draws no
//   first frame within 3 seconds of `since`. The scene then gets data-still, its picture gets its `src` from
//   `data-src`, and the choice waits for the picture's decode.
//
// Once the chosen hero is ready, the scene gets data-ready. The 3-second limit picks motion or still only: the splash
// still waits for Inter (ready.js). Two bundles call chooseHero, ready.js on the landing page and the hook HeroMotion on
// the start page, so the scene keeps its one choice.
// assets/css/landing.css shows the canvases or the picture by these attributes.
const limit = 3000

// The promise of the scene's choice; it resolves when the chosen hero is ready to show.
export function chooseHero(scene, since = performance.now()) {
  scene.heroChoice ??= choose(scene, since).then(() => scene.setAttribute("data-ready", ""))
  return scene.heroChoice
}

function choose(scene, since) {
  const reduce = matchMedia("(prefers-reduced-motion: reduce)")
  // A reader who asks for reduced motion later hides the canvases (landing.css), so the still picture shows instead.
  const watchReduce = () => {
    const changed = () => {
      if (!scene.isConnected) reduce.removeEventListener("change", changed)
      else if (reduce.matches) showStill(scene)
    }
    reduce.addEventListener("change", changed)
  }
  if (reduce.matches || scene.hasAttribute("data-failed")) return showStill(scene)
  if (scene.hasAttribute("data-live")) return Promise.resolve(watchReduce())

  return new Promise((done) => {
    let settled = false
    const settle = (pick) => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      watch.disconnect()
      done(pick())
    }
    const watch = new MutationObserver(() => {
      if (scene.hasAttribute("data-live")) settle(watchReduce)
      else if (scene.hasAttribute("data-failed")) settle(() => showStill(scene))
    })
    watch.observe(scene, { attributes: true, attributeFilter: ["data-live", "data-failed"] })
    const timer = setTimeout(() => settle(() => showStill(scene)), Math.max(0, since + limit - performance.now()))
  })
}

// Shows the still picture: the motion stops (hero-motion.js reads data-still), and the picture loads. A picture that
// fails to decode leaves the scene empty: no shift, no other font.
function showStill(scene) {
  scene.setAttribute("data-still", "")
  const img = scene.querySelector("img[data-src]")
  if (!img) return Promise.resolve()
  if (!img.getAttribute("src")) img.src = img.dataset.src
  return img.decode().catch(() => {})
}
