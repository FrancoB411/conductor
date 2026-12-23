// The motion of the landing page's pictures (conductor#656): the deck of Lane cards and the steps. The page is finished
// without it: the deck stands still, and each old step has its line. The rules that move the parts are in
// assets/css/landing.css. The design test/visual/designs/landing.html loads the same file.
const reduce = matchMedia("(prefers-reduced-motion: reduce)")

// The states of the front Lane card, each with the color that status_pill/1 gives it; Merging is Conductor's own act.
const states = [
  ["Working", "text-success"],
  ["CI", "text-info"],
  ["Queued", "text-warning"],
  ["Merging", "text-accent"],
  ["Merged", "text-success"],
]
const colors = states.map(([, color]) => color)
const beat = 1300
const front = 3
// The front card leaves in 700 ms (landing.css); then it waits out of sight, at the back.
const leave = 800

function paint(lane, state) {
  const [word, color] = states[state]
  const pill = lane.querySelector(".status-pill")
  pill.classList.remove(...colors)
  pill.classList.add(color)
  pill.querySelector(".status-pill-label").textContent = word
}

// Each beat gives the front card its next state. After Merged it slides away, and the next card takes its place. The deck
// stops while it is off the screen, while the tab is hidden and under reduced motion.
function runDeck(deck) {
  const lanes = [...deck.children] // from the front to the back
  let state = states.findIndex(([word]) => word === lanes[0].querySelector(".status-pill-label").textContent.trim())
  let visible = false
  let timer

  const next = () => {
    if (state < states.length - 1) return paint(lanes[0], ++state)
    const old = lanes.shift()
    lanes.push(old)
    old.toggleAttribute("data-gone", true)
    setTimeout(() => {
      old.removeAttribute("data-gone")
      paint(old, 0)
    }, leave)
    lanes.forEach((lane, place) => {
      if (place <= front) lane.dataset.slot = front - place
      else delete lane.dataset.slot
    })
    state = 0
  }
  const sync = () => {
    clearInterval(timer)
    if (visible && !document.hidden && !reduce.matches) timer = setInterval(next, beat)
  }
  new IntersectionObserver((entries) => {
    visible = entries.at(-1).isIntersecting
    sync()
  }).observe(deck)
  document.addEventListener("visibilitychange", sync)
  reduce.addEventListener("change", sync)
}

// The steps wait until a third of them shows, then each old step gets its line, once.
function playSteps(steps) {
  if (reduce.matches) return
  steps.toggleAttribute("data-waiting", true)
  const play = () => {
    seen.disconnect()
    steps.removeAttribute("data-waiting")
  }
  const seen = new IntersectionObserver((entries) => entries.some((entry) => entry.isIntersecting) && play(), { threshold: 0.3 })
  seen.observe(steps)
  reduce.addEventListener("change", play, { once: true })
}

document.querySelectorAll("[data-lane-deck]").forEach(runDeck)
document.querySelectorAll("[data-steps]").forEach(playSteps)
