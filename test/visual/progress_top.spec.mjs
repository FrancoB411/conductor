// The card on top of the Engineers panel and its tray after a reconnect (conductor#497): a real browser opens the
// Progress page that Conductor serves at START_URL, at 1440 px and 390 px wide. test/features/conductor_497_test.exs
// runs an Engineer on alton-atland-site#30 (milestone 1) and on Dendral-Platform#893 (milestone 2, on top at load),
// starts Conductor on a free port, sets START_URL and runs each test by its name (--grep):
//   "the tray names the card on top"      a press, a reconnect of the socket, then a reload keep #30 and its tray
//   "the server picks the card on top"    a press of #30 while the socket is down moves #30 in the browser at once,
//                                         and the reconnect shows #893, which the page puts on top, with its tray: no
//                                         mark of the press outlives the render of the page (the bug of 10:09 PM)
// In each, exactly one card has `data-top`, and the tray names the milestone of that card.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_497_test.exs`.
import { test, expect } from "@playwright/test"

const base = process.env.START_URL
const pressed = { top: ["lanes-stack-alton-atland-site-30"], tray: "Milestone 1: Alton Atland Films: first submission fees ›" }
const other = { top: ["lanes-stack-dendral-platform-893"], tray: "Milestone 2: See all commands in dendral CLI ›" }

test.beforeAll(() => expect(base, "START_URL names the start page that Conductor serves").toBeTruthy())

const main = (page) => page.locator("[data-phx-main]")

// Opens the page and waits until LiveView connected it and its first load ended: the page shows a skeleton until then
// (conductor#603).
async function open(page, path) {
  await page.goto(new URL(path, base).href)
  await expect(main(page)).toHaveClass(/phx-connected/)
  await expect(page.locator("#progress-motion[data-loaded]")).toHaveCount(1)
}

// The id of each card with `data-top`, and the text of the tray's link.
function shown(page) {
  return page.evaluate(() => ({
    top: [...document.querySelectorAll("#lanes-stack > article[data-top]")].map((card) => card.id),
    tray: document.querySelector("[data-tray] a[data-milestone-link]")?.textContent.replace(/\s+/g, " ").trim(),
  }))
}

// Presses the strip of alton-atland-site#30: the page patches its URL.
async function press(page) {
  await page.locator("#lanes-stack-alton-atland-site-30 > button").click()
  await page.waitForURL(/[?&]top=alton-atland-site%2330/)
  await expect.poll(() => shown(page)).toEqual(pressed)
}

// Closes the page's socket, runs `between` while it is closed, and connects it again, as a deploy of Conductor does.
async function reconnect(page, between = async () => {}) {
  await page.evaluate(() => window.liveSocket.disconnect())
  await expect(main(page)).not.toHaveClass(/phx-connected/)
  await between()
  await page.evaluate(() => window.liveSocket.connect())
  await expect(main(page)).toHaveClass(/phx-connected/)
}

test("the tray names the card on top", async ({ page }) => {
  await open(page, "/progress")
  expect(await shown(page)).toEqual(other)

  await press(page)

  await reconnect(page)
  await expect.poll(() => shown(page), { message: "after a reconnect" }).toEqual(pressed)

  await page.reload()
  await expect(main(page)).toHaveClass(/phx-connected/)
  await expect.poll(() => shown(page), { message: "after a reload" }).toEqual(pressed)
})

// The page never hears of a press while its socket is down, so it rejoins with Dendral-Platform#893 on top: the browser
// shows that card and its tray, and keeps no mark from its own move of #30.
test("the server picks the card on top", async ({ page }) => {
  await open(page, "/progress")

  await reconnect(page, async () => {
    await page.locator("#lanes-stack-alton-atland-site-30 > button").click()
    expect((await shown(page)).top, "the browser moves the card at once").toEqual(pressed.top)
  })

  await expect.poll(() => shown(page), { message: "after the reconnect" }).toEqual(other)
})
