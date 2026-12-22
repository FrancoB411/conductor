// The end-to-end checks of the landing page, /landing (conductor#46; / until conductor#363): a real browser opens the page that Conductor serves at
// LANDING_URL, at 1440 px and 390 px wide. test/features/conductor_46_test.exs starts Conductor on a free port, sets
// LANDING_URL and runs each test by its name (--grep), one test for each browser scenario of the Card:
//   "the page shows no console error"              The page shows no browser console error, and loads no font from
//                                                  outside the app (conductor#406)
//   "the page matches its design"                  The page matches the design at desktop and phone width
//   "the motion stops under reduced motion"        The Card's rule: the motion stops under reduced motion
//   "nothing flashes while the page loads"         Nothing flashes while the page loads
// And test/features/conductor_387_test.exs runs the tests of conductor#387, which replaced the scenario "The still
// image fades into the animation" of conductor#46:
//   "the page fades in on the motion"              The motion runs
//   "the page fades in on the still picture"       The motion cannot run
//   "the still picture is the first frame of the motion in each look"  The same scenario: the capture, in light and dark
//   "the start page opens on the motion"           The start page
//   "the start page opens on the still picture"    The same scenario
// And test/features/conductor_364_test.exs runs the tests of conductor#364:
//   "the theme switch changes the theme"           A visitor switches the theme on the landing page
//   "the page matches its baseline"                The same scenario: the page in light and dark, for the Owner
//   "a new visitor gets the system theme"          A new visitor gets the system theme
//   "the subtitle reads in light mode"             The subtitle reads in light mode
//   "the tools section shows no icons"             The tools section shows no icons
//   "a heading under the hero states the promise"  A heading under the hero states the promise
// And test/features/conductor_375_test.exs runs these tests on the built public site (mix site.build), whose server sets
// the content security policy of site/nginx.conf:
//   "the Docs links open the README page"          A visitor goes from the landing page to the Docs
//   "the page shows no console error"              The same scenario: the site breaks no rule of its policy
//   "the page matches its baseline"                The same scenario: the built page is the approved page
//   "the page fades in on the motion"              conductor#387's rule: the built site serves the same page
//   "the page fades in on the still picture"       The same rule
//
// Run from the repo root: `mix test --only e2e test/features/conductor_46_test.exs test/features/conductor_364_test.exs`.
import { test, expect } from "@playwright/test"
import { writeFile, mkdir } from "node:fs/promises"
import { dirname } from "node:path"
import { assertFontsFromApp, pinned, serve, watchFonts } from "./serve.mjs"

const landing = process.env.LANDING_URL
const dark = "rgb(0, 0, 0)" // --color-base-200 of the dark theme (assets/css/app.css)

test.beforeAll(() => expect(landing, "LANDING_URL names the page that Conductor serves").toBeTruthy())
// The page's pictures and its baselines come from the browser and the fonts of flake.nix (conductor#406).
test.beforeAll(pinned)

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
  const fonts = watchFonts(page)
  await open(page)
  await assertFontsFromApp(page, fonts, expect)
  // The whole page: each section and the foot.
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
    /Conductor helps your agents finish the job\./,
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

