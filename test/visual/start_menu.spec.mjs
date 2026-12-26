// The side menu of the start page (conductor#363, scenarios 5 and 6): a real browser opens the page that Conductor serves at
// START_URL, at 1440 px and 390 px wide, with motion allowed. test/features/conductor_363_test.exs starts Conductor on
// a free port, sets START_URL and runs each test by its name (--grep), one test for each Then step that needs a browser:
//   "the side menu loads closed and still"               Then the side menu is closed, and nothing moves at page load
//   "the side menu slides in from the left on the icon"  Then the side menu slides in from the left
//   "a big card opens its page with the side menu open and still"  scenario 6: And the side menu does not slide in
//
// Run from the repo root: `mix test --only e2e test/features/conductor_363_test.exs`.
import { test, expect } from "@playwright/test"

const start = process.env.START_URL

test.beforeAll(() => expect(start, "START_URL names the start page that Conductor serves").toBeTruthy())

// Before the page's own scripts run, the page records each move of the side menu in window.menuMoves: each change of
// its class, with the first keyframe of the transform transition that the change starts (read at once, as a slow
// frame may end the transition before its events fire), and each transition or animation that ends or starts.
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    window.menuMoves = []
    const isMenu = (el) => el.id === "side-menu"
    const firstTransform = (el) =>
      el.getAnimations().find((a) => a.transitionProperty === "transform")?.effect.getKeyframes()[0].transform
    new MutationObserver((changes) => {
      for (const { target } of changes) if (isMenu(target)) window.menuMoves.push(["class", firstTransform(target)])
    }).observe(document, { subtree: true, attributes: true, attributeFilter: ["class"] })
    for (const type of ["transitionend", "animationstart"]) {
      document.addEventListener(
        type,
        (event) => {
          if (!isMenu(event.target)) return
          const left = Math.round(event.target.getBoundingClientRect().left)
          window.menuMoves.push([type, event.propertyName ?? event.animationName, left])
        },
        true,
      )
    }
  })
})

// Opens the start page and waits until LiveView connected it, so the icon runs its JS command. The page opens with
// reduced motion, so its 3D hero shows the still picture for good (assets/js/landing/hero-choice.js): Chromium draws the
// moving hero slowly on a CPU (conductor#774). Then the browser allows motion again, so the menu slides. A test that
// checks the load itself asks for the `movingHero`.
async function open(page, { movingHero = false } = {}) {
  if (!movingHero) await page.emulateMedia({ reducedMotion: "reduce" })
  await page.goto(start)
  await page.locator("[data-phx-main].phx-connected").waitFor()
  if (!movingHero) {
    await page.locator(".study-scene[data-still][data-ready]").waitFor()
    await page.emulateMedia({ reducedMotion: "no-preference" })
  }
  return page.locator("#side-menu")
}

const moves = (page) => page.evaluate(() => window.menuMoves)

test("the side menu loads closed and still", async ({ page }) => {
  // The menu could move at load only in a browser that allows motion then.
  const menu = await open(page, { movingHero: true })

  // Closed: the menu lies left of the screen, and the browser hides it from the Owner and from a screen reader.
  await expect(menu).toBeHidden()
  expect(await menu.evaluate((el) => el.getBoundingClientRect().right)).toBeLessThanOrEqual(0)

  // Still: from the first script of the page to one second after LiveView connected, the menu's class stays, and no
  // transition or animation of the menu ends or starts.
  await page.waitForTimeout(1000)
  expect(await moves(page)).toEqual([])
  await expect(menu).toBeHidden()
})

test("the side menu slides in from the left on the icon", async ({ page }) => {
  const menu = await open(page)
  await page.locator("#nav-toggle").click()

  // The press changes the menu's class, which starts a transition of its transform from a full width left of the
  // screen, translateX(-100%) (conductor#383); the transition ends with the menu at the left edge.
  await expect.poll(() => moves(page)).toContainEqual(["transitionend", "transform", 0])
  expect(await moves(page)).toContainEqual(["class", "translateX(-100%)"])

  await expect(menu).toBeVisible()
  await expect(menu.locator("a")).toHaveText(["Progress", "Controls", "Docs"])
  await expect(page.locator("#nav-toggle")).toHaveAttribute("aria-expanded", "true")
})

test("a big card opens its page with the side menu open and still", async ({ page }) => {
  await open(page)
  await page.locator("#start-progress").click()
  await page.waitForURL(/\/progress/)
  await page.locator("[data-phx-main].phx-connected").waitFor()
  const menu = page.locator("#side-menu")

  // Open at once: the Progress page loads with the menu at the left edge, showing its links.
  await expect(menu).toBeVisible()
  expect(await menu.evaluate((el) => Math.round(el.getBoundingClientRect().left))).toBe(0)
  await expect(menu.locator("a[aria-current=page]")).toHaveText("Progress")

  // Still: from the first script of the Progress page to one second after LiveView connected, nothing of it moves.
  await page.waitForTimeout(1000)
  expect(await moves(page)).toEqual([])
})
