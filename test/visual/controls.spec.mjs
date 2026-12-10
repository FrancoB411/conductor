// The visual test of the Controls page (conductor#203): the real read-only page in each of its states (start, saved,
// moved, error), which ConductorWeb.ControlsPages saved (out/stories/controls.json). The approved design is
// designs/controls.html without its form. The test opens each page in a real browser at 1440 px and 390 px and compares
// the picture of the whole page with baselines/controls-<state>-<width>.png. The pictures of the parts are the story
// pages of stories.spec.mjs.
//
// Run from the repo root: `mix test --only e2e` (test/features/conductor_203_test.exs saves the pages and runs this
// file), or by hand after the pages are saved: `(cd test/visual && npx playwright test controls.spec.mjs)`.
import { test, expect } from "@playwright/test"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { pinned, serve, stories } from "./serve.mjs"

const { pages } = JSON.parse(readFileSync(join(stories, "controls.json"), "utf8"))
let server

// The pictures and their baselines come from the browser and the fonts of flake.nix (conductor#406).
test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

for (const { state, file } of pages) {
  test(`controls ${state}`, async ({ page }) => {
    // The page reaches only the server of the saved pages.
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    await page.evaluate(() => document.fonts.ready)
    const { width } = test.info().project.use.viewport
    await expect(page).toHaveScreenshot(`controls-${state}-${width}.png`, { fullPage: true })
  })
}