// conductor#387: the hero of the landing page (the default) or of the start page (url). From the first frame, each
// frame records the opacity of the page (of the scene on the start page, which has no splash), the splash, Inter, and
// what the scene shows: the motion (data-live), the still picture (data-still), a canvas, the picture. `fail` makes
// the motion fail in a browser that runs it: "error" answers app.js with a script that throws, so no motion starts and
// the 3-second limit picks the still picture; "context" gives the canvases no 2D context, so the motion fails at once.
async function openHero(page, { url = landing, fail } = {}) {
  const requests = []
  page.on("request", (request) => requests.push(new URL(request.url()).pathname))
  if (fail === "error")
    await page.route(/\/assets\/js\/app\.js/, (route) =>
      route.fulfill({ contentType: "text/javascript", body: 'throw new Error("the motion fails")' }),
    )
  if (fail === "context") await page.addInitScript(() => { HTMLCanvasElement.prototype.getContext = () => null })
  await page.addInitScript(() => {
    window.hero_ = []
    const shows = (el) => {
      const style = el && getComputedStyle(el)
      return Boolean(style) && style.display !== "none" && style.visibility === "visible" && Number(style.opacity) > 0
    }
    const sample = () => {
      const scene = document.querySelector(".study-scene")
      if (scene) {
        const img = scene.querySelector("img")
        const splash = document.getElementById("landing-splash")
        window.hero_.push({
          time: performance.now(), // since the navigation started
          page: Number(getComputedStyle(document.getElementById("landing-page") ?? scene).opacity),
          splash: splash ? Number(getComputedStyle(splash).opacity) : 0,
          inter: document.fonts.check("1em Inter") && document.fonts.check("italic 1em Inter"),
          live: scene.hasAttribute("data-live"),
          still: scene.hasAttribute("data-still"),
          canvas: [...scene.querySelectorAll("canvas")].some(shows),
          canvasDisplay: getComputedStyle(scene.querySelector("canvas")).display,
          img: shows(img),
          decoded: Boolean(img.complete && img.naturalWidth > 0),
        })
      }
      requestAnimationFrame(sample)
    }
    requestAnimationFrame(sample)
  })
  await page.goto(url, { waitUntil: "commit" })
  await page.waitForFunction(() => window.hero_?.at(-1)?.page === 1, null, { timeout: 15000 })
  await page.waitForTimeout(300)
  return { frames: await page.evaluate(() => window.hero_), requests }
}

const stillPicture = "/images/hero-first-frame.webp"
const shown = (frames) => frames.filter((frame) => frame.page > 0)

// The hero shows the motion from the first frame that shows the page: the canvases are drawn and shown, the picture
// hidden, and the browser never asks for the still picture.
function expectMotion(frames, requests) {
  expect(shown(frames).length).toBeGreaterThan(0)
  for (const frame of shown(frames)) {
    expect(frame.live && !frame.still, "the motion is drawn before the page shows").toBe(true)
    expect(frame.canvas, "a canvas shows").toBe(true)
    expect(frame.img, "the still picture is hidden").toBe(false)
  }
  expect(requests.filter((path) => path.startsWith("/images/"))).toEqual([])
  expect(frames.at(-1).page).toBe(1)
}

// The hero shows the still picture from the first frame that shows the page, decoded; no canvas shows in any frame.
async function expectStill(page, frames, requests) {
  expect(shown(frames).length).toBeGreaterThan(0)
  for (const frame of shown(frames)) {
    expect(frame.still && frame.decoded, "the still picture is ready before the page shows").toBe(true)
    expect(frame.img, "the still picture shows").toBe(true)
  }
  expect(frames.every((frame) => !frame.canvas), "the canvases stay hidden").toBe(true)
  if (reduced() === "reduce") expect(frames.every((frame) => frame.canvasDisplay === "none")).toBe(true)
  expect(requests.filter((path) => path === stillPicture)).toHaveLength(1)
  expect(await page.locator(".study-scene img").getAttribute("src")).toBe(stillPicture)
  expect(frames.at(-1).page).toBe(1)
}

// conductor#387, scenarios 1 and 3: the splash shows until Inter and the first frame of the motion are ready, then the
// page at `url` fades in with the motion already drawn; the browser never asks for the still picture.
async function fadesInOnMotion(page, url) {
  const { frames, requests } = await openHero(page, { url })
  expect(frames[0].page).toBe(0)
  for (const frame of frames) {
    if (frame.page > 0) expect(frame.inter && frame.live).toBe(true)
    else expect(frame.splash).toBe(1)
  }
  expectMotion(frames, requests)
  return page
}

