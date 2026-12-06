// Takes the pictures of the screen designs (designs/README.md, conductor#248): each screen of the README's table, in
// each of its data states, at 1440 px and 390 px wide, in the dark theme; and the short state (or the first) in the light
// theme.
// The pictures go to test/visual/out/<screen>-<state>-<theme>-<width>.png, for the Owner's side doc.
// When test/visual/stories.exs has saved the story states of the Storybook in out/stories/, it takes each story state
// too, at the same widths, dark, and its first state light: out/story-<part>-<state>-<theme>-<width>.png, to compare
// with the part on its screen.
//
// Run from the repo root: `mix tailwind designs && mix tailwind conductor && MIX_ENV=test mix run
// test/visual/stories.exs && (cd test/visual && npm ci && node shoot.mjs)`.
// The pictures use reduced motion and wait for the fonts (serve.mjs).
import { mkdir, readFile } from "node:fs/promises"
import { join } from "node:path"
import { launch, newPage, openDesign, out, screens, serve, stories, widths } from "./serve.mjs"

const { origin, close } = await serve()
await mkdir(out, { recursive: true })
const browser = await launch()
const shots = []
for (const { file, states } of await screens()) {
  const lit = states.includes("short") ? "short" : states[0]
  for (const state of states) {
    for (const theme of state === lit ? ["dark", "light"] : ["dark"]) {
      for (const width of widths) {
        const page = await newPage(browser, origin, width)
        await openDesign(page, origin, file, state, theme)
        const name = `${file.replace(".html", "")}-${state}-${theme}-${width}.png`
        await page.screenshot({ path: join(out, name), fullPage: true })
        shots.push(name)
        await page.close()
      }
    }
  }
}

// The story states, when stories.exs saved them.
const index = await readFile(join(stories, "index.json"), "utf8").then((text) => JSON.parse(text).states, () => [])
const first = new Set()
for (const { story, state, file } of index) {
  const themes = first.has(story) ? ["dark"] : ["dark", "light"]
  first.add(story)
  for (const theme of themes) {
    for (const width of widths) {
      const page = await newPage(browser, origin, width)
      await page.goto(`${origin}/stories/${file}`)
      await page.evaluate((theme) => { document.documentElement.dataset.theme = theme }, theme)
      await page.evaluate(() => document.fonts.ready)
      const name = `story-${story}-${state}-${theme}-${width}.png`
      await page.screenshot({ path: join(out, name), fullPage: true })
      shots.push(name)
      await page.close()
    }
  }
}

await browser.close()
close()
console.log(`${shots.length} pictures in ${out}`)
