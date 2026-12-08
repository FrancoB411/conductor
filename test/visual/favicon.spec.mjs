// The favicon of each page in light mode (conductor#370, scenario 2): a real browser opens each page that Conductor
// serves at CONDUCTOR_URL, with colorScheme light (the project favicon-light), and draws the SVG icon that the page
// links, as the browser tab draws it. test/features/conductor_370_test.exs starts Conductor and runs this test by name.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_370_test.exs`.
import { test, expect } from "@playwright/test"

const root = process.env.CONDUCTOR_URL
const pages = ["/", "/progress", "/controls", "/landing"]

// The colors of priv/static/icon.svg: its light box and wing, and its dark ones, which the light mode must not show.
const light = { box: "243,245,247", wing: "63,155,46" }
const dark = ["34,39,49", "167,231,145"]

test.beforeAll(() => expect(root, "CONDUCTOR_URL names the root that Conductor serves").toBeTruthy())

test("each page shows the light icon", async ({ page }) => {
  for (const path of pages) {
    await page.goto(root + path)
    expect(await page.evaluate(() => matchMedia("(prefers-color-scheme: light)").matches)).toBe(true)
    const href = await page.locator('link[rel=icon][type="image/svg+xml"]').getAttribute("href")
    expect(href, `${path} links an SVG icon`).toBeTruthy()

    // The colors of the icon, drawn at 10 times its size with no smoothing: each color with its count of pixels, and
    // the color of a point of the box above the wing.
    const drawn = await page.evaluate(async (href) => {
      const image = new Image()
      image.src = href
      await image.decode()
      const canvas = Object.assign(document.createElement("canvas"), { width: 370, height: 320 })
      const context = canvas.getContext("2d")
      context.imageSmoothingEnabled = false
      context.drawImage(image, 0, 0, 370, 320)
      const { data } = context.getImageData(0, 0, 370, 320)
      const colors = {}
      for (let i = 0; i < data.length; i += 4) {
        if (data[i + 3] < 255) continue
        const color = `${data[i]},${data[i + 1]},${data[i + 2]}`
        colors[color] = (colors[color] ?? 0) + 1
      }
      return { colors, box: Array.from(context.getImageData(50, 50, 1, 1).data.slice(0, 3)).join(",") }
    }, href)

    expect(drawn.box, `${path}: the box of the icon`).toBe(light.box)
    expect(drawn.colors[light.wing] ?? 0, `${path}: the wing of the icon`).toBeGreaterThan(1000)
    for (const color of dark) expect(drawn.colors[color] ?? 0, `${path}: no dark color ${color}`).toBe(0)
  }
})
