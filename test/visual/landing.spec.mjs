// The end-to-end checks of the landing page, /landing (conductor#46; / until conductor#363): a real browser opens the page that Conductor serves at
// LANDING_URL, at 1440 px and 390 px wide. test/features/conductor_46_test.exs starts Conductor on a free port, sets
// LANDING_URL and runs each test by its name (--grep), one test for each browser scenario of the Card:
//   "the page shows no console error"              The page shows no browser console error
//   "the page matches its design"                  The page matches the design at desktop and phone width
//   "the still picture fades into the motion"      The still image fades into the animation
//   "the motion stops under reduced motion"        The Card's rule: the motion stops under reduced motion
//   "nothing flashes while the page loads"         Nothing flashes while the page loads
//
// Run from the repo root: `mix test --only e2e test/features/conductor_46_test.exs`.
import { test, expect } from "@playwright/test"
import { writeFile, mkdir } from "node:fs/promises"
import { dirname } from "node:path"
import { serve } from "./serve.mjs"

const landing = process.env.LANDING_URL
const dark = "rgb(0, 0, 0)" // --color-base-200 of the dark theme (assets/css/app.css)

test.beforeAll(() => expect(landing, "LANDING_URL names the page that Conductor serves").toBeTruthy())

// "reduce" in the projects landing-*, "no-preference" in landing-motion-* (playwright.config.mjs).
const reduced = () => test.info().project.use.contextOptions?.reducedMotion

// Each script error, console error, failed request and answer of 400 or more of the page.
function watchErrors(page) {
  const errors = []
  page.on("pageerror", (error) => errors.push(`script: ${error.message}`))
  page.on("console", (message) => message.type() === "error" && errors.push(`console: ${message.text()}`))
  page.on("requestfailed", (request) => errors.push(`failed: ${request.url()} ${request.failure()?.errorText}`))
  page.on("response", (response) => response.status() >= 400 && errors.push(`${response.status()}: ${response.url()}`))
  return errors
}

// Opens the page and waits until it shows itself: its fonts are ready and the splash is gone.
async function open(page, url = landing) {
  await page.goto(url)
  await page.evaluate(() => document.fonts.ready)
  await page.waitForFunction(() => !document.documentElement.hasAttribute("data-loading"))
}

test("the page shows no console error", async ({ page }) => {
  const errors = watchErrors(page)
  await open(page)
  // The whole page: each section, the adapter icons and the foot.
  await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight))
  await page.waitForTimeout(1000)
  expect(errors).toEqual([])
})

test("the page matches its design", async ({ page, browser }, testInfo) => {
  test.skip(reduced() !== "reduce", "the pictures are taken with motion stopped")
  // The approved design, test/visual/designs/landing.html, from the server of the designs; its picture is the
  // reference that the picture of the real page must match, pixel for pixel.
  const designs = await serve()
  try {
    const design = await browser.newPage({ viewport: page.viewportSize(), reducedMotion: "reduce", colorScheme: "dark" })
    await design.route("**/*", (route) => (route.request().url().startsWith(designs.origin) ? route.continue() : route.abort()))
    await open(design, `${designs.origin}/landing.html?state=page&theme=dark&shot`)
    const reference = testInfo.snapshotPath("landing.png")
    await mkdir(dirname(reference), { recursive: true })
    await writeFile(reference, await design.screenshot({ fullPage: true }))
    await design.close()
  } finally {
    designs.close()
  }

  await open(page)
  // The sections of the design, in its order.
  await expect(page.locator("main h1, main h2")).toHaveText([
    /That thing you wanted built\?/,
    /The Agent Stopped/,
    /I made a mistake/,
    /You did tell me that/,
    /What Are We Working On/,
    /As Easy as 1, 2, 3/,
    /Use the Tools You Already Love/,
    /What Are You Waiting For/,
  ])
  expect(await page.screenshot({ fullPage: true })).toMatchSnapshot("landing.png")
})

