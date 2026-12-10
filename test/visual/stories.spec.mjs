// The visual test of the Storybook (conductor#248, Step 5): each story page holds all the states of its part, so one
// picture of a page at a width covers the part. The test opens each page that Conductor.StoryPages saved
// (out/stories/index.json) in a real browser and compares the picture of its states with baselines/story-<part>-<width>.png.
//
// Run from the repo root: `mix test --only e2e` (test/conductor_web/storybook_visual_test.exs saves the pages and runs
// this file), or by hand after `MIX_ENV=test mix run test/visual/stories.exs`: `(cd test/visual && npx playwright test)`.
import { test, expect } from "@playwright/test"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { pinned, serve, stories } from "./serve.mjs"

const { pages } = JSON.parse(readFileSync(join(stories, "index.json"), "utf8"))
let server

// The pictures and their baselines come from the browser and the fonts of flake.nix (conductor#406).
test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

for (const { story, file, target } of pages) {
  test(story, async ({ page }) => {
    // The page reaches only the server of the saved pages.
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    // The Storybook scrolls its story in a box of the window's height, beside its fixed side menu. The picture takes
    // the whole list of states at the full width of the window, with no side menu: it shows the part, not the menu.
    await page.addStyleTag({ content: "#psb-sidebar-container { display: none } #psb-main { position: static } #psb-live-container, #psb-story-live { height: auto !important; overflow: visible !important }" })
    await page.evaluate(() => document.fonts.ready)
    await expect(page.locator(target)).toHaveScreenshot(`story-${story}.png`)
  })
}
