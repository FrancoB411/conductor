// The side menu of the app pages (conductor#383): a real browser opens the pages that Conductor serves at START_URL,
// at 1440 px and 390 px wide, with motion allowed. test/features/conductor_383_test.exs starts Conductor on a free port,
// sets START_URL and runs each test by its name (--grep) in the projects of its width:
//   "the side menu slides out on a wide screen and the page uses the full width"  1440  scenario 1, Then
//   "the icon shows the menu as closed"                                            1440  scenario 1, And
//   "the side menu slides in again on a wide screen"                               1440  scenario 2
//   "the side menu slides in and out on a phone"                                   390   scenario 3
//   "each page shows the side-panel icon"                                          both  scenario 4
//   "the side menu moves only transform and opacity within 250 ms"                 both  scenario 4
//   "the side menu stays still under reduced motion"                               both  scenario 4
//   "the slide has no long task and no layout"                                     both  scenario 4
// Each test of a scenario runs on Progress and on Controls.
//
// Run from the repo root: `mix test --only e2e test/features/conductor_383_test.exs`.
import { test, expect } from "@playwright/test"

const base = process.env.START_URL
const appPages = ["/progress", "/controls"]
// The width of the side menu, w-52: 13rem of 16 px.
const menuWidth = 208

test.beforeAll(() => expect(base, "START_URL names the start page that Conductor serves").toBeTruthy())

// Before the page's own scripts run, the page counts each transition of the side menu that starts.
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    window.menuRuns = []
    document.addEventListener(
      "transitionrun",
      (event) => event.target.id === "side-menu" && window.menuRuns.push(event.propertyName),
      true,
    )
  })
})

// Opens a page and waits until LiveView connected it, so the icon's hook runs.
async function open(page, path) {
  await page.goto(new URL(path, base).href)
  await page.locator("[data-phx-main].phx-connected").waitFor()
  return { menu: page.locator("#side-menu"), icon: page.locator("#nav-toggle") }
}

// Presses the icon and records, in each frame from the press until 600 ms later, the left edge of the side menu and of
// the main column: [[menuLeft, mainLeft], ...].
async function press(page) {
  await page.evaluate(() => {
    window.frames383 = []
    const menu = document.getElementById("side-menu")
    const main = document.getElementById("main")
    const end = performance.now() + 600
    const tick = () => {
      window.frames383.push([menu, main].map((el) => Math.round(el.getBoundingClientRect().left)))
      if (performance.now() < end) requestAnimationFrame(tick)
    }
    requestAnimationFrame(tick)
  })
  await page.locator("#nav-toggle").click()
  await page.waitForTimeout(700)
  return page.evaluate(() => window.frames383)
}

// A slide: the menu moves from `from` to `to` in one direction, through at least one place between them, so it never
// jumps.
function expectSlide(frames, from, to) {
  const lefts = frames.map(([menu]) => menu)
  expect(lefts[0], `the menu starts at ${from}: ${lefts}`).toBe(from)
  expect(lefts.at(-1), `the menu ends at ${to}: ${lefts}`).toBe(to)
  const direction = Math.sign(to - from)
  lefts.slice(1).forEach((left, i) => expect(Math.sign(left - lefts[i]), `one direction: ${lefts}`).not.toBe(-direction))
  expect(lefts.some((left) => left !== from && left !== to), `a place between: ${lefts}`).toBe(true)
}

async function expectOpen(menu, icon) {
  await expect(menu).toBeVisible()
  await expect(icon).toHaveAttribute("aria-expanded", "true")
  await expect(icon).toHaveAttribute("aria-label", "Close the menu")
  await expect(icon.locator("#nav-icon-open")).toBeVisible()
  await expect(icon.locator("#nav-icon-closed")).toBeHidden()
}

async function expectClosed(menu, icon) {
  await expect(menu).toBeHidden()
  expect(await menu.evaluate((el) => el.getBoundingClientRect().right)).toBeLessThanOrEqual(0)
  await expect(icon).toHaveAttribute("aria-expanded", "false")
  await expect(icon).toHaveAttribute("aria-label", "Open the menu")
  await expect(icon.locator("#nav-icon-closed")).toBeVisible()
  await expect(icon.locator("#nav-icon-open")).toBeHidden()
}