test("the still picture fades into the motion", async ({ page }) => {
  test.skip(reduced() !== "no-preference", "a browser that allows motion")
  // From the first frame, each frame records the opacity of the page, the still picture and the canvas.
  await page.addInitScript(() => {
    window.frames_ = []
    const sample = () => {
      const scene = document.querySelector(".study-scene")
      const page = document.getElementById("landing-page")
      if (scene && page) {
        window.frames_.push({
          loading: document.documentElement.hasAttribute("data-loading"),
          live: scene.hasAttribute("data-live"),
          page: Number(getComputedStyle(page).opacity),
          img: Number(getComputedStyle(scene.querySelector("img")).opacity),
          canvas: Number(getComputedStyle(scene.querySelector("canvas")).opacity),
          canvasDisplay: getComputedStyle(scene.querySelector("canvas")).display,
        })
      }
      requestAnimationFrame(sample)
    }
    requestAnimationFrame(sample)
  })
  await open(page)
  await page.waitForFunction(() => window.frames_.at(-1)?.canvas === 1, null, { timeout: 5000 })
  const frames = await page.evaluate(() => window.frames_)
  const shown = frames.filter((frame) => !frame.loading)

  // The hero first shows hero-threshold.webp: the first frame that shows the page shows the still picture, and no
  // canvas over it yet.
  expect(await page.locator(".study-scene img").getAttribute("src")).toBe("/images/hero-threshold.webp")
  expect(shown[0].img).toBeGreaterThan(0)
  expect(shown[0].canvas).toBe(0)
  expect(shown.every((frame) => frame.canvasDisplay !== "none")).toBe(true)

  // The animation fades in once its first frame is drawn (data-live), with no jump: the canvas opacity is a transition
  // of 1.2 s, it only rises, and the frames pass through values between 0 and 1.
  expect(await page.locator(".study-scene canvas").first().evaluate((el) => getComputedStyle(el).transition)).toBe("opacity 1.2s")
  const fading = shown.filter((frame) => frame.live)
  const canvas = fading.map((frame) => frame.canvas)
  expect(canvas.some((opacity) => opacity > 0 && opacity < 1)).toBe(true)
  canvas.slice(1).forEach((opacity, i) => expect(opacity).toBeGreaterThanOrEqual(canvas[i]))
  // And the still picture fades out under it, never up again.
  const img = fading.map((frame) => frame.img)
  img.slice(1).forEach((opacity, i) => expect(opacity).toBeLessThanOrEqual(img[i]))
  expect(frames.every((frame) => frame.loading || frame.canvas === 0 || frame.live)).toBe(true)
})

test("the motion stops under reduced motion", async ({ page }) => {
  // Counts each animation frame that the page's scripts ask for.
  await page.addInitScript(() => {
    window.motionFrames_ = 0
    const ask = window.requestAnimationFrame.bind(window)
    window.requestAnimationFrame = (callback) => {
      window.motionFrames_ += 1
      return ask(callback)
    }
  })
  await open(page)
  await page.locator(".tool-carousel").scrollIntoViewIfNeeded()
  await page.waitForTimeout(500)
  const before = await page.evaluate(() => ({ frames: window.motionFrames_, tool: document.querySelector(".tool-carousel").dataset.tool }))
  await page.waitForTimeout(2500)
  const after = await page.evaluate(() => ({
    frames: window.motionFrames_,
    tool: document.querySelector(".tool-carousel").dataset.tool,
    animations: document.getAnimations().filter((animation) => animation.playState === "running").length,
    canvas: getComputedStyle(document.querySelector(".study-scene canvas")).display,
    img: Number(getComputedStyle(document.querySelector(".study-scene img")).opacity),
  }))

  const reduce = reduced() === "reduce"
  // The browser asks for reduced motion exactly in the projects that name it.
  expect(await page.evaluate(() => matchMedia("(prefers-reduced-motion: reduce)").matches)).toBe(reduce)
  if (reduce) {
    // No script asks for a frame, no CSS animation runs, the AI coding tool icon stays, the canvases stay hidden and
    // the still picture stays.
    expect(after.frames - before.frames).toBe(0)
    expect(after.animations).toBe(0)
    expect(after.tool).toBe(before.tool)
    expect(after.canvas).toBe("none")
    expect(after.img).toBeGreaterThan(0)
  } else {
    // The counter sees the motion where the browser allows it, so a count of 0 above means "stopped".
    expect(after.frames - before.frames).toBeGreaterThan(10)
  }
})

