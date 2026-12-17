// The status pill while Conductor acts (conductor#492), as the Owner approved it in the mockup of 2026-12-16
// (https://claude.ai/artifact/XLh5SnLesmCwymQNU2TqPP). It opens the saved story page of the pill at 1440 px and 390 px,
// with motion allowed, and checks the rules of the transition:
// - each extended pill has the same width;
// - with `data-acting` the pill folds to a circle of its own height, its word hides, and its dot pulses in the accent
//   color; without it, the pill extends again with its word and the color of its state;
// - the dot does not move between the two shapes.
// The pill reads `data-acting` from the lane's `acting`, as data: this test sets the attribute as LiveView does. It
// takes no picture: stories.spec.mjs compares the picture of each shape with its baseline. The timings are kept by
// review against the mockup.
//
// Run from the repo root: `mix test --only e2e` (test/conductor_web/status_pill_e2e_test.exs saves the pages and runs
// this file), or by hand after `MIX_ENV=test mix run test/visual/stories.exs`: `(cd test/visual && npx playwright test
// status_pill.spec.mjs)`.
import { test, expect } from "@playwright/test"
import { pinned, serve } from "./serve.mjs"

let server

test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

// Longer than the longest transition of the pill: 260 ms of width, 300 ms of color, 120 + 160 ms of the word.
const settle = 600

// The box of the pill, the box of its dot, its color and the dot's animation.
const measure = (pill) =>
  pill.evaluate((el) => {
    const dot = el.querySelector(".status-pill-dot")
    const label = el.querySelector(".status-pill-label")
    const box = el.getBoundingClientRect()
    const d = dot.getBoundingClientRect()
    return {
      width: box.width,
      height: box.height,
      dotX: d.left + d.width / 2,
      dotY: d.top + d.height / 2,
      color: getComputedStyle(el).color,
      label: Number(getComputedStyle(label).opacity),
      animation: getComputedStyle(dot).animationName,
    }
  })

// The color of the theme's accent, resolved by the browser.
const accent = (page) =>
  page.evaluate(() => {
    const probe = document.createElement("span")
    probe.style.color = "var(--color-accent)"
    document.body.append(probe)
    const color = getComputedStyle(probe).color
    probe.remove()
    return color
  })

test.beforeEach(async ({ page }) => {
  await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
  await page.goto(`${server.origin}/stories/status_pill.html`)
  await page.evaluate(() => document.fonts.ready)
})

test("each extended pill has the same width", async ({ page }) => {
  const pills = page.locator(".status-pill:not([data-acting])")
  const widths = await pills.evaluateAll((els) => els.map((el) => el.getBoundingClientRect().width))
  expect(widths.length, "the story shows each state").toBeGreaterThan(15)
  expect(new Set(widths).size, `the widths ${widths}`).toBe(1)
})

test("the pill folds to a pulsing accent dot while Conductor acts, and extends when the new state arrives", async ({ page }) => {
  // The pill of ci_running, the first one with the word "CI".
  const pill = page.locator(".status-pill", { has: page.getByText("CI", { exact: true }) }).first()
  const extended = await measure(pill)
  expect(extended.label).toBe(1)

  // Conductor acts: LiveView sets data-acting from the lane.
  await pill.evaluate((el) => el.setAttribute("data-acting", ""))
  await page.waitForTimeout(settle)
  const folded = await measure(pill)
  expect(Math.abs(folded.width - folded.height), "a circle of the pill's height").toBeLessThan(0.5)
  expect(folded.label, "the word is hidden").toBe(0)
  expect(folded.animation).toBe("status-pill-pulse")
  expect(folded.color).toBe(await accent(page))
  expect(Math.abs(folded.dotX - extended.dotX), "the dot does not move sideways").toBeLessThan(0.5)
  expect(Math.abs(folded.dotY - extended.dotY), "the dot does not move up or down").toBeLessThan(0.5)

  // It stays a dot until the new state arrives.
  await page.waitForTimeout(settle)
  expect((await measure(pill)).width).toBe(folded.width)

  // The new state arrives: the pill extends with its word and the color of its state.
  await pill.evaluate((el) => el.removeAttribute("data-acting"))
  await page.waitForTimeout(settle)
  const arrived = await measure(pill)
  expect(arrived.width).toBe(extended.width)
  expect(arrived.color).toBe(extended.color)
  expect(arrived.label).toBe(1)
  expect(arrived.animation).toBe("none")
})

test("the dot sits at the same place in the folded and in the extended story", async ({ page }) => {
  const at = (el) => {
    const pill = el.getBoundingClientRect()
    const dot = el.querySelector(".status-pill-dot").getBoundingClientRect()
    return { x: dot.left + dot.width / 2 - pill.left, y: dot.top + dot.height / 2 - pill.top }
  }
  const folded = await page.locator(".status-pill[data-acting]").first().evaluate(at)
  const extended = await page.locator(".status-pill:not([data-acting])").first().evaluate(at)
  expect(Math.abs(folded.x - extended.x)).toBeLessThan(0.5)
  expect(Math.abs(folded.y - extended.y)).toBeLessThan(0.5)
})
