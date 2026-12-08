// What shoot.mjs and open_designs.mjs share (designs/README.md, conductor#248): the rows of the README's table of
// screens, a small server of the designs, and a browser page that reaches only that server.
// The server serves the designs, with /fonts and /images from priv/static as Conductor serves them, /js from
// assets/js (the landing page's scripts), and the story states that stories.exs saved; every other request is refused.
import { chromium } from "playwright"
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

// CHROMIUM=<path> uses that browser, as on a host without the libraries of Playwright's own (NixOS).
export const launch = () => chromium.launch({ executablePath: process.env.CHROMIUM || undefined })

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