// Opens the landing page in a new tab of the test's browser, with each file late by its delay (Infinity: the file never
// answers; "abort": the file fails). From the first frame, each frame records what it shows; a layout shift observer
// sums the shifts.
async function load(context, delays) {
  const page = await context.newPage()
  await page.route("**/*", async (route) => {
    const delay = delays.find(([pattern]) => pattern.test(route.request().url()))?.[1] ?? 0
    if (delay === "abort") return route.abort()
    if (delay === Infinity) return
    await new Promise((done) => setTimeout(done, delay))
    await route.continue()
  })
  await page.addInitScript(() => {
    window.frames_ = []
    window.shift_ = 0
    new PerformanceObserver((list) => list.getEntries().forEach((entry) => { window.shift_ += entry.value }))
      .observe({ type: "layout-shift", buffered: true })
    const sample = () => {
      const root = document.documentElement
      const page = document.getElementById("landing-page")
      const splash = document.getElementById("landing-splash")
      const hero = document.querySelector(".study-scene img")
      if (document.body) {
        window.frames_.push({
          time: performance.now(), // since the navigation started
          theme: root.dataset.theme,
          background: getComputedStyle(root).backgroundColor,
          body: getComputedStyle(document.body).backgroundColor,
          font: getComputedStyle(document.body).fontFamily,
          page: page ? Number(getComputedStyle(page).opacity) : 0,
          splash: splash ? Number(getComputedStyle(splash).opacity) : 0,
          inter: document.fonts.check("1em Inter") && document.fonts.check("italic 1em Inter"),
          hero: Boolean(hero?.complete && hero.naturalWidth > 0),
        })
      }
      requestAnimationFrame(sample)
    }
    requestAnimationFrame(sample)
  })
  await page.goto(landing, { waitUntil: "domcontentloaded" })
  return page
}

const recorded = (page) => page.evaluate(() => ({ frames: window.frames_, shift: window.shift_ }))

// No frame is unstyled, light or in another font, and a frame shows the page only when Inter and the hero picture are
// ready; until then it shows only the splash.
function expectNoFlash(frames) {
  expect(frames.length).toBeGreaterThan(0)
  for (const frame of frames) {
    expect(frame.theme).toBe("dark")
    expect(frame.background).toBe(dark)
    expect(frame.body).toBe(dark)
    expect(frame.font).toMatch(/^Inter,/)
    if (frame.page > 0) expect(frame.inter && frame.hero).toBe(true)
    else expect(frame.splash).toBe(1)
  }
  expect(frames[0].page).toBe(0)
}

const showsPage = (page) =>
  page.waitForFunction(() => Number(getComputedStyle(document.getElementById("landing-page")).opacity) === 1, null, {
    timeout: 15000,
  })

test("nothing flashes while the page loads", async ({ page }) => {
  test.setTimeout(60000)
  const context = page.context()
  const slow = [[/\/assets\/css\//, 300], [/\/assets\/js\//, 600], [/\/images\//, 1500]]

  // A slow network: each file of the page answers late, the fonts and the hero picture last. The splash shows while the
  // files are late, the page then shows itself, and nothing jumps: Cumulative Layout Shift 0.
  {
    const tab = await load(context, [...slow, [/\/fonts\//, 1200]])
    await showsPage(tab)
    await tab.waitForTimeout(300)
    const { frames, shift } = await recorded(tab)
    expectNoFlash(frames)
    expect(frames.at(-1).page).toBe(1)
    expect(shift).toBe(0)
    await tab.close()
  }

  // Three tabs at once, so the test waits past 3 seconds only once. Inter is later than 3 seconds: the page waits for
  // it, and never shows itself in a fallback font. Inter never answers, or fails: the reader sees only the centered
  // wing mark, also after 3 seconds.
  const [late, never, failed] = await Promise.all(
    [3600, Infinity, "abort"].map((fonts) => load(context, [...slow, [/\/fonts\//, fonts]])),
  )
  await showsPage(late)
  await late.waitForTimeout(300)
  {
    const { frames, shift } = await recorded(late)
    expectNoFlash(frames)
    const shown = frames.find((frame) => frame.page > 0)
    expect(shown.time).toBeGreaterThan(3000)
    expect(frames.at(-1).page).toBe(1)
    expect(shift).toBe(0)
  }
  for (const tab of [never, failed]) {
    await tab.waitForFunction(() => window.frames_?.at(-1)?.time > 4000)
    const { frames } = await recorded(tab)
    expectNoFlash(frames)
    expect(frames.every((frame) => frame.page === 0 && frame.splash === 1)).toBe(true)
  }
  await Promise.all([late, never, failed].map((tab) => tab.close()))
})
