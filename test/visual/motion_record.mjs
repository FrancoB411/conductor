// The recorder of the motion of the Progress page (conductor#569), for progress_motion.spec.mjs and lane_slide.spec.mjs
// (conductor#661). Each page records each animation that a script starts (Element.animate), with its element, its
// keyframes and its timing, when it starts and when it ends. A spec reads the record before and after its change. The
// spec changes the world of its feature test with one POST to STEP_URL<step>; the step answers when Conductor holds
// the change.
import { expect } from "@playwright/test"

const base = process.env.START_URL
const steps = process.env.STEP_URL

// START_URL and STEP_URL are set.
export function needsUrls() {
  expect(base, "START_URL names the start page that Conductor serves").toBeTruthy()
  expect(steps, "STEP_URL names the step server of the feature test").toBeTruthy()
}

// The curves of assets/css/progress_motion.css, as the browser writes them.
export const LANE = "cubic-bezier(0.42, 0, 0.58, 1)"
export const OUT = "cubic-bezier(0.16, 1, 0.3, 1)"
export const MIRROR = "cubic-bezier(0.7, 0, 0.84, 0)"

// Each animation that a script starts: its element, its keyframes, its timing, and when it starts and ends.
export function record() {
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

export const main = (page) => page.locator("[data-phx-main]")

// Opens the page at `path`, with the recorder, and waits until LiveView connected it, the page shows its first data and
// the fonts loaded. The connected page first shows its frame, with no Lane card, and loads its data after that.
export async function open(page, path = "/progress") {
  await page.addInitScript(record)
  await page.goto(new URL(path, base).href)
  await expect(main(page)).toHaveClass(/phx-connected/)
  await expect(page.locator("#progress-motion[data-loaded]")).toHaveCount(1)
  await page.evaluate(() => document.fonts.ready)
}

export const reducedMotion = (page) => page.evaluate(() => matchMedia("(prefers-reduced-motion: reduce)").matches)

// Runs one step of the world, and waits for its answer.
export async function step(name) {
  const answer = await fetch(new URL(name, steps), { method: "POST" })
  expect(answer.status, `the step ${name}`).toBe(204)
}

// The animations that started since `from` (an index into the record), as plain data: the element's id (or the id of
// its closest element with one), the pseudo-element, the properties of the keyframes, the duration, the curve, when it
// started and ended, and the `transform` of each keyframe.
export const since = (page, from = 0) =>
  page.evaluate((from) =>
    window.motion.slice(from).map((m) => ({
      id: m.el.id || m.el.closest("[id]")?.id || null,
      roll: m.el.closest("[data-roll]")?.id ?? null,
      pseudo: m.pseudo,
      props: [...new Set(m.keyframes.flatMap((k) => Object.keys(k)).filter((key) => !["offset", "easing", "composite"].includes(key)))],
      transforms: m.keyframes.map((k) => k.transform ?? null),
      duration: m.timing.duration,
      easing: m.easing,
      at: m.at,
      end: m.end,
    })), from)

export const count = (page) => page.evaluate(() => window.motion.length)

// The running CSS animations and transitions of the page, and the running script animations.
export const running = (page) => page.evaluate(() => document.getAnimations().filter((a) => a.playState === "running").length)

// The top of each element by its id, in page coordinates.
export const tops = (page, selector) =>
  page.evaluate(
    (selector) => Object.fromEntries([...document.querySelectorAll(selector)].map((el) => [el.id, el.getBoundingClientRect().top + scrollY])),
    selector,
  )

// The Lane cards, the tray and the panels below the stack.
export const MOVERS = "#lanes-stack > article, #lanes-tray, #milestones, #performance"

// Waits until each animation of the record ended.
export const settled = (page) => page.waitForFunction(() => window.motion.every((m) => m.end !== null))

// Each animation moves only `transform` and `opacity`.
export function onlyTransformAndOpacity(animations) {
  for (const a of animations) expect(a.props.every((p) => ["transform", "opacity"].includes(p)), `${a.id}: ${a.props}`).toBe(true)
}

// The slides of `id`: its animations of `transform`.
export const slides = (animations, id) => animations.filter((a) => a.id === id && a.pseudo === null && a.props.includes("transform") && !a.roll)

// The reduced-motion branch of each test: no script started an animation, and the page runs none.
export async function nothingMoves(page, from) {
  expect(await since(page, from), "no script animates under reduced motion").toEqual([])
  expect(await running(page), "no CSS animation or transition runs under reduced motion").toBe(0)
}
