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
import { pinned, serve, stories } from "./serve.mjs"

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
    await page.evaluate(() => document.fonts.ready)
    const { width } = test.info().project.use.viewport
    // The page fits its width: no part of it, such as the dependency tray (conductor#427), scrolls sideways.
    expect(await page.evaluate(() => document.documentElement.scrollWidth), "the page scrolls sideways").toBeLessThanOrEqual(width)
    await expect(page).toHaveScreenshot(`progress-${state}-${width}.png`, { fullPage: true })
  })
}
