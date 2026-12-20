// The visual test of the Storybook (conductor#248, Step 5): each story page holds all the states of its part, so one
// picture of a page at a width covers the part. The test opens each page that Conductor.StoryPages saved
// (out/stories/index.json) in a real browser and compares the picture of its states with baselines/story-<part>-<width>.png.
//
// Run from the repo root: `mix test --only e2e` (test/conductor_web/storybook_visual_test.exs saves the pages and runs
// this file), or by hand after `MIX_ENV=test mix run test/visual/stories.exs`: `(cd test/visual && npx playwright test)`.
import { test, expect } from "@playwright/test"
import { readFileSync } from "node:fs"
import { join } from "node:path"
import { pinned, serve, stillLayers, stories } from "./serve.mjs"

const { pages } = JSON.parse(readFileSync(join(stories, "index.json"), "utf8"))
let server

// The pictures and their baselines come from the browser and the fonts of flake.nix (conductor#406).
test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

// Each page in the dark theme, its baseline story-<part>-<width>.png; a part of the Engineers panel in the light theme
// too, story-<part>-light-<width>.png, and with no sideways scroll at either width (conductor#453).
for (const { story, file, target, themes = ["dark"], no_side_scroll: noSideScroll = false } of pages) for (const theme of themes) {
  const name = theme === "dark" ? story : `${story} light`
  test(name, async ({ page }) => {
    // The page reaches only the server of the saved pages.
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/${file}`)
    // The Storybook scrolls its story in a box of the window's height, beside its fixed side menu. The picture takes
    // the whole list of states at the full width of the window, with no side menu: it shows the part, not the menu.
    await page.addStyleTag({ content: "#psb-sidebar-container { display: none } #psb-main { position: static } #psb-live-container, #psb-story-live { height: auto !important; overflow: visible !important }" })
    await page.addStyleTag({ content: stillLayers })
    // A part of the Engineers panel takes the full width, and its state's code (its whole data set) would fill the
    // picture: the picture shows the part only.
    if (noSideScroll) await page.addStyleTag({ content: `${target} [id$="-code"] { display: none }` })
    if (theme !== "dark") await page.evaluate((t) => document.documentElement.setAttribute("data-theme", t), theme)
    await page.evaluate(() => document.fonts.ready)
    if (noSideScroll) {
      // Each state of the part fits the width of its box, and the page does not scroll sideways.
      // Each state draws in its own story box (StoryBox, the one element of the box with `antialiased`).
      const wide = await page.locator(target).evaluate((story) => {
        const over = [...story.querySelectorAll("div.antialiased")].flatMap((box) =>
          [...box.querySelectorAll("*")].filter((el) => el.getBoundingClientRect().right > box.getBoundingClientRect().right + 0.5))
        return { page: document.documentElement.scrollWidth > document.documentElement.clientWidth, over: over.map((el) => el.outerHTML.slice(0, 120)) }
      })
      expect(wide, `${story} ${theme}: nothing reaches past the right edge`).toEqual({ page: false, over: [] })

      // No two texts of a state stand on each other (conductor#485): the box of each line of text that shows, cut to
      // each box above it that hides what overflows, such as a Card of fixed height or a title of 2 lines.
      const overlaps = await page.locator(target).evaluate((story) => {
        const visible = (rect, el) => {
          let r = { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom }
          for (let up = el; up && up !== story; up = up.parentElement) {
            const style = getComputedStyle(up)
            if (style.overflow !== "visible" || style.webkitLineClamp !== "none") {
              const c = up.getBoundingClientRect()
              r = { left: Math.max(r.left, c.left), right: Math.min(r.right, c.right), top: Math.max(r.top, c.top), bottom: Math.min(r.bottom, c.bottom) }
            }
          }
          return r.right - r.left > 0.5 && r.bottom - r.top > 0.5 ? r : null
        }
        return [...story.querySelectorAll("div.antialiased")].flatMap((box) => {
          const walker = document.createTreeWalker(box, NodeFilter.SHOW_TEXT)
          const texts = []
          let n = 0
          for (let node = walker.nextNode(); node; node = walker.nextNode(), n++) {
            // A text of an icon is no text of the picture; a Card of a graph stands in a foreignObject of its svg.
            const inSvg = node.parentElement.closest("svg") && !node.parentElement.closest("foreignObject")
            if (!node.textContent.trim() || inSvg || node.parentElement.closest("[id$='-code']")) continue
            // A text that the browser does not show, such as the inside of a closed drawer, is no text of the picture.
            if (!node.parentElement.checkVisibility({ contentVisibilityAuto: true, visibilityProperty: true })) continue
            const range = document.createRange()
            range.selectNodeContents(node)
            for (const rect of range.getClientRects()) {
              const r = visible(rect, node.parentElement)
              if (r) texts.push({ node: n, text: node.textContent.trim().slice(0, 40), ...r })
            }
          }
          const found = []
          for (let i = 0; i < texts.length; i++) for (let j = i + 1; j < texts.length; j++) {
            const a = texts[i], b = texts[j]
            if (a.node === b.node) continue
            const x = Math.min(a.right, b.right) - Math.max(a.left, b.left)
            const y = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top)
            if (x > 1 && y > 1) found.push(`${a.text} | ${b.text}`)
          }
          return found
        })
      })
      expect(overlaps, `${story} ${theme}: no two texts overlap`).toEqual([])
    }
    await expect(page.locator(target)).toHaveScreenshot(theme === "dark" ? `story-${story}.png` : `story-${story}-light.png`)
  })
}
