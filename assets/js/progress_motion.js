// The motion of the Progress page (conductor#569), as the Owner approved it in the mockup of 2026-12-18
// (test/visual/designs/progress-motion.html). Each motion starts from an event, moves only `transform` and `opacity`
// through the browser's Web Animations API, and ends itself: no function here calls a timer. Each function returns at
// once when the browser asks for reduced motion, as the CSS rule of app.css does not stop the Web Animations API. The
// timings and curves are in assets/css/progress_motion.css.
//
// - The hook `ProgressMotion`, on the page block, keeps the page before each patch (`beforeUpdate`) and moves what the
//   patch changed (`updated`): the Lane cards in front of a new or a merged card slide (FLIP), a merged card stays
//   under them until every slide ends, each changed `data-roll` text rolls, and each new Delay glows once. The patch
//   that brings the first data (conductor#603: the page renders its frame first, with no `data-loaded`) moves nothing,
//   as a page load moves nothing. After a reconnect, the hook keeps the page over the frame of the new page process,
//   so its first data moves as any other patch (conductor#661).
// - One listener of `click` rolls a milestone drawer open and up, and lets the tray link roll its drawer open while
//   the page scrolls to it.
// - `measure/2` and `slide/4` are the FLIP of assets/js/lane_stack.js too: a press glides its card to the top.

const root = document.documentElement

// The browser asks for reduced motion.
export const reduced = () => matchMedia("(prefers-reduced-motion: reduce)").matches

const token = (name) => getComputedStyle(root).getPropertyValue(name).trim()
export const ms = (name) => parseFloat(token(name)) || 0
export const curve = (name) => token(name) || "ease"

// The vertical shift of a running transform of `el`, so a measure reads the place of its layout.
const shift = (el) => {
  const transform = getComputedStyle(el).transform
  return transform && transform !== "none" ? new DOMMatrixReadOnly(transform).m42 : 0
}

// The top of `el` against `anchor` (the viewport when nil): where it shows now, and where its layout puts it.
const place = (el, anchor) => {
  const top = el.getBoundingClientRect().top - (anchor ? anchor.getBoundingClientRect().top - shift(anchor) : 0)
  return { seen: top, layout: top - shift(el) }
}

// The place of each element of `els`, before a change.
export const measure = (els, anchor) => new Map(els.map((el) => [el, place(el, anchor)]))

// Each element of `before` whose layout moved slides from where it showed to its new place (FLIP). An element whose
// layout stayed keeps its running slide. The slides that started.
export function slide(before, duration, easing, anchor) {
  const slides = []
  if (reduced()) return slides

  for (const [el, was] of before) {
    if (!el.isConnected) continue
    const now = place(el, anchor)
    if (Math.abs(now.layout - was.layout) < 0.5) continue
    for (const running of el.getAnimations()) if (running.id === "flip") running.cancel()
    const dy = was.seen - now.layout
    const move = el.animate([{ transform: `translateY(${dy}px)` }, { transform: "none" }], { duration, easing, fill: "backwards" })
    move.id = "flip"
    slides.push(move)
  }

  return slides
}

// Each element after `el` in its parent, then after its parent, up to the body: what a change of `el` pushes down.
export function after(el) {
  const found = []
  for (let at = el; at && at !== document.body; at = at.parentElement) {
    for (let next = at.nextElementSibling; next; next = next.nextElementSibling) found.push(next)
  }
  return found
}

// The text of `el` rolls from `from` to `to`: each changed character rolls up, and each other one stays still. The
// texts line up at their right end, as the digits of a time do.
export function roll(el, from, to) {
  if (reduced() || from === to) return
  const n = Math.max(from.length, to.length)
  const [a, b] = [from.padStart(n), to.padStart(n)]
  const timing = { duration: ms("--t-roll"), easing: curve("--ease-settle"), fill: "both" }
  const parts = []
  let last

  for (let i = 0; i < n; i++) {
    if (a[i] === b[i]) {
      parts.push(document.createTextNode(b[i]))
      continue
    }
    const box = document.createElement("span")
    const out = document.createElement("span")
    const into = document.createElement("span")
    box.className = "progress-roll"
    out.textContent = a[i]
    into.textContent = b[i]
    box.append(out, into)
    parts.push(box)
    const delay = (n - 1 - i) * 35
    out.animate([{ transform: "translateY(0)", opacity: 1 }, { transform: "translateY(-100%)", opacity: 0 }], { ...timing, delay })
    last = into.animate([{ transform: "translateY(100%)", opacity: 0 }, { transform: "translateY(0)", opacity: 1 }], { ...timing, delay })
  }

  el.replaceChildren(...parts)
  last?.finished.then(
    () => {
      if (el.dataset.roll === to) el.textContent = to
    },
    () => {},
  )
}

