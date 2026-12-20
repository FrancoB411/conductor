// What shoot.mjs and open_designs.mjs share (designs/README.md, conductor#248): the rows of the README's table of
// screens, a small server of the designs, and a browser page that reaches only that server.
// The server serves the designs, with /fonts and /images from priv/static as Conductor serves them, /js from
// assets/js (the landing page's scripts), and the story states that stories.exs saved; every other request is refused.
import { chromium } from "playwright"
import { launchOptions } from "./playwright.config.mjs"
import { createServer } from "node:http"
import { readFile } from "node:fs/promises"
import { extname, join, normalize } from "node:path"
import { fileURLToPath } from "node:url"

const here = fileURLToPath(new URL(".", import.meta.url))
export const designs = join(here, "designs")
export const out = join(here, "out")
export const stories = join(out, "stories")
export const widths = [1440, 390]
const statics = join(here, "../../priv/static")
// The landing page's scripts: the design loads the same modules that app.js bundles (conductor#46).
const scripts = join(here, "../../assets/js")
const types = { ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".woff2": "font/woff2", ".webp": "image/webp", ".svg": "image/svg+xml" }

// The rows of the table of designs/README.md: | Screen | Design | States | Card | Approved |
export async function screens() {
  const readme = await readFile(join(designs, "README.md"), "utf8")
  return readme
    .split("\n")
    .filter((line) => /^\| [^|]+ \| `[\w-]+\.html` \|/.test(line))
    .map((line) => line.split("|").map((cell) => cell.trim()))
    .map(([, , file, states]) => ({ file: file.replaceAll("`", ""), states: states.split(",").map((s) => s.trim()) }))
}

// Starts the server on a free port of 127.0.0.1: { origin, close }.
export async function serve() {
  const server = createServer(async (req, res) => {
    const path = normalize(decodeURIComponent(new URL(req.url, "http://x").pathname))
    // The story pages load the stylesheets that stories.exs saved next to them, at the paths the Storybook serves.
    const file = /^\/(fonts|images)\//.test(path)
      ? join(statics, path)
      : /^\/js\//.test(path)
        ? join(scripts, path.replace(/^\/js\//, "/"))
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
  return { origin: `http://127.0.0.1:${server.address().port}`, close: () => server.close() }
}

// The browser of the config, with its launch options (conductor#406).
export const launch = () => chromium.launch(launchOptions)

// A page of `width` with reduced motion, so the landing hero stops on its still picture; it reaches only `origin`.
export async function newPage(browser, origin, width) {
  const page = await browser.newPage({ viewport: { width, height: 900 }, reducedMotion: "reduce" })
  await page.route("**/*", (route) => (route.request().url().startsWith(origin) ? route.continue() : route.abort()))
  return page
}

// Opens a design in one state and theme, and waits for its fonts and for the landing page's first paint
// (assets/js/landing/ready.js shows only the wing mark until the page is ready).
export async function openDesign(page, origin, file, state, theme) {
  await page.goto(`${origin}/${file}?state=${state}&theme=${theme}&shot`)
  await page.evaluate(() => document.fonts.ready)
  await page.waitForFunction(() => !document.documentElement.hasAttribute("data-loading"))
}

// The rule of the visual test (conductor#406): no pixel may change between a baseline and its run, so each picture comes
// from the Chromium and the fonts that flake.nix pins. A spec that takes pictures calls this first, so a run outside
// `nix develop` fails with this message, not with a picture that differs from each baseline.
export function pinned() {
  const nix = (name) => (process.env[name] ?? "").startsWith("/nix/store/")
  if (!nix("PLAYWRIGHT_BROWSERS_PATH") || !nix("FONTCONFIG_FILE"))
    throw new Error("The visual test runs in the browser and the fonts of flake.nix only: run it in `nix develop`.")
}

// A still picture of a page with the Performance charts (conductor#582) draws their moving parts with no layer of their
// own. assets/css/progress_motion.css gives each one a layer for the life of the page. So a press during the draw-in
// lays out nothing. A picture has no motion, and under load Chromium draws the text of such a layer a few pixels
// differently in some runs. Its rule comes after the app's, so it wins.
export const stillLayers = ".progress-draw, .progress-draw-hold, .progress-fade, .progress-pop { will-change: auto }"

// The rule of the fonts (assets/css/app.css): a page loads no font from outside the app, and draws its text in the
// Inter that the app bundles. It records each font that `page` loads; `assertFontsFromApp` then checks them.
export function watchFonts(page) {
  const fonts = []
  page.on("request", (request) => request.resourceType() === "font" && fonts.push(request.url()))
  return fonts
}

export async function assertFontsFromApp(page, fonts, expect) {
  const origin = new URL(page.url()).origin
  await page.evaluate(() => document.fonts.ready)
  expect(fonts.length, `${page.url()} loads Inter`).toBeGreaterThan(0)
  for (const font of fonts) expect(font.startsWith(`${origin}/`), `${font} comes from the app`).toBe(true)
  const drawn = await page.evaluate(() => ({ family: getComputedStyle(document.body).fontFamily, inter: document.fonts.check("1em Inter") }))
  expect(drawn.family, `${page.url()} draws its text in Inter`).toMatch(/^Inter,/)
  expect(drawn.inter, `${page.url()} has Inter loaded`).toBe(true)
}
