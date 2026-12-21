// The motion of the Progress page (conductor#569), as the Owner approved it in the mockup of 2026-12-18
// (designs/progress-motion.html). A real browser opens the Progress page that Conductor serves at START_URL, 1440 px
// wide. test/features/conductor_569_test.exs runs the Engineers of its world, starts Conductor on a free port and a
// step server at STEP_URL, and runs each test by its name (--grep). A test changes the world with one POST to
// STEP_URL<step>: "start" (Conductor starts C's Engineer), "merge" (Gitea merges B's pull request), "tick" (a Clock
// Fact) and "delay" (a Stop becomes a Delay). The step answers when Conductor holds the change.
//
// Each page records each animation that a script starts (Element.animate), with its element, its keyframes and its
// timing, when it starts and when it ends. Each test reads the page before and after its change:
// - in the project progress-motion, each motion has the duration and the curve of the mockup, and moves only
//   `transform` and `opacity`;
// - in the project progress-motion-reduced, the browser asks for reduced motion: no script starts an animation, the
//   page runs no CSS animation or transition, and the page shows the new state at once.
// The reduced project runs the tests in this order against one world: C starts, then B merges, and so on.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_569_test.exs`.
import { test, expect } from "@playwright/test"

const base = process.env.START_URL
const steps = process.env.STEP_URL

test.beforeAll(() => {
  expect(base, "START_URL names the start page that Conductor serves").toBeTruthy()
  expect(steps, "STEP_URL names the step server of the feature test").toBeTruthy()
})

// The cards of the world (conductor_569_test.exs).
const card = (n) => `#lanes-stack-conductor-${n}`
const [A, B, C, LATER_DELAY, DELAY] = [21, 22, 23, 24, 25]

// The curves of assets/css/progress_motion.css, as the browser writes them.
const LANE = "cubic-bezier(0.42, 0, 0.58, 1)"
const OUT = "cubic-bezier(0.16, 1, 0.3, 1)"
const MIRROR = "cubic-bezier(0.7, 0, 0.84, 0)"

// Each animation that a script starts: its element, its keyframes, its timing, and when it starts and ends.
function record() {
  window.motion = []
  const animate = Element.prototype.animate
  Element.prototype.animate = function (keyframes, options) {
    const animation = animate.call(this, keyframes, options)
    const entry = {
      el: this,
      keyframes,
      pseudo: options?.pseudoElement ?? null,
      timing: animation.effect.getComputedTiming(),
      easing: animation.effect.getTiming().easing,
      at: performance.now(),
      end: null,
      animation,
    }
    animation.finished.then(() => (entry.end = performance.now()), () => (entry.end = "cancelled"))
    window.motion.push(entry)
    return animation
  }
}

const main = (page) => page.locator("[data-phx-main]")

// Opens the page at `path`, with the recorder, and waits until LiveView connected it and the fonts loaded.
async function open(page, path = "/progress") {
  await page.addInitScript(record)
  await page.goto(new URL(path, base).href)
  await expect(main(page)).toHaveClass(/phx-connected/)
  await page.evaluate(() => document.fonts.ready)
}

const reducedMotion = (page) => page.evaluate(() => matchMedia("(prefers-reduced-motion: reduce)").matches)

// Runs one step of the world, and waits for its answer.
async function step(name) {
  const answer = await fetch(new URL(name, steps), { method: "POST" })
  expect(answer.status, `the step ${name}`).toBe(204)
}

// The animations that started since `from` (an index into the record), as plain data: the element's id (or the id of
// its closest element with one), the pseudo-element, the properties of the keyframes, the duration, the curve, when it
// started and ended, and the `transform` of each keyframe.
const since = (page, from = 0) =>
  page.evaluate((from) =>
    window.motion.slice(from).map((m) => ({
      id: m.el.id || (m.el.matches("[data-tray]") ? "tray" : m.el.closest("[id]")?.id) || null,
      roll: m.el.closest("[data-roll]")?.id ?? null,
      pseudo: m.pseudo,
      props: [...new Set(m.keyframes.flatMap((k) => Object.keys(k)).filter((key) => !["offset", "easing", "composite"].includes(key)))],
      transforms: m.keyframes.map((k) => k.transform ?? null),
      duration: m.timing.duration,
      easing: m.easing,
      at: m.at,
      end: m.end,
    })), from)

const count = (page) => page.evaluate(() => window.motion.length)

