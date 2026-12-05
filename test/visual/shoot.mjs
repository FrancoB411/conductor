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
// The pictures use reduced motion, so the landing hero's motion stops on its still picture, and wait for the fonts. A small server serves the designs, with /fonts and /images
// from priv/static as Conductor serves them; every other request is refused.
import { chromium } from "playwright"
import { createServer } from "node:http"
import { readFile, mkdir } from "node:fs/promises"
import { extname, join, normalize } from "node:path"
import { fileURLToPath } from "node:url"

const here = fileURLToPath(new URL(".", import.meta.url))
const designs = join(here, "designs")
const statics = join(here, "../../priv/static")
const out = join(here, "out")
const stories = join(out, "stories")
const widths = [1440, 390]
const types = { ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".woff2": "font/woff2", ".webp": "image/webp", ".svg": "image/svg+xml" }

// The rows of the table of designs/README.md: | Screen | Design | States | Card | Approved |
const readme = await readFile(join(designs, "README.md"), "utf8")
const screens = readme
  .split("\n")
  .filter((line) => /^\| [^|]+ \| `[\w-]+\.html` \|/.test(line))
  .map((line) => line.split("|").map((cell) => cell.trim()))
  .map(([, , file, states]) => ({ file: file.replaceAll("`", ""), states: states.split(",").map((s) => s.trim()) }))

const server = createServer(async (req, res) => {
  const path = normalize(decodeURIComponent(new URL(req.url, "http://x").pathname))
  // The story pages load the stylesheets that stories.exs saved next to them, at the paths the Storybook serves.
  const file = /^\/(fonts|images)\//.test(path)
    ? join(statics, path)
    : /^\/(assets|storybook|stories)\//.test(path)
      ? join(stories, path.replace(/^\/stories\//, "/"))
      : join(designs, path)
  try {
    const body = await readFile(file)
    res.writeHead(200, { "content-type": types[extname(file)] ?? "application/octet-stream" }).end(body)
  } catch {
    res.writeHead(404).end()
  }
})
await new Promise((ok) => server.listen(0, "127.0.0.1", ok))
const origin = `http://127.0.0.1:${server.address().port}`

await mkdir(out, { recursive: true })
// CHROMIUM=<path> uses that browser, as on a host without the libraries of Playwright's own (NixOS).
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM || undefined })
const shots = []
for (const { file, states } of screens) {
  const lit = states.includes("short") ? "short" : states[0]
  for (const state of states) {
    for (const theme of state === lit ? ["dark", "light"] : ["dark"]) {
      for (const width of widths) {
        const page = await browser.newPage({ viewport: { width, height: 900 }, reducedMotion: "reduce" })
        await page.route("**/*", (route) => (route.request().url().startsWith(origin) ? route.continue() : route.abort()))
        await page.goto(`${origin}/${file}?state=${state}&theme=${theme}&shot`)
        await page.evaluate(() => document.fonts.ready)
        // The landing page shows only its wing mark until it is ready (landing-ready.js); the shot waits for the page.
        await page.waitForFunction(() => !document.documentElement.hasAttribute("data-loading"))
        const name = `${file.replace(".html", "")}-${state}-${theme}-${width}.png`
        await page.screenshot({ path: join(out, name), fullPage: true })
        shots.push(name)
        await page.close()
      }
    }
  }
}

// The story states, when stories.exs saved them.
const index = await readFile(join(stories, "index.json"), "utf8").then(JSON.parse, () => [])
const first = new Set()
for (const { story, state, file } of index) {
  const themes = first.has(story) ? ["dark"] : ["dark", "light"]
  first.add(story)
  for (const theme of themes) {
    for (const width of widths) {
      const page = await browser.newPage({ viewport: { width, height: 900 }, reducedMotion: "reduce" })
      await page.route("**/*", (route) => (route.request().url().startsWith(origin) ? route.continue() : route.abort()))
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
server.close()
console.log(`${shots.length} pictures in ${out}`)
