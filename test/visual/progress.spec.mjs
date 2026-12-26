// The visual test of the Progress page (conductor#182): the real page in each data state of its approved design
// (designs/progress.html: empty, one, short, long, error; its Engineers panel is designs/progress-lanes.html, v39,
// conductor#427), which ConductorWeb.ProgressPages saved
// (out/stories/progress.json). The test opens each one in a real browser at 1440 px and 390 px and compares the picture
// of the whole page with baselines/progress-<state>-<width>.png. The pictures of the parts are the story pages of
// stories.spec.mjs.
//
// Run from the repo root: `mix test --only e2e` (test/features/conductor_182_test.exs saves the pages and runs this
// file), or by hand after the pages are saved: `(cd test/visual && npx playwright test progress.spec.mjs)`.
import { test, expect } from "@playwright/test"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { pinned, serve, stillLayers, stories } from "./serve.mjs"

const { pages } = JSON.parse(readFileSync(join(stories, "progress.json"), "utf8"))
let server

// The pictures and their baselines come from the browser and the fonts of flake.nix (conductor#406).
test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

for (const { state, file } of pages) {
  test(`progress ${state}`, async ({ page }) => {
    // The page reaches only the server of the saved pages.
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    await page.addStyleTag({ content: stillLayers })
    await page.evaluate(() => document.fonts.ready)
    const { width } = test.info().project.use.viewport
    // The page fits its width: no part of it, such as the dependency tray (conductor#427), scrolls sideways.
    expect(await page.evaluate(() => document.documentElement.scrollWidth), "the page scrolls sideways").toBeLessThanOrEqual(width)
    // The dates under "Cards done per day" do not overlap, and none leaves the tile (conductor#733).
    const tile = await page.locator("#measure-cards_per_day").boundingBox()
    const dates = await page.locator("#measure-cards_per_day [data-axis] text").evaluateAll((texts) =>
      texts.map((text) => text.getBoundingClientRect()).map(({ left, right }) => ({ left, right })).sort((a, b) => a.left - b.left))
    if (["short", "long"].includes(state)) expect(dates, "four dates and today").toHaveLength(5)
    dates.forEach(({ left, right }, i) => {
      expect(left, "a date starts after the one before it").toBeGreaterThan(i === 0 ? tile.x : dates[i - 1].right)
      expect(right, "a date ends inside the tile").toBeLessThan(tile.x + tile.width)
    })
    await expect(page).toHaveScreenshot(`progress-${state}-${width}.png`, { fullPage: true })
  })
}

// The section Capacity (conductor#732) in each theme: two rows of three tiles at 1440 px, and nothing scrolls sideways.
for (const theme of ["dark", "light"]) {
  test(`progress capacity ${theme}`, async ({ page }) => {
    const { file } = pages.find(({ state }) => state === "short")
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    await page.addStyleTag({ content: stillLayers })
    // The sticky top bar would lie over the picture.
    await page.addStyleTag({ content: "#top-bar { display: none }" })
    await page.evaluate((theme) => document.documentElement.setAttribute("data-theme", theme), theme)
    await page.evaluate(() => document.fonts.ready)
    const { width } = test.info().project.use.viewport
    const section = page.locator("#performance-capacity")
    const tiles = await section.locator("[data-measure]").evaluateAll((all) => all.map((tile) => tile.getBoundingClientRect().top))
    expect(tiles, "six tiles").toHaveLength(6)
    expect(new Set(tiles).size, "the rows of the section").toBe(width === 1440 ? 2 : 6)
    expect(await section.evaluate((el) => el.scrollWidth - el.clientWidth), "the section scrolls sideways").toBe(0)
    expect(await page.evaluate(() => document.documentElement.scrollWidth), "the page scrolls sideways").toBeLessThanOrEqual(width)
    await expect(section).toHaveScreenshot(`progress-capacity-${theme}-${width}.png`)
  })
}

// Each drawer of the Milestones panel (conductor#485) and of the Shipped panel (conductor#499) opens to the width of the
// page: with every drawer open, the page does not scroll sideways, and no element of a drawer scrolls inside it. An
// open drawer of the Shipped panel shows its graph.
for (const { state, file } of pages) {
  test(`progress ${state} drawers`, async ({ page }) => {
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    await page.evaluate(() => document.fonts.ready)
    const { width } = test.info().project.use.viewport
    const found = await page.evaluate(() => {
      const drawers = [...document.querySelectorAll("#milestones details, #shipped details")]
      for (const drawer of drawers) drawer.open = true
      const shipped = [...document.querySelectorAll("#shipped details")].map((drawer) =>
        drawer.querySelector("[data-drawer]").getBoundingClientRect().height)
      const scrolls = (v) => v === "auto" || v === "scroll"
      const scrollers = drawers.flatMap((drawer) => [...drawer.querySelectorAll("*")].filter((el) => {
        const { overflowX, overflowY } = getComputedStyle(el)
        return (scrolls(overflowX) && el.scrollWidth > el.clientWidth) || (scrolls(overflowY) && el.scrollHeight > el.clientHeight)
      }).map((el) => el.outerHTML.slice(0, 120)))
      return { scrollWidth: document.documentElement.scrollWidth, scrollers, shipped }
    })
    for (const height of found.shipped) expect(height, "an open shipped drawer shows its graph").toBeGreaterThan(100)
    expect(found.scrollWidth, "the page scrolls sideways with its drawers open").toBeLessThanOrEqual(width)
    expect(found.scrollers, "an element of a drawer scrolls inside it").toEqual([])
  })
}

// The top bar stays above the open Card and its tray when the page scrolls (conductor#465): the page in its state
// "short" scrolls until the top Lane card, then the tray, starts 20 px from the top of the window, under the sticky top
// bar. The drawer of its milestone is open first, as after a press on the tray's link: with no tray of a daily count
// (conductor#487) and every drawer closed, the page at 1440 px holds too little under the tray to scroll it that far. At each point of the top bar over the card or the tray the browser finds the top bar, and the picture of the
// window at the first scroll matches baselines/progress-scrolled-<width>.png.
test("progress scrolled", async ({ page }) => {
  const { file } = pages.find(({ state }) => state === "short")
  await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
  await page.goto(`${server.origin}/stories/${file}`)
  await page.evaluate(() => document.fonts.ready)
  const { width } = test.info().project.use.viewport

  await page.evaluate(() => {
    for (const drawer of document.querySelectorAll("#milestones details")) drawer.open = true
  })

  for (const part of ["#lanes-stack > article[data-top]", "[data-tray]"]) {
    const found = await page.evaluate((selector) => {
      const el = document.querySelector(selector)
      window.scrollTo(0, el.getBoundingClientRect().top + window.scrollY - 20)
      const bar = document.querySelector("#top-bar").getBoundingClientRect()
      const box = el.getBoundingClientRect()
      // Points across the part, 12 px under its top edge: all inside the top bar, which is 64 px high.
      const xs = [0.1, 0.5, 0.9].map((f) => box.left + f * box.width)
      return {
        top: box.top,
        bar: bar.bottom,
        hits: xs.map((x) => document.elementFromPoint(x, box.top + 12)?.closest("#top-bar") != null),
      }
    }, part)

    expect(found.top + 12, `${part} starts under the top bar`).toBeLessThan(found.bar)
    expect(found.hits, `the top bar covers ${part}`).toEqual([true, true, true])
    if (part.startsWith("#lanes")) await expect(page).toHaveScreenshot(`progress-scrolled-${width}.png`)
  }
})