// conductor#387, scenarios 2 and 3: under reduced motion, after a script error and with no 2D context, the page at `url`
// loads the still picture and fades in on it, after the splash, and the canvases stay hidden. A motion that draws no
// first frame in 3 seconds counts as failed. `after` checks each tab once the page is shown.
async function fadesInOnStill(browser, page, url, after = async () => {}) {
  const cases = reduced() === "reduce" ? [undefined] : ["error", "context"]
  for (const fail of cases) {
    const context = await browser.newContext({ viewport: page.viewportSize(), reducedMotion: reduced() })
    const tab = await context.newPage()
    const { frames, requests } = await openHero(tab, { url, fail })
    expect(frames[0].page).toBe(0)
    for (const frame of frames) {
      if (frame.page > 0) expect(frame.inter).toBe(true)
      else expect(frame.splash).toBe(1)
    }
    await expectStill(tab, frames, requests)
    if (fail === "error") expect(shown(frames)[0].time).toBeGreaterThan(3000)
    else await after(tab)
    await context.close()
  }
}

// The start page, once its LiveView has joined: the join leaves the chosen hero as it was. hero_scene/1 keeps the
// choice on the inner .study-scene, as LiveView removes a script's data-* attributes from the element of the hook.
const startPage = () => new URL("/", landing).href
const joined = (tab) => tab.waitForSelector("[data-phx-main].phx-connected", { state: "attached" })

test("the page fades in on the motion", async ({ page }) => {
  test.skip(reduced() !== "no-preference", "a browser that runs the motion")
  await fadesInOnMotion(page, landing)
})

test("the page fades in on the still picture", async ({ browser, page }) => {
  test.setTimeout(60000)
  await fadesInOnStill(browser, page, landing)
})

// conductor#387: the still picture is a capture of the motion's first frame, in the light and in the graphite (dark)
// look. One picture serves both: the motion reads no theme, and the picture keeps the alpha of the canvases, so the
// page lays the same pixels over the background of each theme. In each theme the landing page opens at the size of the
// picture with no animation frame, so the motion draws only its first frame, as test/visual/hero_still.mjs captures
// it. The canvases, laid one over the other, then match the decoded picture in each pixel, within the loss of WebP.
test("the still picture is the first frame of the motion in each look", async ({ browser }) => {
  test.skip(reduced() !== "no-preference", "a browser that runs the motion")
  for (const colorScheme of ["light", "dark"]) {
    const context = await browser.newContext({
      viewport: { width: 1536, height: 1024 },
      deviceScaleFactor: 1,
      reducedMotion: "no-preference",
      colorScheme,
    })
    const tab = await context.newPage()
    await tab.addInitScript(() => { window.requestAnimationFrame = () => 0 })
    await tab.goto(landing)
    await expect(tab.locator("html")).toHaveAttribute("data-theme", colorScheme)
    await tab.waitForFunction(() => document.querySelector(".study-scene[data-live]"))
    const difference = await tab.evaluate(async () => {
      const [width, height] = [1536, 1024]
      const scene = document.querySelector(".study-scene")
      scene.style.cssText = `position: fixed; inset: 0; width: ${width}px; height: ${height}px`
      const [sculpture, lens] = scene.querySelectorAll("canvas")
      // The resize draws the first frame again at the picture's size. The canvases are already 1536 px wide before it
      // (only their height changes), so the wait checks the width and the height of each canvas that draws: a busy CI
      // runner can draw the resize later than the pause below.
      const atSize = (canvas) => canvas.width === width && canvas.height === height
      await new Promise((done) => {
        const sized = () => (atSize(sculpture) && (lens.width === 0 || atSize(lens)) ? done() : setTimeout(sized, 20))
        sized()
      })
      await new Promise((done) => setTimeout(done, 200))
      const pixels = async (draw) => {
        const canvas = document.createElement("canvas")
        canvas.width = width
        canvas.height = height
        const context = canvas.getContext("2d")
        await draw(context)
        return context.getImageData(0, 0, width, height).data
      }
      const frame = await pixels((context) => {
        context.drawImage(sculpture, 0, 0, width, height)
        if (lens.width > 0) context.drawImage(lens, 0, 0, width, height)
      })
      const still = await pixels(async (context) => {
        const picture = new Image()
        picture.src = scene.querySelector("img").dataset.src
        await picture.decode()
        context.drawImage(picture, 0, 0, width, height)
      })
      let sum = 0
      let far = 0
      for (let i = 0; i < frame.length; i += 1) {
        const delta = Math.abs(frame[i] - still[i])
        sum += delta
        if (delta > 24) far += 1
      }
      return { mean: sum / frame.length, far: far / frame.length }
    })
    expect(difference.mean, `the mean difference of a channel in the ${colorScheme} look`).toBeLessThan(2)
    expect(difference.far, `the share of channels that differ by more than 24 in the ${colorScheme} look`).toBeLessThan(0.002)
    await context.close()
  }
})

