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
// The menu at load (conductor#698): the browser keeps the menu as the Owner left it on a wide screen.
// test/features/conductor_698_test.exs runs these tests at 1440 px in the same way:
//   "a closed side menu stays closed after a reload"            scenario 1, Then
//   "a closed side menu loads with no slide and no flash"       scenario 1, And
//   "a closed side menu stays closed on another page"           scenario 2
//   "a side menu opened again stays open after a reload"        scenario 3
//   "a phone loads with a closed side menu"                     scenario 4
//   "the side menu loads open when the browser refuses the storage"  scenario 5
//   "an update of the page keeps the side menu as the Owner left it"  Success Criteria
//   "a big card opens its page with the side menu open"         Success Criteria
//   "a press on a phone or on the start page saves no choice"   the Enforced Rule: only a wide app page saves
//
// Run from the repo root: `mix test --only e2e test/features/conductor_383_test.exs test/features/conductor_698_test.exs`.
import { test, expect } from "@playwright/test"
import { slideWork } from "./slide_trace.mjs"

const base = process.env.START_URL
const appPages = ["/progress", "/controls"]
// The width of the side menu, w-52: 13rem of 16 px.
const menuWidth = 208
// A page of the same address that draws nothing: a file of priv/static.
const lightPage = "/robots.txt"

test.beforeAll(() => expect(base, "START_URL names the start page that Conductor serves").toBeTruthy())

// Before the page's own scripts run, the page counts each transition of the side menu that starts, and records the
// will-change of the menu at the start of each slide.
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    window.menuRuns = []
    window.slideWillChange = []
    document.addEventListener(
      "transitionrun",
      (event) => {
        if (event.target.id !== "side-menu") return
        window.menuRuns.push(event.propertyName)
        if (event.propertyName === "transform") window.slideWillChange.push(getComputedStyle(event.target).willChange)
      },
      true,
    )
  })
})

// Opens a page and waits until LiveView connected it, so the icon's hook runs. The start page opens with reduced motion,
// so its 3D hero shows the still picture for good (assets/js/landing/hero-choice.js): Chromium draws the moving hero
// slowly on a CPU (conductor#774). Then the browser allows motion again, so the menu slides. A test that checks the load
// itself asks for the `movingHero`.
async function open(page, path, { movingHero = false } = {}) {
  const stillHero = path === "/" && !movingHero
  if (stillHero) await page.emulateMedia({ reducedMotion: "reduce" })
  await page.goto(new URL(path, base).href)
  await page.locator("[data-phx-main].phx-connected").waitFor()
  if (stillHero) {
    await page.locator(".study-scene[data-still][data-ready]").waitFor()
    await page.emulateMedia({ reducedMotion: "no-preference" })
  }
  return { menu: page.locator("#side-menu"), icon: page.locator("#nav-toggle") }
}

// Opens a page as a browser with no saved choice does (conductor#698): a wide app page then loads with its menu open.
// The choice belongs to the address, so a light page of that address clears it.
async function openFresh(page, path, options) {
  await page.goto(new URL(lightPage, base).href)
  await page.evaluate(() => localStorage.removeItem("phx:side-menu"))
  return open(page, path, options)
}

// Presses the icon and records, in each frame until the menu is at rest, the left edge of the side menu and of the main
// column: [[menuLeft, mainLeft], ...]. The record ends 600 ms after the page gets the press, not after the test asks for
// it: a busy CI runner can press later than that. It also holds three frames after the press, as the hook changes the
// menu's classes in the frame after it, and it goes on while the menu slides.
async function press(page) {
  await page.evaluate(() => {
    window.frames383 = []
    window.atRest383 = false
    let pressedAt = null
    let framesAfter = 0
    document.getElementById("nav-toggle").addEventListener("click", () => (pressedAt = performance.now()), { once: true })
    const menu = document.getElementById("side-menu")
    const main = document.getElementById("main")
    const tick = () => {
      window.frames383.push([menu, main].map((el) => Math.round(el.getBoundingClientRect().left)))
      if (pressedAt !== null) framesAfter += 1
      const waited = framesAfter >= 3 && performance.now() - pressedAt >= 600
      if (waited && menu.getAnimations().length === 0) window.atRest383 = true
      else requestAnimationFrame(tick)
    }
    requestAnimationFrame(tick)
  })
  await page.locator("#nav-toggle").click()
  await page.waitForFunction(() => window.atRest383)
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
    const { menu } = await openFresh(page, path)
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
    const { menu, icon } = await openFresh(page, path)
    await expectOpen(menu, icon)
    await icon.click()
    await expectClosed(menu, icon)
  }
})

