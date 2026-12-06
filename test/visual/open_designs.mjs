// The end-to-end check of the screen designs (conductor#248, scenario 1): a real browser opens each screen of
// designs/README.md's table, the pages that the Owner's side doc shows, in each of its data states, at 1440 px and
// 390 px wide, and reports what it shows. test/features/conductor_248_test.exs runs it and asserts on the report.
//
// It prints one JSON array, one object for each screen, state and width:
//   { file, state, width, shown, overflow, height, text, marks, errors }
// shown: the data states the page shows; overflow: true when the page is wider than the window; height: the page's
// height; text: the number of characters the shown state holds; marks: the wing marks the page shows; errors: each
// script error, console error and failed request of the page.
//
// Run from the repo root, after `mix tailwind designs`: `node test/visual/open_designs.mjs`.
import { launch, newPage, openDesign, screens, serve, widths } from "./serve.mjs"

const { origin, close } = await serve()
const browser = await launch()
const report = []
for (const { file, states } of await screens()) {
  for (const state of states) {
    for (const width of widths) {
      const page = await newPage(browser, origin, width)
      const errors = []
      page.on("pageerror", (error) => errors.push(`script: ${error.message}`))
      page.on("console", (message) => message.type() === "error" && errors.push(`console: ${message.text()}`))
      page.on("response", (response) => response.status() >= 400 && errors.push(`${response.status()}: ${response.url()}`))
      await openDesign(page, origin, file, state, "dark")
      const seen = await page.evaluate(() => {
        const visible = (el) => el.getClientRects().length > 0 && getComputedStyle(el).visibility !== "hidden"
        const shown = [...document.querySelectorAll("[data-state]")].filter(visible)
        return {
          shown: shown.map((el) => el.dataset.state),
          overflow: document.documentElement.scrollWidth > window.innerWidth,
          height: document.documentElement.scrollHeight,
          text: shown.map((el) => el.innerText.trim()).join("").length,
          marks: [...document.querySelectorAll('svg[viewBox="0 0 36 32"]')].filter(visible).length,
        }
      })
      report.push({ file, state, width, ...seen, errors })
      await page.close()
    }
  }
}

await browser.close()
close()
console.log(JSON.stringify(report))