// conductor#387, scenario 3: the start page loads as the landing page does (the Owner, 2026-12-09 12:50 PM).
test("the start page opens on the motion", async ({ page }) => {
  test.skip(reduced() !== "no-preference", "a browser that runs the motion")
  await fadesInOnMotion(page, startPage())
  await joined(page)
  expect(await page.locator(".study-scene").evaluate((scene) => scene.hasAttribute("data-live"))).toBe(true)
  await expect(page.locator(".study-scene canvas").first()).toHaveCSS("visibility", "visible")
})

test("the start page opens on the still picture", async ({ browser, page }) => {
  test.setTimeout(60000)
  await fadesInOnStill(browser, page, startPage(), async (tab) => {
    await joined(tab)
    expect(await tab.locator(".study-scene").evaluate((scene) => scene.hasAttribute("data-still"))).toBe(true)
    await expect(tab.locator(".study-scene img")).toHaveCSS("visibility", "visible")
  })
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
  await page.waitForTimeout(500)
  const before = await page.evaluate(() => ({ frames: window.motionFrames_ }))
  await page.waitForTimeout(2500)
  const after = await page.evaluate(() => ({
    frames: window.motionFrames_,
    animations: document.getAnimations().filter((animation) => animation.playState === "running").length,
    canvas: getComputedStyle(document.querySelector(".study-scene canvas")).display,
    img: Number(getComputedStyle(document.querySelector(".study-scene img")).opacity),
  }))

  const reduce = reduced() === "reduce"
  // The browser asks for reduced motion exactly in the projects that name it.
  expect(await page.evaluate(() => matchMedia("(prefers-reduced-motion: reduce)").matches)).toBe(reduce)
  if (reduce) {
    // No script asks for a frame, no CSS animation runs, the canvases stay hidden and the still picture stays.
    expect(after.frames - before.frames).toBe(0)
    expect(after.animations).toBe(0)
    expect(after.canvas).toBe("none")
    expect(after.img).toBeGreaterThan(0)
  } else {
    // The counter sees the motion where the browser allows it, so a count of 0 above means "stopped". The hero is the
    // only motion (conductor#364), and a slow browser draws it at a few frames a second.
    expect(after.frames - before.frames).toBeGreaterThan(0)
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
      const scene = document.querySelector(".study-scene")
      const hero = scene?.querySelector("img")
      if (document.body) {
        window.frames_.push({
          time: performance.now(), // since the navigation started
          theme: root.dataset.theme,
          background: getComputedStyle(root).backgroundColor,
          body: getComputedStyle(document.body).backgroundColor,
          font: getComputedStyle(document.body).fontFamily,
          // null: the parser has not made the element yet.
          page: page ? Number(getComputedStyle(page).opacity) : null,
          splash: splash ? Number(getComputedStyle(splash).opacity) : null,
          inter: document.fonts.check("1em Inter") && document.fonts.check("italic 1em Inter"),
          // The hero is ready: the first frame of the motion is drawn, or the still picture is decoded (conductor#387).
          hero: Boolean(
            scene?.hasAttribute("data-still") ? hero.complete && hero.naturalWidth > 0 : scene?.hasAttribute("data-live"),
          ),
        })
      }
      requestAnimationFrame(sample)
    }
    requestAnimationFrame(sample)
  })
  // Each wait has its own limit, so a page that stalls on the small, shared CI server names its step, not only the test
  // timeout.
  await page.goto(landing, { waitUntil: "domcontentloaded", timeout: 15000 })
  return page
}

// A busy browser can draw a frame after it parses <body> and before it parses the splash. The frame shows only the
// background of the page.
const emptyBody = (frame) => frame.page === null && frame.splash === null

const recorded = (page) => page.evaluate(() => ({ frames: window.frames_, shift: window.shift_ }))