// The layer of `el` fades in and out once: red around a new Delay, the accent around the picked Graph card.
const glow = (el, duration) =>
  reduced() ||
  el.animate([{ opacity: 0 }, { opacity: 1, offset: 0.18 }, { opacity: 0 }], { duration, easing: "ease-out", pseudoElement: "::after" })

const stackOf = (page) => page.querySelector("#lanes-stack")
const lanes = (stack) => (stack ? [...stack.querySelectorAll(":scope > article:not([data-leaving])")] : [])
const rows = (page) => new Set([...page.querySelectorAll("#owner-to-do li[id]")].map((row) => row.id))
const timings = (page) => new Map([...page.querySelectorAll("#lanes-stack > article[id]")].map((card) => [card.id, card.dataset.timing]))
const texts = (page) => new Map([...page.querySelectorAll("[data-roll][id]")].map((el) => [el.id, el.dataset.roll]))

export const ProgressMotion = {
  mounted() {
    // No row glows when the page loads: each row of the first render is old.
    this.rows = rows(this.el)
    this.timings = timings(this.el)
    // The graph of a drawer that the Owner opens goes to the front of the drawing (conductor#603, conductor#697), and a
    // Shipped graph gets a drawing only then. `toggle` does not bubble, so the hook listens in the capture phase; a
    // roll, a tray link and reduced motion all set `open` and send it.
    this.el.addEventListener("toggle", (event) => {
      const drawer = event.target
      if (drawer instanceof HTMLDetailsElement && drawer.querySelector(":scope > [data-drawer-clip]"))
        this.pushEvent(drawer.open ? "draw_graph" : "close_graph", { id: drawer.id })
    }, true)
  },

  // The socket dropped, as at the hand-over of a Deploy: the next patch is the frame of a new page process.
  disconnected() {
    this.rejoin = true
  },

  // A new page process knows no open drawer: the browser keeps each drawer open over a reconnect, so the hook names
  // each one again.
  reconnected() {
    for (const drawer of this.el.querySelectorAll("details[open]"))
      if (drawer.querySelector(":scope > [data-drawer-clip]")) this.pushEvent("draw_graph", { id: drawer.id })
  },

  beforeUpdate(next) {
    // The frame of a new page process has no data (conductor#603). After a reconnect, the page keeps what the Owner
    // sees in its place, so no card leaves and pops back in. The first load of the new process then moves as any other
    // patch (conductor#661).
    this.kept = this.rejoin && this.el.hasAttribute("data-loaded") && !next.hasAttribute("data-loaded")
    this.rejoin = false
    if (this.kept) {
      next.setAttribute("data-loaded", "")
      next.replaceChildren(...[...this.el.childNodes].map((node) => node.cloneNode(true)))
      return
    }

    const stack = stackOf(this.el)
    const cards = lanes(stack)
    // A merged card that still waits for its slides is no card of the server: the patch would remove it. It leaves the
    // stack during the patch, and goes back in after it.
    this.leaving = stack ? [...stack.querySelectorAll(":scope > [data-leaving]")] : []
    for (const card of this.leaving) card.remove()
    this.stack = stack
    this.cards = cards.map((card) => ({ card, top: card.offsetTop }))
    this.boxes = stack ? measure([...cards, ...after(stack)], stack) : new Map()
    this.texts = texts(this.el)
    this.rows = rows(this.el)
    this.timings = timings(this.el)
    this.loaded = this.el.hasAttribute("data-loaded")
  },

  updated() {
    // The first data: each row and card of it is old, as at a page load. A kept page did not change.
    if (this.kept || !this.loaded) return
    this.lanes()
    for (const el of this.el.querySelectorAll("[data-roll][id]")) {
      const was = this.texts.get(el.id)
      if (was !== undefined) roll(el, was, el.dataset.roll)
    }
    this.glows()
  },

  // A new card is just there, and each card in front of it slides down. A card that left goes back in at its old place,
  // under the others, and the page removes it when every slide ends.
  lanes() {
    const stack = this.stack
    if (!stack || !stack.isConnected) return
    stack.append(...this.leaving)
    if (reduced()) return
    const left = this.cards.filter(({ card }) => !card.isConnected)

    for (const { card, top } of left) {
      card.setAttribute("data-leaving", "")
      card.removeAttribute("data-top")
      card.style.top = `${top}px`
      stack.append(card)
    }

    const slides = slide(this.boxes, ms("--t-lane-in"), curve("--ease-lane"), stack)
    const gone = () => left.forEach(({ card }) => card.remove())
    Promise.all(slides.map((move) => move.finished)).then(gone, gone)
  },

  // Each new row of the Owner's to-do list glows once, and each Lane card that became Delayed.
  glows() {
    const duration = ms("--t-glow")
    for (const row of this.el.querySelectorAll("#owner-to-do li[id]")) if (!this.rows.has(row.id)) glow(row, duration)

    for (const card of this.el.querySelectorAll("#lanes-stack > article[id]:not([data-leaving])")) {
      const was = this.timings.get(card.id)
      if (was !== undefined && was !== "delayed" && card.dataset.timing === "delayed") glow(card, duration)
    }
  },
}