test("the side menu slides in again on a wide screen", async ({ page }) => {
  for (const path of appPages) {
    const { menu, icon } = await openFresh(page, path)
    await icon.click()
    await expect(menu).toBeHidden()

    expectSlide(await press(page), -menuWidth, 0)
    await expectOpen(menu, icon)
  }
})

test("the side menu slides in and out on a phone", async ({ page }) => {
  for (const path of appPages) {
    const { menu, icon } = await openFresh(page, path)
    await expectClosed(menu, icon)

    expectSlide(await press(page), -menuWidth, 0)
    await expectOpen(menu, icon)

    expectSlide(await press(page), 0, -menuWidth)
    await expectClosed(menu, icon)
  }
})

test("each page shows the side-panel icon", async ({ page }) => {
  for (const path of ["/", ...appPages]) {
    // The menu could move at load only in a browser that allows motion then.
    const { icon } = await openFresh(page, path, { movingHero: true })
    await expect(icon, path).toBeVisible()
    await expect(icon, path).toHaveAttribute("aria-controls", "side-menu")
    // At load nothing of the menu moves: from the first script of the page to one second after LiveView connected.
    await page.waitForTimeout(1000)
    expect(await page.evaluate(() => window.menuRuns), path).toEqual([])
  }
})

test("the side menu moves only transform and opacity within 250 ms", async ({ page }) => {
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

  for (const path of ["/", ...appPages]) {
    const { menu, icon } = await openFresh(page, path)
    // Out of the page flow at each width, so the slide moves nothing beside it.
    const atLoad = await style(menu)
    expect(atLoad.position, path).toBe("fixed")
    expect(atLoad.contain, path).toBe("layout paint")
    expect(atLoad.willChange, `${path}: no will-change at rest`).toBe("auto")
    if ((await icon.getAttribute("aria-expanded")) === "false") {
      await icon.click()
      await expect(menu).toBeVisible()
      // This slide ends before the first press of the loop, so the record below holds no slide of it.
      await expect.poll(() => style(menu).then((s) => s.willChange), `${path}: the menu is open and at rest`).toBe("auto")
    }

    // Out: ease-in, the keyword or Tailwind's curve of it. In: ease-out, likewise.
    const easings = { out: ["ease-in", "cubic-bezier(0.4, 0, 1, 1)"], in: ["ease-out", "cubic-bezier(0, 0, 0.2, 1)"] }
    for (const direction of ["out", "in"]) {
      await page.evaluate(() => (window.slideWillChange = []))
      await icon.click()
      // The page itself records the will-change when the slide starts. A read from the test can come after the slide on
      // a busy CI runner.
      await expect.poll(() => page.evaluate(() => window.slideWillChange), `${path} ${direction}: will-change while it slides`).toEqual(["transform"])
      // The hook changes the menu's classes in the frame after the press, which a busy browser can draw late, so the test
      // waits for the curve of this direction before it reads the rest.
      await expect.poll(async () => easings[direction].includes((await style(menu)).easing), `${path} slides ${direction} on its curve`).toBe(true)
      const { animated, longest } = await style(menu)
      expect(animated.length, `${path} ${direction}: the menu slides`).toBeGreaterThan(0)
      for (const property of animated) expect(["transform", "opacity"], `${path} ${direction}`).toContain(property)
      expect(longest, `${path} ${direction}`).toBeLessThanOrEqual(0.25)
      await expect.poll(() => style(menu).then((s) => s.willChange), `${path} ${direction}: will-change cleared after the slide`).toBe("auto")
    }
  }
})

test("the slide has no long task and no layout", async ({ page, browser }) => {
  // A Chromium trace of each slide. slide_trace.mjs counts its work: no task over 50 ms, and no layout after the first
  // frame. The test never limits the length of the slide: a busy CI runner makes a slide slow (conductor#629).
  for (const path of appPages) {
    const { icon } = await openFresh(page, path)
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
      const work = slideWork(JSON.parse((await browser.stopTracing()).toString()).traceEvents)

      expect(work.marks, `${path} ${step}: the trace holds the marks`).toBe(true)
      expect(work.longTasks, `${path} ${step}: tasks over 50 ms`).toEqual([])
      expect(work.layouts, `${path} ${step}: layouts during the slide`).toBe(0)
    }
  }
})