test("the side menu slides out on a wide screen and the page uses the full width", async ({ page }) => {
  for (const path of appPages) {
    const { menu } = await open(page, path)
    expect(await page.locator("#main").evaluate((el) => el.getBoundingClientRect().left), path).toBe(menuWidth)

    const frames = await press(page)
    expectSlide(frames, 0, -menuWidth)
    await expect(menu).toBeHidden()

    // The main column takes the full width, and changes its width once, not in each frame.
    const mains = frames.map(([, main]) => main)
    expect(mains.at(-1), path).toBe(0)
    expect(new Set(mains).size, `${path}: ${mains}`).toBeLessThanOrEqual(2)
    const width = await page.evaluate(() => [document.getElementById("main").clientWidth, document.documentElement.clientWidth])
    expect(width[0], path).toBe(width[1])
  }
})

test("the icon shows the menu as closed", async ({ page }) => {
  for (const path of appPages) {
    const { menu, icon } = await open(page, path)
    await expectOpen(menu, icon)
    await icon.click()
    await expectClosed(menu, icon)
  }
})

test("the side menu slides in again on a wide screen", async ({ page }) => {
  for (const path of appPages) {
    const { menu, icon } = await open(page, path)
    await icon.click()
    await expect(menu).toBeHidden()

    expectSlide(await press(page), -menuWidth, 0)
    await expectOpen(menu, icon)
  }
})

test("the side menu slides in and out on a phone", async ({ page }) => {
  for (const path of appPages) {
    const { menu, icon } = await open(page, path)
    await expectClosed(menu, icon)

    expectSlide(await press(page), -menuWidth, 0)
    await expectOpen(menu, icon)

    expectSlide(await press(page), 0, -menuWidth)
    await expectClosed(menu, icon)
  }
})

test("each page shows the side-panel icon", async ({ page }) => {
  for (const path of ["/", ...appPages]) {
    const { icon } = await open(page, path)
    await expect(icon, path).toBeVisible()
    await expect(icon, path).toHaveAttribute("aria-controls", "side-menu")
    // At load nothing of the menu moves: from the first script of the page to one second after LiveView connected.
    await page.waitForTimeout(1000)
    expect(await page.evaluate(() => window.menuRuns), path).toEqual([])
  }
})

test("the side menu moves only transform and opacity within 250 ms", async ({ page }) => {
  // Each press on the start page waits for frames of the 3D hero, which headless Chromium draws on the CPU.
  test.setTimeout(90_000)
  // How the browser animates the menu: each property of its transition with a duration, the longest duration plus
  // delay, the timing function of the slide, and the menu's position, containment and will-change. `visibility`
  // switches at once, with no duration, after the slide-out (its delay), so it hides the closed menu from focus.
  const style = (menu) =>
    menu.evaluate((el) => {
      const css = getComputedStyle(el)
      const seconds = (list) => list.split(",").map((s) => parseFloat(s))
      const properties = css.transitionProperty.split(",").map((s) => s.trim())
      const durations = seconds(css.transitionDuration)
      const delays = seconds(css.transitionDelay)
      const at = (list, i) => list[i % list.length]
      return {
        animated: properties.filter((_, i) => at(durations, i) > 0),
        longest: Math.max(...properties.map((_, i) => at(durations, i) + at(delays, i))),
        easing: css.transitionTimingFunction.match(/^(cubic-bezier\([^)]*\)|[a-z-]+)/)[0],
        position: css.position,
        contain: css.contain,
        willChange: css.willChange,
      }
    })

  // The will-change of the menu one frame after a press, while it slides.
  const willChangeInSlide = (page) =>
    page.evaluate(() => new Promise((resolve) => requestAnimationFrame(() => resolve(getComputedStyle(document.getElementById("side-menu")).willChange))))

  for (const path of ["/", ...appPages]) {
    const { menu, icon } = await open(page, path)
    // Out of the page flow at each width, so the slide moves nothing beside it.
    const atLoad = await style(menu)
    expect(atLoad.position, path).toBe("fixed")
    expect(atLoad.contain, path).toBe("layout paint")
    expect(atLoad.willChange, `${path}: no will-change at rest`).toBe("auto")
    if ((await icon.getAttribute("aria-expanded")) === "false") {
      await icon.click()
      await expect(menu).toBeVisible()
    }

    // Out: ease-in, the keyword or Tailwind's curve of it. In: ease-out, likewise.
    const easings = { out: ["ease-in", "cubic-bezier(0.4, 0, 1, 1)"], in: ["ease-out", "cubic-bezier(0, 0, 0.2, 1)"] }
    for (const direction of ["out", "in"]) {
      await icon.click()
      // The start page draws the 3D hero, which headless Chromium renders on the CPU: one of its frames can outlast the
      // slide, so no frame shows the slide. Progress and Controls show it.
      if (path !== "/") expect(await willChangeInSlide(page), `${path} ${direction}: will-change while it slides`).toBe("transform")
      const { animated, longest, easing: actual } = await style(menu)
      expect(animated.length, `${path} ${direction}: the menu slides`).toBeGreaterThan(0)
      for (const property of animated) expect(["transform", "opacity"], `${path} ${direction}`).toContain(property)
      expect(longest, `${path} ${direction}`).toBeLessThanOrEqual(0.25)
      expect(easings[direction], `${path} slides ${direction}`).toContain(actual)
      await expect.poll(() => style(menu).then((s) => s.willChange), `${path} ${direction}: will-change cleared after the slide`).toBe("auto")
    }
  }
})