// The parts of a drawer: its clip, the block that rolls, and what lies below it.
const drawerParts = (drawer) => ({
  roll: drawer.querySelector(":scope > [data-drawer-clip] > [data-drawer]"),
  below: after(drawer),
})

// Rolls `drawer` open or up. Open: the drawer opens at once, its graph rolls down, and the drawers and panels below it
// glide down in step. Up: the mirror, and the drawer closes when the roll ends. `then` runs when the roll ends.
export function setDrawer(drawer, open, then = () => {}) {
  const { roll: block, below } = drawerParts(drawer)
  if (!block || reduced()) {
    drawer.open = open
    then()
    return
  }

  for (const el of [block, ...below]) for (const running of el.getAnimations()) running.cancel()
  const duration = ms("--t-expand")

  if (open) {
    const before = measure(below)
    drawer.open = true
    slide(before, duration, curve("--ease-settle"))
    const move = block.animate([{ transform: "translateY(-100%)", opacity: 0 }, { transform: "none", opacity: 1 }], { duration, easing: curve("--ease-settle") })
    move.finished.then(then, () => {})
  } else {
    const height = block.parentElement.getBoundingClientRect().height
    const timing = { duration, easing: curve("--ease-settle-mirror"), fill: "forwards" }
    const move = block.animate([{ transform: "none", opacity: 1 }, { transform: "translateY(-100%)", opacity: 0 }], timing)
    const glides = below.map((el) => el.animate([{ transform: "none" }, { transform: `translateY(${-height}px)` }], timing))
    move.finished.then(() => {
      drawer.open = false
      move.cancel()
      glides.forEach((glide) => glide.cancel())
      then()
    }, () => {})
  }
}

// The Graph card of the picked Card that shows at the drawer's width: the graph draws one drawing for each width.
const picked = (drawer) =>
  [...drawer.querySelectorAll("[data-graph-card][data-picked]")].find((card) => card.getClientRects().length > 0)

// The page would scroll to show `drawer` at the top, past its scroll margin.
function scrolls(drawer) {
  const margin = parseFloat(getComputedStyle(drawer).scrollMarginTop) || 0
  const max = document.documentElement.scrollHeight - innerHeight
  const target = Math.min(Math.max(scrollY + drawer.getBoundingClientRect().top - margin, 0), max)
  return Math.abs(target - scrollY) >= 1
}

// The tray link: its drawer rolls open while the page scrolls smoothly to it, and the picked Graph card gets one
// outline when both end. A browser that sends no `scrollend`, such as Safari, plays it when the roll ends.
export function arrive(drawer) {
  if (reduced()) {
    drawer.open = true
    drawer.scrollIntoView({ block: "start" })
    return
  }

  let left = 2
  const both = () => {
    left -= 1
    const card = left === 0 && picked(drawer)
    if (card) glow(card, ms("--t-pop") * 3)
  }

  if (drawer.open) both()
  else setDrawer(drawer, true, both)

  if (scrolls(drawer) && "onscrollend" in window) addEventListener("scrollend", both, { once: true })
  else both()
  drawer.scrollIntoView({ behavior: "smooth", block: "start" })
}

// One listener for the whole page, once, also when a second bundle imports this file (the Storybook loads
// lane_stack.js on its own).
if (!window.conductorProgressMotion) {
  window.conductorProgressMotion = true
  document.addEventListener("click", (event) => {
    const target = event.target instanceof Element ? event.target : null
    // A link in the head opens its own page, and the drawer stays as it is (conductor#715).
    const head = target?.closest("summary a") ? null : target?.closest("details > summary")
    const drawer = head?.parentElement

    if (drawer?.querySelector(":scope > [data-drawer-clip]")) {
      event.preventDefault()
      setDrawer(drawer, !drawer.open)
      return
    }

    const link = target?.closest("a[data-milestone-link]")
    const to = link && document.getElementById(decodeURIComponent(link.hash.slice(1)))
    if (to) {
      event.preventDefault()
      arrive(to)
    }
  })
}