test("the side menu stays still under reduced motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" })
  const wide = page.viewportSize().width >= 1024

  for (const path of appPages) {
    const { menu } = await openFresh(page, path)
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

// Presses the icon and waits until the slide ended, so the menu is at rest.
async function pressAndSettle(page, menu, state) {
  await page.locator("#nav-toggle").click()
  await (state === "closed" ? expect(menu).toBeHidden() : expect(menu).toBeVisible())
  await expect(menu).not.toHaveClass(/will-change-transform/)
}

const mainLeft = (page) => page.locator("#main").evaluate((el) => el.getBoundingClientRect().left)

// The page is closed, or open, in each part: the menu, the icon and the place of the main column on a wide screen.
async function expectClosedPage(page, { menu, icon }) {
  await expectClosed(menu, icon)
  expect(await mainLeft(page)).toBe(0)
}

async function expectOpenPage(page, { menu, icon }) {
  await expectOpen(menu, icon)
  expect(await mainLeft(page)).toBe(menuWidth)
}

test("a closed side menu stays closed after a reload", async ({ page }) => {
  for (const path of appPages) {
    const parts = await openFresh(page, path)
    await expectOpenPage(page, parts)
    await pressAndSettle(page, parts.menu, "closed")

    await open(page, path)
    await expectClosedPage(page, parts)

    // No link of the closed menu takes the focus: the browser refuses it.
    const focused = await parts.menu.locator("a").evaluateAll((links) =>
      links.filter((link) => (link.focus(), document.activeElement === link)).map((link) => link.textContent.trim()),
    )
    expect(focused, path).toEqual([])

    // The first press does what the icon says: it opens the menu, with its slide.
    expectSlide(await press(page), -menuWidth, 0)
    await expectOpenPage(page, parts)
  }
})

test("a closed side menu loads with no slide and no flash", async ({ page }) => {
  // From the first script of the page, each frame that holds the menu records its place, its visibility and the place
  // of the main column, and the browser records each layout shift that moves the main column or the menu.
  await page.addInitScript(() => {
    window.frames698 = []
    window.shifts698 = []
    const tick = () => {
      const [menu, main] = ["side-menu", "main"].map((id) => document.getElementById(id))
      if (menu && main) {
        const [menuBox, mainBox] = [menu, main].map((el) => Math.round(el.getBoundingClientRect().left))
        const iconOpen = getComputedStyle(document.getElementById("nav-icon-open")).display !== "none"
        window.frames698.push([menuBox, getComputedStyle(menu).visibility, mainBox, iconOpen].join(" "))
      }
      requestAnimationFrame(tick)
    }
    requestAnimationFrame(tick)
    new PerformanceObserver((list) => {
      for (const { sources } of list.getEntries())
        for (const { node, previousRect, currentRect } of sources)
          if (["main", "side-menu"].includes(node?.id) && previousRect.left !== currentRect.left) window.shifts698.push(node.id)
    }).observe({ type: "layout-shift", buffered: true })
  })

  for (const path of appPages) {
    const { menu } = await openFresh(page, path)
    await pressAndSettle(page, menu, "closed")

    await open(page, path)
    await page.waitForTimeout(1000)
    expect(await page.evaluate(() => [...new Set(window.frames698)]), path).toEqual([`${-menuWidth} hidden 0 false`])
    expect(await page.evaluate(() => window.menuRuns), path).toEqual([])
    expect(await page.evaluate(() => window.shifts698), path).toEqual([])
  }
})

test("a closed side menu stays closed on another page", async ({ page }) => {
  const parts = await open(page, "/progress")
  await pressAndSettle(page, parts.menu, "closed")
  await open(page, "/controls")
  await expectClosedPage(page, parts)

  // A link of the menu changes the page with no load: the new page follows the newest press too.
  await pressAndSettle(page, parts.menu, "open")
  await parts.menu.getByText("Progress").click()
  await page.waitForURL(/\/progress/)
  await expect(parts.menu.locator("a[aria-current=page]")).toHaveText("Progress")
  await expectOpenPage(page, parts)
  await pressAndSettle(page, parts.menu, "closed")
  await page.goBack()
  await page.waitForURL(/\/controls/)
  await expect(parts.menu.locator("a[aria-current=page]")).toHaveText("Controls")
  await expectClosedPage(page, parts)
})

test("a side menu opened again stays open after a reload", async ({ page }) => {
  const parts = await open(page, "/progress")
  await pressAndSettle(page, parts.menu, "closed")
  await open(page, "/progress")
  await expectClosedPage(page, parts)

  await pressAndSettle(page, parts.menu, "open")
  await open(page, "/progress")
  await expectOpenPage(page, parts)
})

test("a phone loads with a closed side menu", async ({ page }) => {
  const parts = await open(page, "/progress")
  await pressAndSettle(page, parts.menu, "closed")
  await pressAndSettle(page, parts.menu, "open")

  await page.setViewportSize({ width: 390, height: 844 })
  await open(page, "/progress")
  await expectClosedPage(page, parts)
})

test("the side menu loads open when the browser refuses the storage", async ({ page }) => {
  await page.addInitScript(() => {
    // A browser that blocks the data of a site refuses both storages, and LiveView reads both at its start.
    for (const name of ["localStorage", "sessionStorage"])
      Object.defineProperty(window, name, {
        get() {
          throw new DOMException("The browser refuses the storage", "SecurityError")
        },
      })
  })
  const errors = []
  page.on("pageerror", (error) => errors.push(error.message))

  const parts = await open(page, "/progress")
  await expectOpenPage(page, parts)

  // The icon still works, and the next load opens the menu, as nothing saved the choice.
  await pressAndSettle(page, parts.menu, "closed")
  await expectClosedPage(page, parts)
  await open(page, "/progress")
  await expectOpenPage(page, parts)
  expect(errors).toEqual([])
})

// Closes the page's socket and connects it again, so the server renders the whole page again, as after a deploy.
async function reconnect(page) {
  const main = page.locator("[data-phx-main]")
  await page.evaluate(() => window.liveSocket.disconnect())
  await expect(main).not.toHaveClass(/phx-connected/)
  await page.evaluate(() => window.liveSocket.connect())
  await expect(main).toHaveClass(/phx-connected/)
}

test("an update of the page keeps the side menu as the Owner left it", async ({ page }) => {
  for (const path of appPages) {
    const parts = await openFresh(page, path)
    await pressAndSettle(page, parts.menu, "closed")
    await reconnect(page)
    await expectClosedPage(page, parts)

    // The same for a menu that loaded closed, before and after a press.
    await open(page, path)
    await reconnect(page)
    await expectClosedPage(page, parts)
    await pressAndSettle(page, parts.menu, "open")
    await reconnect(page)
    await expectOpenPage(page, parts)
  }
})

test("a big card opens its page with the side menu open", async ({ page }) => {
  const parts = await open(page, "/progress")
  await pressAndSettle(page, parts.menu, "closed")

  for (const [card, path] of [["#start-progress", "/progress"], ["#start-controls", "/controls"]]) {
    await open(page, "/")
    await page.locator(card).click()
    await page.waitForURL(new RegExp(`${path}\\?menu=open`))
    await page.locator("[data-phx-main].phx-connected").waitFor()
    await expectOpenPage(page, parts)

    // The Owner closes the menu there: a reload keeps it closed, though the big card asked for an open menu.
    await pressAndSettle(page, parts.menu, "closed")
    await page.reload()
    await page.locator("[data-phx-main].phx-connected").waitFor()
    await expectClosedPage(page, parts)
  }
})

test("a press on a phone or on the start page saves no choice", async ({ page }) => {
  const parts = await open(page, "/progress")
  await pressAndSettle(page, parts.menu, "closed")

  await page.setViewportSize({ width: 390, height: 844 })
  await open(page, "/progress")
  await pressAndSettle(page, parts.menu, "open")

  await page.setViewportSize({ width: 1440, height: 900 })
  await open(page, "/")
  await pressAndSettle(page, parts.menu, "open")

  await open(page, "/progress")
  await expectClosedPage(page, parts)
})