test("the slide has no long task and no layout", async ({ page, browser }) => {
  // A Chromium trace of each slide: the renderer's main thread runs no task over 50 ms from the press to the end of
  // the slide, and lays out nothing from the second frame of the slide to its end. The first frame may lay out once:
  // the spacer beside a wide column comes back at the start of an open.
  for (const path of appPages) {
    const { icon } = await open(page, path)
    await page.evaluate(() => {
      const menu = document.getElementById("side-menu")
      menu.addEventListener("transitionrun", (e) => {
        if (e.target !== menu || e.propertyName !== "transform") return
        requestAnimationFrame(() => requestAnimationFrame(() => performance.mark("slide-frame-2")))
      })
      menu.addEventListener("transitionend", (e) => {
        if (e.target === menu && e.propertyName === "transform") performance.mark("slide-end")
      })
    })

    for (const step of ["first press", "second press"]) {
      await page.evaluate(() => performance.clearMarks())
      await browser.startTracing(page, { categories: ["devtools.timeline", "blink.user_timing", "toplevel"] })
      await page.evaluate(() => performance.mark("press"))
      await icon.click()
      await page.waitForFunction(() => performance.getEntriesByName("slide-end").length > 0)
      const events = JSON.parse((await browser.stopTracing()).toString()).traceEvents

      const main = events.find((e) => e.name === "thread_name" && e.args?.name === "CrRendererMain" &&
        events.some((m) => m.pid === e.pid && m.name === "press"))
      const mark = (name) => events.find((e) => e.name === name && e.pid === main.pid)?.ts
      const [press, frame2, end] = ["press", "slide-frame-2", "slide-end"].map(mark)
      expect([press, frame2, end].every(Boolean), `${path} ${step}: the trace holds the marks`).toBe(true)
      const onMain = events.filter((e) => e.pid === main.pid && e.tid === main.tid)

      const longTasks = onMain.filter((e) => e.name === "RunTask" && e.ts >= press && e.ts <= end && e.dur > 50_000)
      expect(longTasks.map((e) => e.dur / 1000), `${path} ${step}: tasks over 50 ms`).toEqual([])
      const layouts = onMain.filter((e) => e.name === "Layout" && e.ts > frame2 && e.ts < end)
      expect(layouts.length, `${path} ${step}: layouts during the slide`).toBe(0)
      expect((end - press) / 1000, `${path} ${step}: the slide ends`).toBeLessThan(500)
    }
  }
})

test("the side menu stays still under reduced motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" })
  const wide = page.viewportSize().width >= 1024

  for (const path of appPages) {
    const { menu } = await open(page, path)
    const [from, to] = wide ? [0, -menuWidth] : [-menuWidth, 0]
    const frames = await press(page)
    // In each frame the menu is at its place before the press or at its end place, never between, and no
    // transition of it starts.
    const lefts = frames.map(([left]) => left)
    expect(lefts.every((left) => left === from || left === to), `${path}: ${lefts}`).toBe(true)
    expect(lefts.at(-1), path).toBe(to)
    expect(await page.evaluate(() => window.menuRuns), path).toEqual([])
    await (wide ? expect(menu).toBeHidden() : expect(menu).toBeVisible())
  }
})
