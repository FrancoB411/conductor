// The placement of the info pop-up of each Performance chart (conductor#645, ConductorWeb.ScreenComponents.measure_info/1).
// The browser opens and closes each pop-up: it is an HTML `popover` that its icon names, so a click outside, Escape and
// the × close it, and one pop-up is open at a time. This script only places it, as the approved design "Progress chart
// info pop-up" asks:
// - on a screen 640 px wide or more, below its icon when it fits in the window, else above, else in the center. It
//   shifts sideways to stay in the window, and its arrow points at the icon;
// - on a phone, a drawer from the bottom (`data-side="sheet"`, assets/css/measure_info.css). A swipe down closes it.
// It reads only the page: it starts no server call. app.js imports it; test/visual/measure_info.spec.mjs loads it on
// its own. It sets `data-measure-info-ready` on the root, so a reader knows that it runs.
// Why a native popover and no library: docs/decisions/20261221033559-the-info-pop-up-is-a-native-popover.md.

// The width below which the pop-up is a drawer: Tailwind's `sm` breakpoint, 40rem, as in assets/css/measure_info.css.
const phone = matchMedia("(width < 40rem)")

// The gap between the icon and the pop-up, for the arrow, and the margin to the edge of the window, in px.
const GAP = 10
const MARGIN = 8
// A swipe down this far, in px, closes the drawer.
const SWIPE = 60

function place(pop) {
  const icon = document.querySelector(`[popovertarget="${pop.id}"][data-info-icon]`)
  pop.style.left = pop.style.top = ""
  pop.style.removeProperty("--arrow-x")

  if (phone.matches || !icon) {
    pop.dataset.side = phone.matches ? "sheet" : "center"
    return
  }

  // Measure the pop-up as it shows below the icon, where it has no scroll.
  pop.dataset.side = "below"
  const width = document.documentElement.clientWidth
  const height = window.innerHeight
  const box = icon.getBoundingClientRect()
  const { width: w, height: h } = pop.getBoundingClientRect()

  const below = box.bottom + GAP
  const above = box.top - GAP - h
  let side = "center"
  if (below + h <= height - MARGIN) side = "below"
  else if (above >= MARGIN) side = "above"

  pop.dataset.side = side
  if (side === "center") return

  // The arrow sits near the right edge of the pop-up, over the icon. The pop-up shifts left or right to stay inside.
  const center = box.left + box.width / 2
  const left = Math.min(Math.max(center - (w - 4 * GAP), MARGIN), width - w - MARGIN)
  pop.style.left = `${left}px`
  pop.style.top = `${side === "below" ? below : above}px`
  pop.style.setProperty("--arrow-x", `${center - left}px`)
}

// The browser shows the pop-up after its `beforetoggle` event, so the script places it in the next frame, before the
// browser paints it.
document.addEventListener(
  "beforetoggle",
  ({ target, newState }) => {
    if (newState === "open" && target.matches?.("[data-measure-info]")) requestAnimationFrame(() => place(target))
  },
  true,
)

// The window scrolls or changes size: the open pop-up follows its icon.
const follow = () => {
  const pop = document.querySelector("[data-measure-info]:popover-open")
  if (pop) place(pop)
}
window.addEventListener("scroll", follow, { passive: true, capture: true })
window.addEventListener("resize", follow, { passive: true })

// A swipe down on the drawer closes it, when its content is at its top.
let swipe = null
document.addEventListener(
  "touchstart",
  (event) => {
    const pop = event.target.closest?.("[data-measure-info]")
    if (pop?.dataset.side === "sheet" && pop.scrollTop === 0) swipe = { pop, y: event.touches[0].clientY }
  },
  { passive: true },
)
document.addEventListener(
  "touchmove",
  (event) => {
    if (!swipe) return
    const down = Math.max(0, event.touches[0].clientY - swipe.y)
    swipe.pop.style.transform = `translateY(${down}px)`
    swipe.down = down
  },
  { passive: true },
)
document.addEventListener("touchend", () => {
  if (!swipe) return
  const { pop, down } = swipe
  swipe = null
  pop.style.transform = ""
  if (down > SWIPE) pop.hidePopover()
})

document.documentElement.setAttribute("data-measure-info-ready", "")