// No frame is unstyled, light or in another font, and a frame shows the page only when Inter and the hero (the first
// frame of the motion, or the still picture) are ready; until then it shows only the splash, or an empty body.
//
// One expect names the first frame that breaks the rule. Playwright records each expect as a step with its stack, and
// under reduced motion each tab records hundreds of frames: an expect for each field of each frame took most of the
// 60 s of the test on the CI server.
function expectNoFlash(frames) {
  expect(frames.length).toBeGreaterThan(0)
  const flashes = (frame) =>
    frame.theme !== "dark" ||
    frame.background !== dark ||
    frame.body !== dark ||
    !/^Inter,/.test(frame.font) ||
    (frame.page > 0 ? !(frame.inter && frame.hero) : frame.splash !== 1 && !emptyBody(frame))
  expect(frames.find(flashes), "the first frame that flashes").toBeUndefined()
  expect(frames[0].page ?? 0).toBe(0)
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

  // Four tabs at once, so the test waits past 3 seconds only once. Inter is later than 3 seconds: the page waits for
  // it, and never shows itself in a fallback font, also when the motion fails and the 3-second limit of the hero picks
  // the still picture (conductor#387: the limit picks motion or still only). Inter never answers, or fails: the reader
  // sees only the centered wing mark, also after 3 seconds.
  const noMotion = [/\/assets\/js\/app\.js/, "abort"]
  const [late, lateNoMotion, never, failed] = await Promise.all(
    [[3600], [3600, noMotion], [Infinity], ["abort"]].map(([fonts, ...more]) =>
      load(context, [...more, ...slow, [/\/fonts\//, fonts]]),
    ),
  )
  for (const tab of [late, lateNoMotion]) {
    await showsPage(tab)
    await tab.waitForTimeout(300)
    const { frames, shift } = await recorded(tab)
    expectNoFlash(frames)
    const shown = frames.find((frame) => frame.page > 0)
    expect(shown.time).toBeGreaterThan(3600)
    expect(frames.at(-1).page).toBe(1)
    expect(shift).toBe(0)
  }
  for (const tab of [never, failed]) {
    await tab.waitForFunction(() => window.frames_?.at(-1)?.time > 4000, null, { timeout: 15000 })
    const { frames } = await recorded(tab)
    expectNoFlash(frames)
    const parsed = frames.filter((frame) => !emptyBody(frame))
    expect(parsed.length).toBeGreaterThan(0)
    expect(parsed.every((frame) => frame.page === 0 && frame.splash === 1)).toBe(true)
  }
  await Promise.all([late, lateNoMotion, never, failed].map((tab) => tab.close()))
})

// The theme of the root and the color of its base-200: the theme of a page as the visitor sees it.
const shownTheme = (page) =>
  page.evaluate(() => ({
    theme: document.documentElement.dataset.theme,
    background: getComputedStyle(document.documentElement).getPropertyValue("--color-base-200").trim(),
  }))

// --color-base-200 of each theme (assets/css/app.css).
const base200 = { dark: "#000000", light: "#f3f5f7" }

// conductor#364, scenario 1: the landing page has the theme switch of the top bar (theme_switch/1), and a press changes
// the page between light and dark.
test("the theme switch changes the theme", async ({ page }) => {
  await open(page)
  expect(await shownTheme(page)).toEqual({ theme: "dark", background: base200.dark })
  const press = (theme) => page.locator(`#top-bar button[data-phx-theme="${theme}"]`).click()

  await press("light")
  await expect(page.locator("html")).toHaveAttribute("data-theme", "light")
  expect(await shownTheme(page)).toEqual({ theme: "light", background: base200.light })

  await press("dark")
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark")
  expect(await shownTheme(page)).toEqual({ theme: "dark", background: base200.dark })
})

// conductor#364, scenario 1: the Owner approves the landing page in light and dark by these pictures, the baselines
// baselines/landing-<theme>-<width>.png. Each comes from the browser and the fonts of flake.nix (designs/README.md, "The
// visual test"). A visitor who chose no theme gets the system's, so each picture comes from a system of that theme.
test("the page matches its baseline", async ({ page, browser }) => {
  test.skip(reduced() !== "reduce", "the pictures are taken with motion stopped")
  const viewport = page.viewportSize()
  for (const colorScheme of ["dark", "light"]) {
    const context = await browser.newContext({ viewport, colorScheme, reducedMotion: "reduce" })
    const tab = await context.newPage()
    await open(tab)
    await expect.soft(tab).toHaveScreenshot(`landing-${colorScheme}-${viewport.width}.png`, { fullPage: true })
    await context.close()
  }
})

// conductor#375, scenario 1: each Docs link of the landing page opens the README page of the Docs in a new tab, and
// neither page shows a console error, such as a file or an inline script that the content security policy blocks.
test("the Docs links open the README page", async ({ page, context }) => {
  const errors = []
  context.on("weberror", (error) => errors.push(`script: ${error.error().message}`))
  context.on("console", (message) => message.type() === "error" && errors.push(`console: ${message.text()}`))
  context.on("requestfailed", (request) => errors.push(`failed: ${request.url()} ${request.failure()?.errorText}`))
  context.on("response", (response) => response.status() >= 400 && errors.push(`${response.status()}: ${response.url()}`))
  await open(page)
  const links = page.locator('a[href^="/docs"]')
  expect(await links.count()).toBeGreaterThanOrEqual(2)
  for (const link of await links.all()) {
    await link.scrollIntoViewIfNeeded()
    const [docs] = await Promise.all([context.waitForEvent("page"), link.click()])
    await docs.waitForURL((url) => url.pathname === "/docs/readme.html")
    await docs.waitForLoadState("load")
    await expect(docs.locator("h1").first()).toBeVisible()
    await docs.close()
  }
  expect(errors).toEqual([])
})

// conductor#364, scenario 2: a visitor who chose no theme gets the system's theme on each page, the dark one on a dark
// system. The light system proves that the page follows the system and does not always start dark.
test("a new visitor gets the system theme", async ({ browser, page }) => {
  for (const colorScheme of ["dark", "light"]) {
    const context = await browser.newContext({ viewport: page.viewportSize(), colorScheme })
    const tab = await context.newPage()
    for (const path of ["/", "/landing", "/progress", "/controls"]) {
      await tab.goto(new URL(path, landing).href)
      await tab.waitForLoadState("load")
      expect(await shownTheme(tab), `${path} on a ${colorScheme} system`).toEqual({
        theme: colorScheme,
        background: base200[colorScheme],
      })
      // Each page has the theme switch.
      await expect(tab.locator(`#top-bar button[data-phx-theme]`).filter({ visible: true })).toHaveCount(1)
    }
    await context.close()
  }
})

// conductor#364, scenario 3: in the light theme, each pixel behind the subtitle has a contrast of at least 4.5 to 1
// with the subtitle's text color (WCAG 2 relative luminance). The test hides the text, takes a picture of each line box
// of the subtitle, and reads its pixels in a blank tab.
test("the subtitle reads in light mode", async ({ page, browser }) => {
  await page.emulateMedia({ colorScheme: "light" })
  await open(page)
  expect(await shownTheme(page)).toEqual({ theme: "light", background: base200.light })
  // With motion, the still picture has faded into the motion first.
  if (reduced() !== "reduce") await page.waitForFunction(() => document.querySelector(".study-scene[data-live]"))
  await page.waitForTimeout(1500)

  const subtitle = page.locator("#hero-subtitle")
  const { color, boxes } = await subtitle.evaluate((el) => {
    // The line boxes of the words themselves: a span of the subtitle is a block at 390 px, wider than its words.
    const words = document.createTreeWalker(el, NodeFilter.SHOW_TEXT)
    const boxes = []
    for (let node = words.nextNode(); node; node = words.nextNode()) {
      const range = document.createRange()
      range.selectNodeContents(node)
      for (const box of range.getClientRects()) {
        if (box.width > 0 && box.height > 0)
          boxes.push({ x: box.x + window.scrollX, y: box.y + window.scrollY, width: box.width, height: box.height })
      }
    }
    const color = getComputedStyle(el).color
    el.style.visibility = "hidden"
    return { color, boxes }
  })
  expect(boxes.length).toBeGreaterThan(0)
  const pictures = []
  for (const clip of boxes) pictures.push((await page.screenshot({ clip, animations: "disabled" })).toString("base64"))

  const blank = await browser.newPage()
  const worst = await blank.evaluate(
    async ({ color, pictures }) => {
      const channel = (value) => {
        const c = value / 255
        return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
      }
      const luminance = (r, g, b) => 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
      const [r, g, b] = color.match(/\d+(\.\d+)?/g).map(Number)
      const text = luminance(r, g, b)
      let worst = Infinity
      for (const picture of pictures) {
        const image = new Image()
        image.src = `data:image/png;base64,${picture}`
        await image.decode()
        const canvas = new OffscreenCanvas(image.width, image.height)
        const context = canvas.getContext("2d")
        context.drawImage(image, 0, 0)
        const { data } = context.getImageData(0, 0, image.width, image.height)
        for (let i = 0; i < data.length; i += 4) {
          const behind = luminance(data[i], data[i + 1], data[i + 2])
          const ratio = (Math.max(text, behind) + 0.05) / (Math.min(text, behind) + 0.05)
          worst = Math.min(worst, ratio)
        }
      }
      return worst
    },
    { color, pictures },
  )
  await blank.close()
  expect(worst, "the lowest contrast of the subtitle").toBeGreaterThanOrEqual(4.5)
})

// conductor#364, scenario 4: the rows of "Use the Tools You Already Love" show no icon, and nothing in the section moves.
// Each row of the section holds only its role and its tool: no svg, img or element with "icon" in its class, and no
// background image. Over 2.5 s, no animation runs in the section, and each element keeps its markup, place and look.
test("the tools section shows no icons", async ({ page }) => {
  await open(page)
  const section = page.locator("section:has(#tools)")
  await section.scrollIntoViewIfNeeded()
  await page.waitForTimeout(500)
  const rows = section.locator("dl > div")
  await expect(rows).toHaveCount(5)
  const icons = await rows.evaluateAll((all) =>
    all.flatMap((row) =>
      [row, ...row.querySelectorAll("*")]
        .filter(
          (part) =>
            part.matches("svg, img, picture, canvas, [class*='icon']") ||
            getComputedStyle(part).backgroundImage.includes("url(") ||
            !["none", "normal", ""].includes(getComputedStyle(part, "::before").content),
        )
        .map((part) => part.outerHTML),
    ),
  )
  expect(icons, "the icons of the rows").toEqual([])
  const look = () =>
    section.evaluate((el) => ({
      animations: el.getAnimations({ subtree: true }).filter((animation) => animation.playState === "running").length,
      markup: el.outerHTML,
      parts: [...el.querySelectorAll("*")].map((part) => {
        const box = part.getBoundingClientRect()
        const style = getComputedStyle(part)
        return `${box.x} ${box.y} ${box.width} ${box.height} ${style.transform} ${style.opacity} ${style.visibility}`
      }),
    }))
  const before = await look()
  expect(before.animations).toBe(0)
  await page.waitForTimeout(2500)
  expect(await look()).toEqual(before)
})

// conductor#364, scenario 5: past the hero, a heading states the promise of Conductor. It is the first heading after the
// hero's headline, and the section "The Agent Stopped at 12:56 AM..." comes after it.
test("a heading under the hero states the promise", async ({ page }) => {
  await open(page)
  const promise = page.locator("main h2", { hasText: "Conductor helps your agents finish the job." })
  await promise.scrollIntoViewIfNeeded()
  await expect(promise).toBeVisible()
  await expect(promise).toHaveText("Conductor helps your agents finish the job.")
  const headings = (await page.locator("main h1, main h2").allTextContents()).map((text) => text.trim())
  const at = headings.indexOf("Conductor helps your agents finish the job.")
  expect(at, "the promise follows the hero's headline").toBe(1)
  expect(headings[0]).toMatch(/That thing you wanted built\?/)
  expect(headings[at + 1]).toMatch(/^“The Agent Stopped at 12:56 AM\.\.\.”/)
})