// The running CSS animations and transitions of the page, and the running script animations.
const running = (page) => page.evaluate(() => document.getAnimations().filter((a) => a.playState === "running").length)

// The top of each element by its id ("tray" for the tray, which has none), in page coordinates.
const tops = (page, selector) =>
  page.evaluate(
    (selector) => Object.fromEntries([...document.querySelectorAll(selector)].map((el) => [el.id || "tray", el.getBoundingClientRect().top + scrollY])),
    selector,
  )

// The Lane cards, the tray and the panels below the stack.
const MOVERS = "#lanes-stack > article, #lanes [data-tray], #milestones, #performance"

// Waits until each animation of the record ended.
const settled = (page) => page.waitForFunction(() => window.motion.every((m) => m.end !== null))

// Each animation moves only `transform` and `opacity`.
function onlyTransformAndOpacity(animations) {
  for (const a of animations) expect(a.props.every((p) => ["transform", "opacity"].includes(p)), `${a.id}: ${a.props}`).toBe(true)
}

// The slides of `id`: its animations of `transform`.
const slides = (animations, id) => animations.filter((a) => a.id === id && a.pseudo === null && a.props.includes("transform") && !a.roll)

// The reduced-motion branch of each test: no script started an animation, and the page runs none.
async function nothingMoves(page, from) {
  expect(await since(page, from), "no script animates under reduced motion").toEqual([])
  expect(await running(page), "no CSS animation or transition runs under reduced motion").toBe(0)
}

test("a new Lane card is just there", async ({ page }) => {
  await open(page, "/progress?top=conductor%2322")
  const reduced = await reducedMotion(page)
  await expect(page.locator(card(C))).toHaveCount(0)
  await settled(page)
  const before = await tops(page, MOVERS)
  const from = await count(page)

  await step("start")
  await expect(page.locator(card(C))).toHaveCount(1)

  if (reduced) return nothingMoves(page, from)

  const animations = await since(page, from)
  expect(animations.filter((a) => a.id === card(C).slice(1) && !a.roll), "C shows with no slide and no flash").toEqual([])
  onlyTransformAndOpacity(animations)

  await settled(page)
  const after = await tops(page, MOVERS)
  const moved = Object.keys(before).filter((id) => Math.abs(after[id] - before[id]) >= 0.5)
  expect(moved, "the cards in front of C move down").toContain(`lanes-stack-conductor-${B}`)

  for (const id of moved) {
    const [slide] = slides(animations, id)
    expect(slide, `${id} slides`).toBeTruthy()
    expect(slide.duration).toBe(520)
    expect(slide.easing).toBe(LANE)
    expect(after[id]).toBeGreaterThan(before[id])
  }
})

