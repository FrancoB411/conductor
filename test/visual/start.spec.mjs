// The visual test of the start page (conductor#363): the real page in each theme, dark and light, which
// ConductorWeb.StartPages saved (out/stories/start.json). The test opens each one in a real browser at 1440 px and
// 390 px and compares the picture of the whole page with baselines/start-<theme>-<width>.png.
//
// Run from the repo root: `mix test --only e2e` (test/conductor_web/start_visual_test.exs saves the pages and runs this
// file), or by hand after the pages are saved: `(cd test/visual && npx playwright test start.spec.mjs)`.
import { test, expect } from "@playwright/test"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { pinned, serve, stories } from "./serve.mjs"

const { pages } = JSON.parse(readFileSync(join(stories, "start.json"), "utf8"))
let server

// The pictures and their baselines come from the browser and the fonts of flake.nix (conductor#406).
test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

for (const { theme, file } of pages) {
  test(`start ${theme}`, async ({ page }) => {
    // The page reaches only the server of the saved pages.
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    await page.evaluate(() => document.fonts.ready)
    const { width } = test.info().project.use.viewport
    await expect(page).toHaveScreenshot(`start-${theme}-${width}.png`, { fullPage: true })
  })
}
