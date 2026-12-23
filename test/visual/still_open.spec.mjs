// The line of a finished milestone that a repo still holds open (conductor#715), on the Progress page that Conductor
// serves at START_URL. The head of a drawer takes each press (assets/js/progress_motion.js), so the test proves that a
// press on a repo of the line opens its milestone, STILL_OPEN_URL, and not the drawer. The page does not scroll
// sideways. It takes no picture: stories.spec.mjs compares the picture of the row.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_715_test.exs`.
import { test, expect } from "@playwright/test"

test("a press on a repo opens its milestone", async ({ page }) => {
  const milestone = process.env.STILL_OPEN_URL
  // The Git host answers with a page of its own, so the test needs no network.
  await page.route(milestone, (route) => route.fulfill({ contentType: "text/html", body: "<h1>The milestone</h1>" }))
  await page.goto(new URL("/progress", process.env.START_URL).href)

  const line = page.locator("#milestones [data-still-open]")
  await expect(line).toBeVisible()
  await expect(line.locator("a")).toHaveCount(4)
  const { scroll, client } = await page.evaluate(() => {
    const { scrollWidth, clientWidth } = document.documentElement
    return { scroll: scrollWidth, client: clientWidth }
  })
  expect(scroll, "the page does not scroll sideways").toBeLessThanOrEqual(client)

  // A press on the words of the line opens the drawer, as a press on any other part of its head does.
  const drawer = page.locator("#milestones details", { has: page.locator("[data-still-open]") })
  await line.click({ position: { x: 2, y: 2 } })
  await expect(drawer).toHaveAttribute("open", "")

  await line.locator("a", { hasText: "guides" }).click()
  await expect(page).toHaveURL(milestone)
})