test("a merged Lane card is covered, then removed", async ({ page }) => {
  await open(page, "/progress?top=conductor%2323")
  const reduced = await reducedMotion(page)
  await expect(page.locator(card(C))).toHaveAttribute("data-top", "")
  await settled(page)
  const before = await tops(page, MOVERS)
  const from = await count(page)

  // When the page removes B, it reads the boxes of the other cards; it writes them again on the next frame.
  await page.evaluate((b) => {
    const stack = document.querySelector("#lanes-stack")
    const b0 = document.querySelector(b)
    window.removal = null
    new MutationObserver(() => {
      if (b0.isConnected || window.removal) return
      const boxes = () => [...stack.children].map((el) => [el.id, el.getBoundingClientRect().top])
      window.removal = { at: performance.now(), boxes: boxes() }
      requestAnimationFrame(() => requestAnimationFrame(() => (window.removal.later = boxes())))
    }).observe(stack, { childList: true })
  }, card(B))

  await step("merge")

  if (reduced) {
    await expect(page.locator(card(B))).toHaveCount(0)
    return nothingMoves(page, from)
  }

  // B stays at its place, under the others, at full opacity, until the slides end.
  const b = page.locator(card(B))
  await expect(b).toHaveAttribute("data-leaving", "")
  const held = await b.evaluate((el) => ({ z: getComputedStyle(el).zIndex, opacity: getComputedStyle(el).opacity, top: el.getBoundingClientRect().top + scrollY }))
  expect(held.z).toBe("-1")
  expect(held.opacity).toBe("1")
  expect(Math.abs(held.top - before[card(B).slice(1)])).toBeLessThan(0.5)

  await page.waitForFunction(() => window.removal?.later)
  const animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  expect(animations.filter((a) => a.id === card(B).slice(1)), "B gets no fade and no slide").toEqual([])

  const covering = animations.filter((a) => a.id?.startsWith("lanes-stack-") && a.props.includes("transform") && !a.roll)
  expect(covering.length, "the cards in front of B slide up").toBeGreaterThan(0)
  for (const slide of covering) {
    expect(slide.duration).toBe(520)
    expect(slide.easing).toBe(LANE)
    expect(slide.transforms[0], `${slide.id} starts below its new place`).toMatch(/translateY\(\d/)
  }

  // The page removed B only after every slide ended, and no card moved after that.
  const removal = await page.evaluate(() => window.removal)
  for (const slide of covering) expect(slide.end, `${slide.id} ended before the removal`).toBeLessThanOrEqual(removal.at)
  expect(removal.later).toEqual(removal.boxes)
})

test("a press glides the card to the top", async ({ page }) => {
  await open(page, "/progress?top=conductor%2322")
  const reduced = await reducedMotion(page)
  await settled(page)
  const before = await tops(page, MOVERS)
  const from = await count(page)

  await page.locator(`${card(A)} > button`).click()
  await expect(page.locator(card(A))).toHaveAttribute("data-top", "")

  if (reduced) return nothingMoves(page, from)

  const animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  await settled(page)
  const after = await tops(page, MOVERS)
  const moved = Object.keys(before).filter((id) => Math.abs(after[id] - before[id]) >= 0.5)
  expect(moved, "A moves to the top of the stack").toContain(card(A).slice(1))

  for (const id of moved) {
    const [slide] = slides(animations, id)
    expect(slide, `${id} glides`).toBeTruthy()
    expect(slide.duration).toBe(380)
    expect(slide.easing).toBe(OUT)
  }

  // The body of the new top card fades in after 35 % of the glide.
  const fade = animations.find((a) => a.id === card(A).slice(1) && a.props.join() === "opacity")
  expect(fade, "the body of A fades in").toBeTruthy()
})

test("the times roll digit by digit", async ({ page }) => {
  await open(page)
  const reduced = await reducedMotion(page)
  await settled(page)
  const texts = () => page.evaluate(() => Object.fromEntries([...document.querySelectorAll("[data-roll][id]")].map((el) => [el.id, el.dataset.roll])))
  const old = await texts()
  const from = await count(page)

  await step("tick")
  await expect.poll(async () => (await texts())[`lanes-stack-conductor-${A}-time`]).not.toBe(old[`lanes-stack-conductor-${A}-time`])

  if (reduced) {
    await nothingMoves(page, from)
    // Each text shows its new value at once, as plain text.
    const now = await texts()
    for (const [id, text] of Object.entries(now)) await expect(page.locator(`#${id}`)).toHaveText(text)
    return
  }

  const now = await texts()
  const animations = await since(page, from)
  onlyTransformAndOpacity(animations)

  for (const [id, text] of Object.entries(now)) {
    const was = old[id]
    if (was === undefined) continue
    const n = Math.max(was.length, text.length)
    const [a, b] = [was.padStart(n), text.padStart(n)]
    const changed = [...b].filter((ch, i) => ch !== a[i]).length
    // Each changed character rolls: the old one up and out, the new one up from below; each other one stays still.
    const ins = animations.filter((m) => m.roll === id && m.transforms[0] === "translateY(100%)")
    expect(ins.length, `${id}: ${was} → ${text}`).toBe(changed)
    for (const m of animations.filter((m) => m.roll === id)) {
      expect(m.duration).toBe(320)
      expect(m.easing).toBe(OUT)
    }
  }

  await settled(page)
  for (const [id, text] of Object.entries(now)) await expect(page.locator(`#${id}`)).toHaveText(text)
})

test("a new Delay glows once", async ({ page }) => {
  await open(page)
  const reduced = await reducedMotion(page)
  await expect(page.locator(`#owner-to-do-conductor-${DELAY}`)).toHaveCount(1)
  expect((await since(page)).filter((a) => a.pseudo), "no row glows when the page loads").toEqual([])
  const from = await count(page)

  await step("delay")
  await expect(page.locator(`#owner-to-do-conductor-${LATER_DELAY}`)).toHaveCount(1)
  await expect(page.locator(card(LATER_DELAY))).toHaveAttribute("data-timing", "delayed")

  if (reduced) return nothingMoves(page, from)

  const glows = (await since(page, from)).filter((a) => a.pseudo === "::after")
  onlyTransformAndOpacity(glows)
  const of = (id) => glows.filter((g) => g.id === id)
  expect(of(`owner-to-do-conductor-${LATER_DELAY}`), "the new row glows once").toHaveLength(1)
  expect(of(card(LATER_DELAY).slice(1)), "its Lane card glows once").toHaveLength(1)
  expect(of(`owner-to-do-conductor-${DELAY}`), "the row that was there does not glow").toEqual([])
  expect(glows).toHaveLength(2)
  for (const g of glows) expect(g.duration).toBe(1600)
})

test("a milestone drawer rolls open and rolls up", async ({ page }) => {
  await open(page)
  const reduced = await reducedMotion(page)
  const drawer = page.locator("#milestone-1")
  await expect(drawer).not.toHaveAttribute("open")
  await expect(page.locator("#milestone-2")).not.toHaveAttribute("open")
  await settled(page)
  const before = await tops(page, "#milestone-2, #performance")
  let from = await count(page)

  await drawer.locator("summary").click()
  await expect(drawer).toHaveAttribute("open", "")

  if (reduced) {
    await nothingMoves(page, from)
    await drawer.locator("summary").click()
    await expect(drawer).not.toHaveAttribute("open")
    return nothingMoves(page, from)
  }

  // Its graph rolls down, and the drawer and the panel below it glide down in step.
  let animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  const down = animations.find((a) => a.id === "milestone-1" && a.transforms[0] === "translateY(-100%)")
  expect(down, "the graph rolls down").toBeTruthy()
  expect([down.duration, down.easing]).toEqual([360, OUT])
  for (const id of Object.keys(before)) {
    const [glide] = slides(animations, id)
    expect(glide, `${id} glides down`).toBeTruthy()
    expect([glide.duration, glide.easing]).toEqual([360, OUT])
  }
  await settled(page)

  // The roll up: the mirror, and the drawer closes when the roll ends.
  await page.evaluate(() => {
    const drawer = document.querySelector("#milestone-1")
    new MutationObserver(() => (window.drawerClosedAt = window.drawerClosedAt ?? performance.now())).observe(drawer, { attributeFilter: ["open"] })
  })
  from = await count(page)
  await drawer.locator("summary").click()
  expect(await drawer.getAttribute("open"), "the drawer stays open while it rolls up").toBe("")
  await expect(drawer).not.toHaveAttribute("open")

  animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  const up = animations.find((a) => a.id === "milestone-1" && a.transforms[1] === "translateY(-100%)")
  expect(up, "the graph rolls up").toBeTruthy()
  expect([up.duration, up.easing]).toEqual([360, MIRROR])
  for (const id of Object.keys(before)) {
    const [glide] = slides(animations, id)
    expect(glide, `${id} glides up`).toBeTruthy()
    expect([glide.duration, glide.easing]).toEqual([360, MIRROR])
  }
  const closed = await page.evaluate(() => window.drawerClosedAt)
  await page.waitForFunction(() => window.motion.every((m) => m.end !== null))
  const ended = (await since(page, from)).find((a) => a.id === "milestone-1" && a.transforms[1] === "translateY(-100%)").end
  expect(ended === "cancelled" || ended <= closed, `the drawer closes when the roll ends: ${JSON.stringify({ ended, closed, at: up.at })}`).toBe(true)
  expect(closed).toBeGreaterThanOrEqual(up.at + 360 - 1)
})

test("the tray link arrives at an open drawer", async ({ page }) => {
  // A short window, so the Milestones panel is out of view under the stack.
  await page.setViewportSize({ width: 1440, height: 500 })
  await open(page)
  const reduced = await reducedMotion(page)
  const drawer = page.locator("#milestone-1")
  await expect(drawer).not.toHaveAttribute("open")
  expect(await drawer.evaluate((el) => el.getBoundingClientRect().top), "the drawer is out of view").toBeGreaterThan(500)
  await settled(page)
  const from = await count(page)

  // The scroll positions of each frame, and the time of the end of the scroll.
  await page.evaluate(() => {
    window.scrolls = []
    window.scrollEnd = null
    addEventListener("scrollend", () => (window.scrollEnd = performance.now()), { once: true })
    const frame = () => {
      window.scrolls.push(scrollY)
      if (window.scrolls.length < 120) requestAnimationFrame(frame)
    }
    requestAnimationFrame(frame)
  })

  await page.locator("[data-tray] a[data-milestone-link]").click()
  await expect(drawer).toHaveAttribute("open", "")

  if (reduced) {
    // The drawer is open and in view at once.
    const top = await drawer.evaluate((el) => el.getBoundingClientRect().top)
    expect(top).toBeLessThan(500)
    return nothingMoves(page, from)
  }

  await page.waitForFunction(() => window.scrollEnd !== null)
  await settled(page)
  const animations = await since(page, from)
  onlyTransformAndOpacity(animations)
  const roll = animations.find((a) => a.id === "milestone-1" && a.transforms[0] === "translateY(-100%)")
  expect(roll, "the drawer rolls open").toBeTruthy()

  // The page scrolls smoothly: it passes through more places than its start and its end, while the drawer rolls.
  const scrolls = await page.evaluate(() => window.scrolls)
  expect(new Set(scrolls).size, "a smooth scroll").toBeGreaterThan(3)
  const scrollEnd = await page.evaluate(() => window.scrollEnd)

  // The picked Graph card gets one outline, after the roll and the scroll end.
  const rings = animations.filter((a) => a.pseudo === "::after")
  expect(rings, "one outline").toHaveLength(1)
  const [ring] = rings
  expect(ring.duration).toBe(1260)
  expect(await page.evaluate((at) => {
    const card = window.motion.find((m) => m.at === at).el
    return card.matches("[data-graph-card][data-picked]") && card.closest("#milestone-1") !== null
  }, ring.at)).toBe(true)
  expect(ring.at).toBeGreaterThanOrEqual(roll.end)
  expect(ring.at).toBeGreaterThanOrEqual(scrollEnd)
})

// Each CSS animation of the page when it starts (conductor#582): its element, its name, its timing and the properties
// of its keyframes. The draw-in of the Performance charts is a CSS animation that the page's first paint starts.
function recordCss() {
  window.cssMotion = []
  document.addEventListener(
    "animationstart",
    (event) => {
      const animation = event.target.getAnimations().find((a) => a.animationName === event.animationName)
      if (!animation) return
      const timing = animation.effect.getComputedTiming()
      const skip = ["offset", "easing", "composite", "computedOffset"]
      window.cssMotion.push({
        el: event.target,
        name: event.animationName,
        duration: timing.duration,
        delay: timing.delay,
        first: animation.effect.getKeyframes()[0]?.transform ?? null,
        props: [...new Set(animation.effect.getKeyframes().flatMap((k) => Object.keys(k)).filter((key) => !skip.includes(key)))],
      })
    },
    true,
  )
}

// The draw-in of the Performance charts (conductor#582, mockup item 8). In each tile, one clip edge shows the line and
// its hour ticks from the left in 900 ms. The edge starts 120 ms after the tile starts. The band, the shades and the
// labels fade in over 380 ms. The end dot shows as the edge reaches it. Each next tile starts 90 ms later. Reduced motion: no CSS
// animation starts, and each chart shows whole.
test("the charts draw in from the left", async ({ page }) => {
  await page.addInitScript(recordCss)
  await open(page)
  const reduced = await reducedMotion(page)
  // The page loads its measures in the background after its first render (conductor#603), so the spec waits for them.
  await expect(page.locator("#performance [data-chart]").nth(1), "the page draws today's charts").toBeAttached()
  const charts = await page.locator("#performance [data-chart]").count()

  // Each line and each hour tick sits in the window that the clip edge of its chart moves: no part shows before it.
  const unclipped = await page.evaluate(() =>
    [...document.querySelectorAll("#performance [data-chart] [data-run], #performance [data-chart] [data-tick]")]
      .filter((el) => {
        const window = el.closest("[data-drawn]")?.parentElement
        return !window?.matches("[data-reveal]") || getComputedStyle(window).overflow !== "hidden"
      })
      .map((el) => el.outerHTML.slice(0, 80)),
  )
  expect(unclipped, "a line or a tick outside the clip edge").toEqual([])

  if (reduced) {
    expect(await page.evaluate(() => window.cssMotion.length), "no CSS animation starts under reduced motion").toBe(0)
    expect(await running(page), "no animation runs under reduced motion").toBe(0)
    const edges = await page.evaluate(() => [...document.querySelectorAll("#performance [data-reveal]")].map((el) => getComputedStyle(el).transform))
    expect(edges).toHaveLength(charts)
    for (const edge of edges) expect(edge, "each chart shows whole").toBe("none")
    return
  }

  await page.waitForFunction(
    (charts) => window.cssMotion.filter((m) => m.el.matches("[data-end-layer]")).length >= charts,
    charts,
  )

  const found = await page.evaluate(() => {
    const tiles = [...document.querySelectorAll("#performance [data-measure]")]
    const of = (m) => ({
      tile: tiles.indexOf(m.el.closest("[data-measure]")),
      part: m.el.dataset.fade ?? null,
      reveal: m.el.matches("[data-reveal]"),
      end: m.el.matches("[data-end-layer]"),
      first: m.first,
      duration: m.duration,
      delay: m.delay,
      props: m.props,
    })
    const mine = window.cssMotion.filter((m) => m.el.closest("#performance, #merged-today"))
    return Object.fromEntries(["progress-draw", "progress-draw-hold", "progress-fade"].map((name) => [name, mine.filter((m) => m.name === name).map(of)]).concat([["all", mine.map(of)]]))
  })

  for (const m of found.all) expect(m.props.every((p) => ["transform", "opacity"].includes(p)), `${m.part}: ${m.props}`).toBe(true)

  // The window slides in from the left, and its content slides back in step, on the same timing. So the edge moves
  // from the left side of the chart to its right side.
  const draws = found["progress-draw"]
  const holds = found["progress-draw-hold"]
  expect(draws, "one clip edge for each chart").toHaveLength(charts)
  expect(holds).toHaveLength(charts)
  for (const d of [...draws, ...holds]) {
    expect(d.duration).toBe(900)
    expect(d.delay).toBeCloseTo(120 + 90 * d.tile, 3)
  }
  for (const d of draws) expect(d.reveal).toBe(true)
  expect(draws.map((d) => d.first)).toEqual(draws.map(() => "translateX(-100%)"))
  expect(holds.map((d) => d.first)).toEqual(holds.map(() => "translateX(100%)"))

  const fades = found["progress-fade"]
  for (const { tile } of draws) {
    const parts = fades.filter((f) => f.tile === tile && f.part !== null)
    // Each tile fades its label, its value, its band with its shades, its axis and its note.
    const names = new Set(parts.map((f) => f.part))
    for (const part of ["label", "value", "band", "axis", "note"]) expect(names.has(part), `tile ${tile} fades its ${part}`).toBe(true)
    for (const f of parts) {
      expect(f.duration).toBe(380)
      expect(f.delay).toBeCloseTo(90 * tile, 3)
    }
  }

  // The end dot fades in as the edge reaches it.
  const pops = found["progress-fade"].filter((f) => f.end)
  expect(pops).toHaveLength(charts)
  for (const p of pops) expect(p.delay, "the end dot shows as the edge reaches it").toBeCloseTo(120 + 90 * p.tile + 900 - 80, 3)
})

// The merged-today count of the page head (conductor#582, mockup item 2). The Measures Sensor reads a merge. Then the
// count rolls up digit by digit, as each `data-roll` text of the page does. The count equals the sum of the hours of
// "Cards merged per hour". Reduced motion: the count shows the new value at once.
test("the merged-today count rolls up at a merge", async ({ page }) => {
  await open(page)
  const reduced = await reducedMotion(page)
  const merged = page.locator("#merged-today")
  await expect(merged).toHaveText("27")
  await settled(page)
  const from = await count(page)

  await step("merge")
  await expect(merged).toHaveAttribute("data-roll", "28")
  await expect(page.locator("#measure-cards_merged-note")).toContainText("28 in 24 h")

  if (reduced) {
    await expect(merged).toHaveText("28")
    return nothingMoves(page, from)
  }

  const rolls = (await since(page, from)).filter((a) => a.roll === "merged-today")
  onlyTransformAndOpacity(rolls)
  // Only the 7 rolls: out and up, and the 8 in from below. The 2 stays still.
  expect(rolls).toHaveLength(2)
  expect(rolls.filter((m) => m.transforms[0] === "translateY(100%)")).toHaveLength(1)
  for (const m of rolls) {
    expect(m.duration).toBe(320)
    expect(m.easing).toBe(OUT)
  }

  await settled(page)
  await expect(merged).toHaveText("28")
})
