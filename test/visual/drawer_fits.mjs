// The phone check of a milestone drawer of the Progress page (conductor#485, scenario 4): it opens one saved page of
// out/stories/ in the pinned browser at 390 px, opens the drawer that its selector names, and prints, as one line of
// JSON, the width that the page scrolls to, the box of the drawer, the box of each Card of the graph that the browser
// shows, and each element of the drawer that scrolls inside it. test/features/conductor_485_test.exs saves the page and
// runs it: `node drawer_fits.mjs <file> <selector>`.
import { launch, newPage, pinned, serve } from "./serve.mjs"

pinned()
const [file, selector] = process.argv.slice(2)
const width = 390
const server = await serve()
const browser = await launch()

try {
  const page = await newPage(browser, server.origin, width)
  await page.goto(`${server.origin}/stories/${file}`)
  await page.evaluate(() => document.fonts.ready)

  const result = await page.evaluate((selector) => {
    const drawer = document.querySelector(selector)
    drawer.open = true
    const box = (el) => {
      const r = el.getBoundingClientRect()
      return { left: r.left, right: r.right, top: r.top, width: r.width, height: r.height }
    }
    const shown = (el) => el.getBoundingClientRect().width > 0
    const cards = [...drawer.querySelectorAll("[data-graph-node]")].filter(shown).map(box)
    // An element scrolls inside the drawer when its content is wider or taller than its box and it may scroll.
    const scrollers = [...drawer.querySelectorAll("*")]
      .filter((el) => {
        const { overflowX, overflowY } = getComputedStyle(el)
        const scrolls = (v) => v === "auto" || v === "scroll"
        return (scrolls(overflowX) && el.scrollWidth > el.clientWidth) || (scrolls(overflowY) && el.scrollHeight > el.clientHeight)
      })
      .map((el) => el.outerHTML.slice(0, 120))
    return { scrollWidth: document.documentElement.scrollWidth, drawer: box(drawer), cards, scrollers }
  }, selector)

  console.log(JSON.stringify({ width, ...result }))
} finally {
  await browser.close()
  server.close()
}
