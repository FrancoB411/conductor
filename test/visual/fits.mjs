// The phone check of the tray of the Progress page (conductor#427, scenario 1): it opens one saved page of
// out/stories/ in the pinned browser at 390 px and prints, as one line of JSON, the width that the page scrolls to,
// the box of the dependency tray, and the box of each line of the tray that the browser draws. A line is a thin bar
// (a span in the gap) or the stroke of the arrow down between the sides on a phone; the heads of the arrows are not
// lines. test/features/conductor_427_test.exs saves the page and runs it: `node fits.mjs <file>`.
import { launch, newPage, pinned, serve } from "./serve.mjs"

pinned()
const [file] = process.argv.slice(2)
const width = 390
const server = await serve()
const browser = await launch()

try {
  const page = await newPage(browser, server.origin, width)
  await page.goto(`${server.origin}/stories/${file}`)
  await page.evaluate(() => document.fonts.ready)

  const result = await page.evaluate(() => {
    const box = (el) => {
      const r = el.getBoundingClientRect()
      return { left: r.left, right: r.right, width: r.width, height: r.height }
    }
    const tray = document.querySelector("[data-tray]")
    // A line shows when it and its picture take space: a stroke straight down has a box of no width.
    const shown = (el) => {
      const r = el.getBoundingClientRect()
      const frame = el.closest("svg") ?? el
      return (r.width > 0 || r.height > 0) && getComputedStyle(frame).display !== "none"
    }
    const lines = tray
      ? [...tray.querySelectorAll("span.bg-muted, path.stroke-muted")].filter(shown).map(box)
      : []
    return { scrollWidth: document.documentElement.scrollWidth, tray: tray && box(tray), lines }
  })

  console.log(JSON.stringify({ width, ...result }))
} finally {
  await browser.close()
  server.close()
}
