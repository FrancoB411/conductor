// The info pop-up of each Performance chart (conductor#645), as the Owner approved it in the design "Progress chart
// info pop-up". test/features/conductor_645_test.exs saves the Progress page with the values of that design as
// out/stories/<MEASURE_INFO_PAGE> and runs each test by its name (--grep). The saved page loads only the stylesheet,
// so each test loads the placement script of the pop-up itself, assets/js/measure_info.js, as app.js does.
//
// Each test checks the boxes of the pop-up in the window. Three tests compare one picture with its baseline:
// - measure-info-below-1440.png: "Build to merge" opens below its icon;
// - measure-info-above-1440.png: "Change failure rate", in the last row, opens above its icon, with its yellow box;
// - measure-info-drawer-390.png: "Page load (p90)" opens as a drawer from the bottom of a phone.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_645_test.exs`.
import { test, expect } from "@playwright/test"
import { pinned, serve } from "./serve.mjs"

const file = process.env.MEASURE_INFO_PAGE ?? "progress-645.html"
let server

test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

// Opens the saved page with the placement script, and waits for its fonts.
async function open(page) {
  await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
  await page.goto(`${server.origin}/stories/${file}`)
  await page.addScriptTag({ url: "/js/measure_info.js", type: "module" })
  await page.waitForFunction(() => document.documentElement.hasAttribute("data-measure-info-ready"))
  await page.evaluate(() => document.fonts.ready)
}

// The script places a pop-up in the frame after it opens, and the pop-up fades in: wait for two frames, then for the
// end of each transition.
const frames = async (page) => {
  await page.evaluate(() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done))))
  await page.waitForFunction(() => document.getAnimations().every((a) => a.playState !== "running"))
}

// The fill of the ring of the info icon of `name`: "none" while its pop-up is closed.
const ring = (page, name) =>
  page.evaluate((name) => getComputedStyle(document.querySelector(`#measure-${name} [data-info-ring]`)).fill, name)

const icon = (page, name) => page.locator(`#measure-${name} [data-info-icon]`)
const popup = (page, name) => page.locator(`#measure-${name}-info`)

// The box of the pop-up of `name`, of its icon and of the window, and the side that the script picked.
const boxes = async (page, name) => {
  await frames(page)
  return page.evaluate((name) => {
    const box = (el) => {
      const r = el.getBoundingClientRect()
      return { left: r.left, right: r.right, top: r.top, bottom: r.bottom, width: r.width, height: r.height }
    }
    const pop = document.getElementById(`measure-${name}-info`)
    return {
      pop: box(pop),
      icon: box(document.querySelector(`#measure-${name} [data-info-icon]`)),
      side: pop.dataset.side,
      open: pop.matches(":popover-open"),
      scrolls: pop.scrollHeight > pop.clientHeight,
      window: { width: document.documentElement.clientWidth, height: window.innerHeight },
    }
  }, name)
}

// No part of the pop-up is outside the window.
function inside({ pop, window }) {
  expect(pop.left, "the pop-up starts inside the window").toBeGreaterThanOrEqual(0)
  expect(pop.top, "the pop-up starts inside the window").toBeGreaterThanOrEqual(0)
  expect(pop.right, "the pop-up ends inside the window").toBeLessThanOrEqual(window.width)
  expect(pop.bottom, "the pop-up ends inside the window").toBeLessThanOrEqual(window.height)
}

test("a chart near the bottom opens upward", async ({ page }) => {
  await open(page)
  // The Reliability row is the last row of the page: at the bottom of the page, it sits at the bottom of the window.
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight))

  await icon(page, "owner_messages_per_card").click()
  const found = await boxes(page, "owner_messages_per_card")
  expect(found.open).toBe(true)
  expect(found.window.height - found.icon.bottom, "the icon sits near the bottom of the window").toBeLessThan(found.pop.height)
  expect(found.side).toBe("above")
  expect(found.pop.bottom, "the pop-up ends above the icon").toBeLessThanOrEqual(found.icon.top)
  inside(found)

  // The chart beside it opens above too, and shows its yellow box. Only one pop-up is open at a time.
  await icon(page, "change_failure_rate").click()
  await expect(popup(page, "owner_messages_per_card")).not.toBeVisible()
  const caveat = await boxes(page, "change_failure_rate")
  expect(caveat.side).toBe("above")
  inside(caveat)
  await expect(popup(page, "change_failure_rate").locator("[data-info-caveat]")).toBeVisible()
  await frames(page)
  await expect(page).toHaveScreenshot("measure-info-above-1440.png")
})

test("a click outside closes the pop-up", async ({ page }) => {
  await open(page)
  await page.locator("#performance").scrollIntoViewIfNeeded()

  await icon(page, "build_to_merge").click()
  const found = await boxes(page, "build_to_merge")
  expect(found.open).toBe(true)
  expect(found.side).toBe("below")
  expect(found.pop.top, "the pop-up starts under the icon").toBeGreaterThanOrEqual(found.icon.bottom)
  inside(found)
  // While its pop-up is open, the icon fills.
  expect(await ring(page, "build_to_merge"), "the icon fills while its pop-up is open").not.toBe("none")
  await expect(page).toHaveScreenshot("measure-info-below-1440.png")

  // A click on the page, outside the pop-up and its icon.
  await page.mouse.click(found.window.width - 4, 4)
  await expect(popup(page, "build_to_merge")).not.toBeVisible()
  expect(await ring(page, "build_to_merge"), "the icon is a ring again").toBe("none")

  // Escape and the × close it too.
  await icon(page, "build_to_merge").click()
  await expect(popup(page, "build_to_merge")).toBeVisible()
  await page.keyboard.press("Escape")
  await expect(popup(page, "build_to_merge")).not.toBeVisible()
  await icon(page, "build_to_merge").click()
  await popup(page, "build_to_merge").locator("[data-info-close]").click()
  await expect(popup(page, "build_to_merge")).not.toBeVisible()
})

test("the phone shows a drawer that fits its content", async ({ page }) => {
  await open(page)

  await icon(page, "page_load").click()
  const found = await boxes(page, "page_load")
  expect(found.open).toBe(true)
  expect(found.side).toBe("sheet")
  // The drawer lies on the bottom of the screen, across its whole width.
  expect(found.pop.left).toBe(0)
  expect(found.pop.width).toBe(found.window.width)
  expect(Math.abs(found.pop.bottom - found.window.height), "the drawer ends at the bottom").toBeLessThanOrEqual(1)
  // No taller than its content: it does not scroll inside, and it leaves the top of the screen free.
  expect(found.scrolls, "the drawer scrolls inside").toBe(false)
  expect(found.pop.height).toBeLessThanOrEqual(found.window.height * 0.9)
  await expect(popup(page, "page_load").locator("[data-info-handle]")).toBeVisible()
  await expect(page).toHaveScreenshot("measure-info-drawer-390.png")
})

test("a tap outside closes the drawer", async ({ page }) => {
  await open(page)

  await icon(page, "page_load").click()
  await expect(popup(page, "page_load")).toBeVisible()
  // A tap above the drawer closes it.
  const width = page.viewportSize().width
  await page.mouse.click(width / 2, 8)
  await expect(popup(page, "page_load")).not.toBeVisible()
})
