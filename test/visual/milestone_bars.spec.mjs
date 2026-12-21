// The milestone row of two lines (conductor#662), as the Owner approved it in the mockup of 2026-12-21
// (designs/progress-motion.html; https://claude.ai/artifact/7RtPgk8wVzBpsAbxguuUDm). It opens the saved story page of
// the Milestones panel at 1440 px and 390 px and measures each drawer head of two of its states: the Milestones panel
// of the open milestones, and the Shipped panel, whose rows show a close date. In each row:
// - line 1 holds the name on the left, and the count on the right edge, with the close date beside it on a Shipped row;
// - line 2 holds the bar, under line 1, from the start of the name to the right edge, 6 px thick.
// Every bar of a panel starts and ends at the same x, whatever the width of its count. It takes no picture:
// stories.spec.mjs compares the picture of each state with its baseline.
//
// Run from the repo root: `mix test --only e2e` (test/features/conductor_662_test.exs saves the pages and runs this
// file), or by hand after `MIX_ENV=test mix run test/visual/stories.exs`: `(cd test/visual && npx playwright test
// milestone_bars.spec.mjs)`.
import { test, expect } from "@playwright/test"
import { pinned, serve } from "./serve.mjs"

let server

test.beforeAll(pinned)
test.beforeAll(async () => { server = await serve() })
test.afterAll(() => server.close())

// The two states of the story page, by the element id that the Storybook gives the box of each state, and the fewest
// rows each holds.
const panels = [
  { name: "Milestones panel", id: "few-component", rows: 3, closedOn: false },
  { name: "Shipped panel", id: "shipped-component", rows: 2, closedOn: true },
]

// The boxes of each part of each drawer head of the panel; the head's box is its content box, inside its padding.
const measure = (page, id) =>
  page.locator(`#${id}`).evaluate((panel) =>
    [...panel.querySelectorAll("details > summary")].map((head) => {
      const box = (el) => {
        if (!el) return null
        const r = el.getBoundingClientRect()
        return { left: r.left, right: r.right, top: r.top, bottom: r.bottom, height: r.height }
      }
      const style = getComputedStyle(head)
      const h = head.getBoundingClientRect()
      return {
        head: { left: h.left + parseFloat(style.paddingLeft), right: h.right - parseFloat(style.paddingRight) },
        count: { ...box(head.querySelector("[data-count]")), text: head.querySelector("[data-count]").textContent.trim() },
        name: box(head.querySelector("[data-name]")),
        closedOn: box(head.querySelector("[data-closed-on]")),
        bar: box(head.querySelector("[data-milestone-bar]")),
      }
    }),
  )

// Two lengths are the same x when they differ by less than a pixel.
const same = (a, b) => Math.abs(a - b) < 1

for (const { name, id, rows: fewest, closedOn } of panels) {
  test(`${name}: each row shows the name and count on line 1 and its bar at full width on line 2`, async ({ page }) => {
    await page.route("**/*", (route) => (route.request().url().startsWith(server.origin) ? route.continue() : route.abort()))
    await page.goto(`${server.origin}/stories/milestones_panel.html`)
    await page.evaluate(() => document.fonts.ready)
    const rows = await measure(page, id)

    expect(rows.length, `${name}: rows`).toBeGreaterThanOrEqual(fewest)
    // The counts differ in width, as "6/7" and "12/15" do, so a bar placed after the count would move.
    expect(new Set(rows.map((r) => r.count.right - r.count.left)).size, `${name}: counts of different widths`).toBeGreaterThan(1)

    for (const { head, count, name: title, closedOn: date, bar } of rows) {
      const row = `${name}, row ${count.text}`
      // Line 1: the name on the left, the count on the right edge.
      expect(same(count.right, head.right), `${row}: the count ends at the right edge`).toBe(true)
      expect(title.right <= count.left, `${row}: the name stands left of the count`).toBe(true)
      // Line 2: the bar under line 1, from the start of the name to the right edge, 6 px thick.
      expect(bar.top >= Math.max(title.bottom, count.bottom), `${row}: the bar is under the name and the count`).toBe(true)
      expect(same(bar.left, title.left), `${row}: the bar starts under the name`).toBe(true)
      expect(same(bar.right, head.right), `${row}: the bar ends at the right edge`).toBe(true)
      expect(bar.height, `${row}: the bar is 6 px thick`).toBe(6)
      // A Shipped row shows its close date on line 1, beside the count.
      if (closedOn) {
        expect(date, `${row}: the close date`).not.toBeNull()
        expect(date.right <= count.left && date.left >= title.right, `${row}: the date stands between the name and the count`).toBe(true)
        expect(date.bottom <= bar.top, `${row}: the date is on line 1`).toBe(true)
      } else {
        expect(date, `${row}: no close date`).toBeNull()
      }
    }

    // Every bar of the panel starts and ends at the same x.
    const [first] = rows
    for (const { bar, count } of rows) {
      expect(same(bar.left, first.bar.left), `${name}, row ${count.text}: the bar starts at the x of the first bar`).toBe(true)
      expect(same(bar.right, first.bar.right), `${name}, row ${count.text}: the bar ends at the x of the first bar`).toBe(true)
    }
  })
}
