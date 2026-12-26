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
// And test/features/conductor_656_test.exs runs the tests of conductor#656:
//   "the promise links to its three parts"         A visitor reads the promise and its three parts
//   "the pictures move"                            The pictures move
//   "no picture moves under reduced motion"        The browser asks for reduced motion
//   "each text past the hero reads in both themes" The visitor switches the theme
//   "the page has no sideways scroll"              The page fits a phone
// And test/features/conductor_708_test.exs runs the tests of conductor#708:
//   "the page says the promises in the Owner's words"  A visitor reads the promises
//   "the steps come first and each block names what the visitor gets"  A visitor reads how easy it is
//   "Learn more leads to the promise"              A visitor wants to learn more
//   "the hero has the same space above and below its words"  The Success Criterion of the hero's two spaces
// And test/features/conductor_721_test.exs runs the tests of conductor#721:
//   "the lines of the light theme are visible"     The lines of the light theme are visible
//   "an outline button has the border of its text" An outline button has a border in the color of its text
//   "the hero reads while its picture moves"       The hero reads well while its picture moves, in light and dark
// And test/features/conductor_716_test.exs runs the tests of conductor#716:
//   "the promises stand beside the Lane cards on a desktop"  A visitor on a desktop sees the promises beside the Lane cards
//   "the intro stacks in one column on a phone"    A visitor on a phone sees the same page as before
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

// The page opens with reduced motion, in the projects landing-*: the hero stands still, as Chromium draws its motion
// slowly on a CPU (conductor#774). A test that needs a browser that allows motion says so with this tag, and runs in the
// projects landing-motion-* too: a test of the hero's motion, or a check that proves nothing on a still page, such as
// "nothing moves".
const motion = { tag: "@motion" }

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

test("the page shows no console error", motion, async ({ page }) => {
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
    /Your agents do the work\. Conductor makes sure they\.\.\./,
    "Finish the job",
    "Your way",
    "Without breaking everything",
    "It's easy to use",
    /What Are You Waiting For/,
  ])
  expect(await page.screenshot({ fullPage: true })).toMatchSnapshot("landing.png")
})

// conductor#387: the hero of the landing page (the default) or of the start page (url). From the first frame, each
// frame records the opacity of the page (of the scene on the start page, which has no splash), the splash, Inter, and
// what the scene shows: the motion (data-live), the still picture (data-still), a canvas, the picture. `fail` makes
// the motion fail in a browser that runs it: "error" answers app.js with a script that throws, so no motion starts and
// the 3-second limit picks the still picture; "context" gives the canvases no 2D context, so the motion fails at once.
// The built site links app.js by its digest (conductor#712), so the route takes that address too.
async function openHero(page, { url = landing, fail } = {}) {
  const requests = []
  page.on("request", (request) => requests.push(new URL(request.url()).pathname))
  if (fail === "error")
    await page.route(/\/assets\/js\/app(-[0-9a-f]{32})?\.js/, (route) =>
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

test("the page fades in on the motion", motion, async ({ page }) => {
  test.skip(reduced() !== "no-preference", "a browser that runs the motion")
  await fadesInOnMotion(page, landing)
})

test("the page fades in on the still picture", motion, async ({ browser, page }) => {
  test.setTimeout(60000)
  await fadesInOnStill(browser, page, landing)
})

// conductor#387: the still picture is a capture of the motion's first frame, in the light and in the graphite (dark)
// look. One picture serves both: the motion reads no theme, and the picture keeps the alpha of the canvases, so the
// page lays the same pixels over the background of each theme. In each theme the landing page opens at the size of the
// picture with no animation frame, so the motion draws only its first frame, as test/visual/hero_still.mjs captures
// it. The canvases, laid one over the other, then match the decoded picture in each pixel, within the loss of WebP.
test("the still picture is the first frame of the motion in each look", motion, async ({ browser }) => {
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
test("the start page opens on the motion", motion, async ({ page }) => {
  test.skip(reduced() !== "no-preference", "a browser that runs the motion")
  await fadesInOnMotion(page, startPage())
  await joined(page)
  expect(await page.locator(".study-scene").evaluate((scene) => scene.hasAttribute("data-live"))).toBe(true)
  await expect(page.locator(".study-scene canvas").first()).toHaveCSS("visibility", "visible")
})

test("the start page opens on the still picture", motion, async ({ browser, page }) => {
  test.setTimeout(60000)
  await fadesInOnStill(browser, page, startPage(), async (tab) => {
    await joined(tab)
    expect(await tab.locator(".study-scene").evaluate((scene) => scene.hasAttribute("data-still"))).toBe(true)
    await expect(tab.locator(".study-scene img")).toHaveCSS("visibility", "visible")
  })
})

test("the motion stops under reduced motion", motion, async ({ page }) => {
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
    // only motion on the first screen (conductor#364), and a slow browser draws it at a few frames a second.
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

test("nothing flashes while the page loads", motion, async ({ page }) => {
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
test("the subtitle reads in light mode", motion, async ({ page, browser }) => {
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

// conductor#364, scenario 4: the rows of "Make it yours" (conductor#656), the default tools, show no icon, and nothing in the block
// moves. Each row of the block holds only its role and its tool: no svg, img or element with "icon" in its class, and no
// background image. Over 2.5 s, no animation runs in the section, and each element keeps its markup, place and look.
test("the tools section shows no icons", motion, async ({ page }) => {
  await open(page)
  const section = page.locator("#tools")
  await section.scrollIntoViewIfNeeded()
  await page.waitForTimeout(500)
  const rows = section.locator("dl > div")
  await expect(rows).toHaveCount(3)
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
// hero's headline, and the section "Finish the job" comes after it (conductor#656).
test("a heading under the hero states the promise", async ({ page }) => {
  await open(page)
  const promise = page.locator("#landing-intro")
  await promise.scrollIntoViewIfNeeded()
  await expect(promise).toBeVisible()
  await expect(promise).toHaveText("Your agents do the work. Conductor makes sure they...")
  const headings = page.locator("main h1, main h2")
  await expect(headings.nth(0)).toContainText("That thing you wanted built?")
  await expect(headings.nth(1)).toHaveId("landing-intro")
  await expect(headings.nth(2)).toHaveText("Finish the job")
})

// conductor#656, scenario 1: the three links under the promise name its three parts, and a press on each one shows
// the section of the same name. The sections come in the order of the links.
test("the promise links to its three parts", motion, async ({ page }) => {
  await open(page)
  await expect(page.locator("#landing-intro")).toHaveText("Your agents do the work. Conductor makes sure they...")
  const parts = ["Finish the job", "Your way", "Without breaking everything"]
  const links = page.locator("#landing-promise a")
  // The arrow of a link is a picture of the way down, not a word of its name.
  expect(await links.evaluateAll((all) => all.map((link) => link.firstChild.textContent.trim()))).toEqual(parts)
  await expect(page.locator("#landing-intro + #landing-promise")).toHaveCount(1)

  const follow = async (link, name) => {
    await link.click()
    const section = page.locator(await link.getAttribute("href"))
    await expect(section.locator("h2")).toHaveText(name)
    await expect(section.locator("h2")).toBeInViewport({ ratio: 1 })
    // The top bar (80 px) covers no part of the section.
    await expect.poll(() => section.evaluate((el) => Math.round(el.getBoundingClientRect().top))).toBe(80)
  }
  // A press glides to its section only in a browser that allows motion. Under reduced motion the page is there in the
  // same frame as the press: the rule "The motion of a page stops when the browser asks for reduced motion".
  const jump = await links.last().evaluate((link) => {
    const top = () => Math.round(document.querySelector(link.getAttribute("href")).getBoundingClientRect().top)
    link.click()
    return top()
  })
  if (reduced() === "reduce") expect(jump, "the jump is instant").toBe(80)
  else expect(jump, "the page glides").toBeGreaterThan(80)
  const tops = []
  for (const [i, name] of parts.entries()) {
    await follow(links.nth(i), name)
    tops.push(await page.evaluate(() => window.scrollY))
  }
  expect(tops).toEqual([...tops].sort((a, b) => a - b))
})

// conductor#708, scenario 1: the words of the page as a visitor reads them, with each run of white space as one space.
test("the page says the promises in the Owner's words", async ({ page }) => {
  await open(page)
  await expect(page.locator("#hero-subtitle")).toHaveText("Leave your agents working. Come back to live code.")
  await expect(page.locator("#landing-intro")).toHaveText("Your agents do the work. Conductor makes sure they...")
  const main = page.locator("main")
  for (const text of [
    "It watches from outside, wakes the agent up, and gets it back on track.",
    "It takes each task all the way to live code.",
    "You told the agent twice.",
    "Conductor enforces your rules. It checks each command the agent calls, and refuses the ones that break your rules.",
    "Your decisions outlast the agent. Conductor has each pull request reviewed against your written rules before it merges. So the next agent follows them too.",
    "Every agent gets its own Linux user and its own copy of your repo. So your agent stays contained and out of your sensitive files.",
    "Run many agents at once. Conductor makes sure each one works only on its own Card.",
  ])
    await expect(main).toContainText(text)
  await expect(main).not.toContainText("The agent can't talk its way past.")
})

// conductor#708, scenario 2: the steps follow the heading of the section with no heading of their own, at its left edge
// and in its full width. The graph and the list of tools each stand beside a heading that names what the visitor gets.
test("the steps come first and each block names what the visitor gets", async ({ page }) => {
  await open(page)
  const easy = page.locator("#easy")
  await expect(easy.locator("h2, h3")).toHaveText(["It's easy to use", "See everything", "Make it yours"])
  await expect(easy.locator("> :nth-child(2)")).toHaveId("steps")
  const box = (locator) => locator.evaluate((el) => { const { x, width } = el.getBoundingClientRect(); return { x, width } })
  expect(await box(page.locator("#steps"))).toEqual(await box(easy))

  const step = page.locator("#steps > li").filter({ has: page.locator("s", { hasText: "Review the pull request." }) })
  await expect(step.locator("p")).toHaveText([
    "Do nothing.",
    "Conductor's agent reviewer checks the pull request against the Card and your rules and merges it.",
  ])
  const beside = (content) => easy.locator("> div").filter({ has: page.locator(content) }).locator("h3")
  await expect(beside("[role=img]")).toHaveText("See everything")
  await expect(beside("dl")).toHaveText("Make it yours")
})

// conductor#708, scenario 3: "Learn more" shows the promise that opens the page, 16 px below the header.
test("Learn more leads to the promise", async ({ page }) => {
  await open(page)
  await page.getByRole("link", { name: "Learn more" }).click()
  const promise = page.locator("#landing-intro")
  const gap = () =>
    promise.evaluate((el) => Math.round(el.getBoundingClientRect().top - document.getElementById("top-bar").getBoundingClientRect().bottom))
  await expect.poll(gap).toBe(16)
  await expect(promise).toContainText("Your agents do the work.")
  await expect(promise).toBeInViewport({ ratio: 1 })
})

// conductor#708: the space from the header to the title equals the space from the last button to the promise, so the hero
// looks balanced. The heights are those of the Card's measure: a phone of 390 x 760 and a desktop of 1440 x 900.
test("the hero has the same space above and below its words", async ({ page }) => {
  const { width } = page.viewportSize()
  await page.setViewportSize({ width, height: width < 640 ? 760 : 900 })
  await open(page)
  const { above, below } = await page.evaluate(() => {
    const box = (selector) => document.querySelector(selector).getBoundingClientRect()
    return {
      above: box("main h1").top - box("#top-bar").bottom,
      below: box("#landing-intro").top - box("#hero-docs").bottom,
    }
  })
  expect(Math.abs(above - below), `${above} px above and ${below} px below`).toBeLessThanOrEqual(2)
})

// conductor#716: the boxes of the intro's title, its three promises and its Lane cards, and the lines of the title.
const intro = (page) =>
  page.evaluate(() => {
    const box = (el) => {
      const { top, bottom, left, right, width, height } = el.getBoundingClientRect()
      return { top, bottom, left, right, width, height }
    }
    const title = document.getElementById("landing-intro")
    return {
      title: box(title),
      lines: Math.round(title.getBoundingClientRect().height / parseFloat(getComputedStyle(title).lineHeight)),
      promises: box(document.getElementById("landing-promise")),
      rows: [...document.querySelectorAll("#landing-promise > li")].map((row) => ({ row: box(row), link: box(row.querySelector("a")) })),
      deck: box(document.querySelector("[data-lane-deck]")),
    }
  })

// conductor#716, scenario 1: the title takes two lines above both columns, and the promises fill the height of the Lane
// cards in equal rows. 1024 px is the narrowest window with two columns; the sizes of the title and the columns are
// those of the approved mockup.
test("the promises stand beside the Lane cards on a desktop", async ({ page }) => {
  test.skip(page.viewportSize().width < 1024, "a desktop")
  await open(page)
  await page.locator("#landing-intro").scrollIntoViewIfNeeded()
  for (const [width, title, column] of [[1024, 928, 432], [1200, 1104, 520], [1440, 1184, 560]]) {
    await page.setViewportSize({ width, height: 900 })
    const at = await intro(page)
    const near = (actual, expected, what) =>
      expect(Math.abs(actual - expected), `${what} at ${width} px: ${actual}, not ${expected}`).toBeLessThanOrEqual(1)
    expect(at.lines, `the lines of the title at ${width} px`).toBe(2)
    near(at.title.width, title, "the width of the title")
    near(at.title.height, 132, "the height of the title")
    near(at.promises.top - at.title.bottom, 40, "the space under the title")
    near(at.promises.top, at.deck.top, "the top of the promises")
    near(at.promises.bottom, at.deck.bottom, "the bottom of the promises")
    near(at.deck.height, 230, "the height of the Lane cards")
    near(at.promises.width, column, "the width of the promises")
    near(at.deck.width, column, "the width of the Lane cards")
    expect(at.deck.left, "the Lane cards stand beside the promises").toBeGreaterThan(at.promises.right)
    expect(at.rows).toHaveLength(3)
    for (const { row, link } of at.rows) {
      near(row.height, at.promises.height / 3, "the height of a row")
      near((link.top + link.bottom) / 2, (row.top + row.bottom) / 2, "the middle of a promise")
    }
  }
})

// conductor#716, scenario 2: on a phone the title, the promises and the Lane cards stack, with the spaces they had
// before. "the page has no sideways scroll" checks the width of the page.
test("the intro stacks in one column on a phone", async ({ page }) => {
  test.skip(page.viewportSize().width >= 1024, "a phone")
  await open(page)
  await page.locator("#landing-intro").scrollIntoViewIfNeeded()
  const { title, promises, deck } = await intro(page)
  expect(Math.round(promises.top - title.bottom), "from the title to the promises").toBe(20)
  expect(Math.round(deck.top - promises.bottom), "from the promises to the Lane cards").toBe(40)
  for (const part of [promises, deck]) {
    expect(part.left).toBe(title.left)
    expect(part.width).toBe(title.width)
  }
  expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBe(0)
})

// conductor#656: what the deck of Lane cards and the steps show now. The front card stands at slot 3.
const pictures = (page) =>
  page.evaluate(() => ({
    deck: [...document.querySelectorAll("[data-lane-deck] > *")].map((lane) => ({
      number: lane.querySelector("span").textContent.trim(),
      slot: lane.dataset.slot ?? null,
      word: lane.querySelector(".status-pill").textContent.trim(),
      top: lane.getBoundingClientRect().top - lane.parentElement.getBoundingClientRect().top,
      opacity: getComputedStyle(lane).opacity,
    })),
    lines: [...document.querySelectorAll(".old-step")].map((old) => getComputedStyle(old).backgroundSize),
    fresh: [...document.querySelectorAll(".new-step")].map((step) => Number(getComputedStyle(step).opacity)),
  }))
const lines = { drawn: Array(3).fill("100% 2px"), waiting: Array(3).fill("0px 2px") }

// conductor#656, scenario 2: each change of the deck records the front Lane card and its pill, and the slide of the card
// that leaves. A busy CI runner draws too few frames to show a slide, so the test does not sample the frames: it moves
// each slide to its start and its end, and reads the place there. The second front card walks from Working to Merged.
// Nothing beside the pictures moves: the layout shift stays 0. The deck stops while it is off the screen, and while the
// tab is hidden.
test("the pictures move", motion, async ({ page }) => {
  test.skip(reduced() !== "no-preference", "a browser that runs the motion")
  test.setTimeout(60000)
  await page.addInitScript(() => {
    window.shift_ = 0
    new PerformanceObserver((list) => list.getEntries().forEach((entry) => { window.shift_ += entry.value }))
      .observe({ type: "layout-shift", buffered: true })
  })
  await open(page)
  expect((await pictures(page)).lines).toEqual(lines.waiting)

  const deck = page.locator("[data-lane-deck]")
  await deck.evaluate((el) => {
    window.walk_ = []
    window.leaving_ = []
    const top = (lane) => lane.getBoundingClientRect().top - el.getBoundingClientRect().top
    // The place of a Lane card at the start and at the end of its slide, which then plays on from its start.
    const slide = (lane) => {
      const moves = lane.getAnimations().filter((move) => move.transitionProperty === "transform")
      const at = (part) => {
        for (const move of moves) move.currentTime = part * move.effect.getComputedTiming().duration
        return Math.round(top(lane))
      }
      const places = { from: at(0), to: at(0.999) }
      at(0)
      return places
    }
    const record = () => {
      const front = el.querySelector("[data-slot='3']")
      const now = `${front.querySelector("span").textContent.trim()} ${front.querySelector(".status-pill").textContent.trim()}`
      if (window.walk_.at(-1) === now) return
      window.walk_.push(now)
      // A new front card starts at Working. A slow browser can show its next state while the old card still leaves.
      const gone = now.endsWith(" Working") && el.querySelector("[data-gone]")
      if (gone) window.leaving_.push({ gone: slide(gone), front: slide(front) })
      // The deck goes on while a slow browser answers the test, so the record ends by itself.
      if (now === "#23 Working") changes.disconnect()
    }
    const changes = new MutationObserver(record)
    record()
    changes.observe(el, { subtree: true, childList: true, attributes: true, characterData: true })
    el.scrollIntoView({ block: "center", behavior: "instant" })
  })
  await page.waitForFunction(() => window.walk_.includes("#23 Working"), null, { timeout: 30000 })
  const { walk, leaving } = await page.evaluate(() => ({ walk: window.walk_, leaving: window.leaving_ }))
  expect(walk).toEqual([
    ...["CI", "Queued", "Merging", "Merged"].map((word) => `#21 ${word}`),
    ...["Working", "CI", "Queued", "Merging", "Merged"].map((word) => `#22 ${word}`),
    "#23 Working",
  ])
  // The front card slides down from its place, 108 px, while the next one slides from 72 px into that place.
  expect(leaving).toEqual(Array(2).fill({ gone: { from: 108, to: 270 }, front: { from: 72, to: 108 } }))
  await expect.poll(async () => (await pictures(page)).deck.find((lane) => lane.slot === "3").top).toBe(108)

  // The steps: each line draws itself once the steps show, in the accent.
  const steps = page.locator("#steps")
  await steps.evaluate((el) => el.scrollIntoView({ block: "center", behavior: "instant" }))
  await expect.poll(async () => (await pictures(page)).lines, { timeout: 10000 }).toEqual(lines.drawn)
  await expect.poll(async () => Math.min(...(await pictures(page)).fresh), { timeout: 10000 }).toBe(1)
  const colors = await steps.evaluate((el) => {
    const accent = document.createElement("i")
    accent.className = "text-accent"
    el.append(accent)
    const color = getComputedStyle(accent).color
    accent.remove()
    return { accent: color, lines: [...el.querySelectorAll(".old-step")].map((old) => getComputedStyle(old).backgroundImage) }
  })
  for (const line of colors.lines) expect(line).toBe(`linear-gradient(${colors.accent}, ${colors.accent})`)

  // The deck is off the screen now, so it stands still; then it is back on the screen of a hidden tab.
  const stands = async (why) => {
    await page.waitForTimeout(1000)
    const before = (await pictures(page)).deck
    await page.waitForTimeout(3000)
    expect((await pictures(page)).deck, why).toEqual(before)
  }
  await stands("the deck stops off the screen")
  await page.evaluate(() => {
    Object.defineProperty(document, "hidden", { configurable: true, get: () => true })
    document.dispatchEvent(new Event("visibilitychange"))
  })
  await deck.evaluate((el) => el.scrollIntoView({ block: "center", behavior: "instant" }))
  await stands("the deck stops in a hidden tab")
  expect(await page.evaluate(() => window.shift_), "the layout shift of the pictures").toBe(0)
})

// conductor#656, scenario 3: the rule "The motion of a page stops when the browser asks for reduced motion" for the Lane
// cards and the steps. The deck keeps each card, place and word on the screen, each line is drawn from the start, and
// each new step shows in full.
test("no picture moves under reduced motion", async ({ page }) => {
  await open(page)
  const first = await pictures(page)
  expect(first.lines).toEqual(lines.drawn)
  expect(first.fresh.every((opacity) => opacity === 1)).toBe(true)
  expect(first.deck.map((lane) => lane.slot)).toEqual(["3", "2", "1", "0", null, null])
  for (const part of ["[data-lane-deck]", "#steps"]) {
    await page.locator(part).evaluate((el) => el.scrollIntoView({ block: "center", behavior: "instant" }))
    await page.waitForTimeout(3000)
    expect(await pictures(page), `${part} stands still`).toEqual(first)
    expect(await page.evaluate(() => document.getAnimations().length)).toBe(0)
  }
})

// conductor#656, scenario 4: the theme switch changes each section and each picture. In each theme, each text past the
// hero has a contrast of at least 4.5 to 1 with each pixel behind it (WCAG 2 relative luminance). The lights drift behind
// the page, so the test reads each text at each half screen of the scroll, with the lights at the start, the middle and
// the end of their drift. It hides the words, and the line through an old step, which crosses its words. The hero stays
// as it was, so its text is out of the scope of the Card.
test("each text past the hero reads in both themes", async ({ page, browser }) => {
  test.setTimeout(180000)
  await open(page)
  const blank = await browser.newPage()
  const looks = {}
  for (const theme of ["light", "dark"]) {
    await page.locator(`#top-bar button[data-phx-theme="${theme}"]`).click()
    await expect(page.locator("html")).toHaveAttribute("data-theme", theme)
    looks[theme] = await page.locator("main section, [data-picture], [data-lane-deck] > [data-slot], [role=img]").evaluateAll((all) =>
      all.map((el) => [el, ...el.querySelectorAll("*")].map((part) => {
        const style = getComputedStyle(part)
        return `${style.color} ${style.backgroundColor} ${style.borderColor}`
      }).join()),
    )
    const worst = await lowestContrast(page, blank)
    expect(worst.texts, "the test reads the texts of the page").toBeGreaterThan(80)
    expect(worst.ratio, `the lowest contrast in the ${theme} theme: ${worst.text}`).toBeGreaterThanOrEqual(4.5)
  }
  expect(looks.light.length).toBeGreaterThan(10)
  looks.light.forEach((look, i) => expect(look, `part ${i} changes with the theme`).not.toBe(looks.dark[i]))
  await blank.close()
})

// The drift of the lights at the start, the middle and the end: the keyframes `lights` of assets/css/landing.css.
const drifts = ["none", "translate3d(4%, -3%, 0) rotate(8deg) scale(1.06)", "translate3d(-3%, 4%, 0) rotate(-6deg) scale(1)"]

// Puts `css` on top of the page: a stylesheet object, as the content security policy of the page blocks a style element.
const addCss = (page, css) =>
  page.evaluate((css) => {
    const sheet = new CSSStyleSheet()
    sheet.replaceSync(css)
    document.adoptedStyleSheets.push(sheet)
  }, css)

// A picture of the screen with `css` on top of the page.
async function pictureWith(page, css) {
  await addCss(page, css)
  const picture = (await page.screenshot()).toString("base64")
  await page.evaluate(() => { document.adoptedStyleSheets.pop() })
  return picture
}

async function lowestContrast(page, blank) {
  const seen = new Set()
  let worst = { ratio: Infinity }
  const height = await page.evaluate(() => document.documentElement.scrollHeight)
  const { height: screen } = page.viewportSize()
  for (let y = 0; y < height - screen / 2; y += Math.round(screen / 2)) {
    // The line boxes of the words that show at this scroll, each with its color.
    const boxes = await page.evaluate((y) => {
      window.scrollTo({ top: y, behavior: "instant" })
      const boxes = []
      const words = document.createTreeWalker(document.getElementById("main"), NodeFilter.SHOW_TEXT)
      for (let node = words.nextNode(); node; node = words.nextNode()) {
        const el = node.parentElement
        if (!node.textContent.trim() || el.closest(".hero-fade")) continue
        const range = document.createRange()
        range.selectNodeContents(node)
        for (const box of range.getClientRects()) {
          const [x, y] = [box.x + box.width / 2, box.y + box.height / 2]
          // Not a word that another Lane card or the top bar covers, or that is off the screen.
          if (box.width === 0 || box.top < 80 || box.bottom > innerHeight || !el.contains(document.elementFromPoint(x, y))) continue
          boxes.push({ text: node.textContent.trim(), color: getComputedStyle(el).color, x: box.x, y: box.y, width: box.width, height: box.height })
        }
      }
      return boxes
    }, y)
    for (const drift of drifts) {
      const picture = await pictureWith(
        page,
        `#main * { color: transparent !important } .old-step { background: none !important } .lights::before { transform: ${drift} }`,
      )
      const lowest = await blank.evaluate(readContrast, { boxes, picture })
      if (lowest.ratio < worst.ratio) worst = { ...lowest, text: `${lowest.text}, at ${y} px, drift "${drift}"` }
    }
    boxes.forEach((box) => seen.add(box.text))
  }
  return { ...worst, texts: seen.size }
}

// Runs in a blank tab: the lowest contrast of a box's color with a pixel of the picture in that box.
async function readContrast({ boxes, picture }) {
  const channel = (value) => {
    const c = value / 255
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
  }
  const luminance = ([r, g, b]) => 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
  const image = new Image()
  image.src = `data:image/png;base64,${picture}`
  await image.decode()
  const canvas = new OffscreenCanvas(image.width, image.height)
  const context = canvas.getContext("2d", { willReadFrequently: true })
  // The browser gives a theme color in its own notation, so the canvas turns each one into its bytes.
  const bytes = (color) => {
    context.fillStyle = color
    context.fillRect(0, 0, 1, 1)
    return [...context.getImageData(0, 0, 1, 1).data]
  }
  const texts = boxes.map((box) => luminance(bytes(box.color)))
  context.drawImage(image, 0, 0)
  let worst = { ratio: Infinity, text: "" }
  boxes.forEach((box, i) => {
    const { data } = context.getImageData(Math.floor(box.x), Math.floor(box.y), Math.ceil(box.width), Math.ceil(box.height))
    for (let at = 0; at < data.length; at += 4) {
      const behind = luminance([data[at], data[at + 1], data[at + 2]])
      const ratio = (Math.max(texts[i], behind) + 0.05) / (Math.min(texts[i], behind) + 0.05)
      if (ratio < worst.ratio) worst = { ratio, text: box.text }
    }
  })
  return worst
}

// conductor#656, scenario 5: the whole page fits its width. The body hides what overflows, so the test asks the page for
// a sideways scroll, and also looks for a part of the page that reaches past the right edge.
test("the page has no sideways scroll", motion, async ({ page }) => {
  await open(page)
  const { height } = page.viewportSize()
  const whole = await page.evaluate(() => document.documentElement.scrollHeight)
  for (let y = 0; y < whole; y += height) {
    expect(
      await page.evaluate((y) => {
        window.scrollTo({ left: 100, top: y, behavior: "instant" })
        return window.scrollX
      }, y),
      `the page scrolls sideways at ${y} px`,
    ).toBe(0)
  }
  const wide = await page.evaluate(() => {
    const edge = document.documentElement.clientWidth
    return [...document.querySelectorAll("#landing-page *")]
      .filter((el) => !el.closest(".study-scene") && el.getBoundingClientRect().right > edge + 0.5)
      .map((el) => el.outerHTML.slice(0, 120))
  })
  expect(wide, "the parts past the right edge").toEqual([])
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(page.viewportSize().width)
})

// The page in the theme `theme`, as a visitor with that system theme sees it.
async function openIn(page, theme, url = landing) {
  await page.emulateMedia({ colorScheme: theme })
  await open(page, url)
  await expect(page.locator("html")).toHaveAttribute("data-theme", theme)
}

// conductor#721, scenario 1: in the light theme, each line that the browser draws on the landing page and on the Controls
// page has a contrast of at least 3 to 1 against the page and against a card. The dividers at half opacity separate the
// rows of one card and are no edge of a card or a control, so they do not count.
test("the lines of the light theme are visible", async ({ page, browser }) => {
  const blank = await browser.newPage()
  for (const path of ["/landing", "/controls"]) {
    await openIn(page, "light", new URL(path, landing).href)
    const { lines, behind } = await page.evaluate(() => {
      const visible = (el) => el.getClientRects().length > 0
      const edges = [...document.querySelectorAll(".border-line")].filter(visible).map((el) => {
        const style = getComputedStyle(el)
        const side = ["Top", "Right", "Bottom", "Left"].find((side) => parseFloat(style[`border${side}Width`]) > 0)
        return side && style[`border${side}Color`]
      })
      const card = [...document.querySelectorAll(".border-line.bg-base-100")].find(visible)
      return {
        lines: edges.filter(Boolean),
        behind: { page: getComputedStyle(document.documentElement).backgroundColor, card: getComputedStyle(card).backgroundColor },
      }
    })
    expect(lines.length, `the lines of ${path}`).toBeGreaterThan(0)
    for (const [name, color] of Object.entries(behind)) {
      for (const line of new Set(lines)) {
        const ratio = await blank.evaluate(contrastOf, [line, color])
        expect(ratio, `${line} against the ${name} of ${path}`).toBeGreaterThanOrEqual(3)
      }
    }
  }
  await blank.close()
})

// Runs in a blank tab: the contrast of two colors, each in the notation of the browser.
function contrastOf(colors) {
  const context = new OffscreenCanvas(1, 1).getContext("2d")
  const [a, b] = colors.map((color) => {
    context.fillStyle = color
    context.fillRect(0, 0, 1, 1)
    const [red, green, blue] = [...context.getImageData(0, 0, 1, 1).data].map((value) => {
      const c = value / 255
      return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4
    })
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue
  })
  return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
}

// The motion of the hero repeats after its three shots, 36 s (assets/js/landing/hero-motion.js). The test takes over its
// clock, so each run reads the same moments of the whole loop, however slow the browser is.
const loop = 36
const step = 1.5

// The words of the hero cover the most of its picture on a phone, so these tests run at 390 px only.
const movesOnPhone = (page) => reduced() === "no-preference" && page.viewportSize().width === 390

// Before the page loads: once `window.hold_` is set, each animation frame that a script asks for waits in
// `window.held_`.
const holdFrames = (page) =>
  page.addInitScript(() => {
    const ask = window.requestAnimationFrame.bind(window)
    window.requestAnimationFrame = (callback) => {
      if (!window.hold_) return ask(callback)
      window.held_ = callback
      return 0
    }
  })

// Moves the held motion on by `seconds`, in its steps of at most 0.065 s. Only the last step draws: a canvas with no
// width draws nothing.
const moveHero = (page, seconds) =>
  page.evaluate((seconds) => {
    const canvas = document.querySelector("canvas[data-motion]")
    const steps = Math.ceil(seconds / 0.065)
    Object.defineProperty(canvas, "clientWidth", { configurable: true, get: () => 0 })
    for (let i = 1; i <= steps; i += 1) {
      if (i === steps) delete canvas.clientWidth
      window.clock_ = (window.clock_ ?? performance.now()) + 65
      window.held_(window.clock_)
    }
  }, seconds)

// Opens the landing page in `theme` with the motion held, and calls `read` at each moment of the loop.
async function throughTheLoop(page, theme, read) {
  await openIn(page, theme)
  await page.waitForFunction(() => document.querySelector(".study-scene[data-live]"))
  await page.waitForFunction(() => getComputedStyle(document.getElementById("landing-page")).opacity === "1")
  // A button fades to a new color, so without this rule a picture shows a color between the two.
  await addCss(page, "* { transition: none !important }")
  await page.evaluate(() => { window.hold_ = true })
  // Playwright polls with an animation frame of the page by default, which the hold would take.
  await page.waitForFunction(() => window.held_, null, { polling: 50 })
  const pictures = new Set()
  for (let at = 0; at < loop; at += step) {
    pictures.add(await read(at))
    await moveHero(page, step)
  }
  expect(pictures.size, "the picture moves between the moments").toBeGreaterThan(loop / step / 2)
}

// conductor#721, scenario 2: in the light theme, "Read the docs" has the border of its text, and each pixel under that
// border has a contrast of at least 3 to 1 with it while the picture moves.
test("an outline button has the border of its text", motion, async ({ page, browser }) => {
  test.skip(!movesOnPhone(page), "a phone that runs the motion")
  test.setTimeout(120000)
  await holdFrames(page)
  const blank = await browser.newPage()
  let worst = { ratio: Infinity }
  await throughTheLoop(page, "light", async (at) => {
    const { boxes, border, text } = await page.locator("#hero-docs").evaluate((el) => {
      const { borderTopColor: border, color: text, borderTopWidth } = getComputedStyle(el)
      const { x, y, width, height } = el.getBoundingClientRect()
      const line = parseFloat(borderTopWidth)
      const sides = [
        { x, y, width, height: line },
        { x, y: y + height - line, width, height: line },
        { x, y, width: line, height },
        { x: x + width - line, y, width: line, height },
      ]
      return { border, text, boxes: line > 0 ? sides.map((side) => ({ ...side, text: "the border", color: border })) : [] }
    })
    expect(border, "the border has the color of the text").toBe(text)
    expect(boxes).toHaveLength(4)
    const picture = await pictureWith(page, "#hero-docs { border-color: transparent !important; color: transparent !important }")
    const lowest = await blank.evaluate(readContrast, { boxes, picture })
    if (lowest.ratio < worst.ratio) worst = { ...lowest, at }
    return picture
  })
  await blank.close()
  expect(worst.ratio, `the lowest contrast of the border, at ${worst.at} s`).toBeGreaterThanOrEqual(3)
})

// conductor#721, scenario 3: while the picture moves, each pixel behind the headline has a contrast of at least 3 to 1
// with it (large text), and each pixel behind the subtitle 4.5 to 1. No letter has a glow. The dark theme keeps the same
// contrast.
test("the hero reads while its picture moves", motion, async ({ page, browser }) => {
  test.skip(!movesOnPhone(page), "a phone that runs the motion")
  test.setTimeout(180000)
  await holdFrames(page)
  const blank = await browser.newPage()
  const floors = { "#main h1": 3, "#hero-subtitle": 4.5 }
  for (const theme of ["light", "dark"]) {
    const worst = {}
    await throughTheLoop(page, theme, async (at) => {
      const parts = {}
      for (const part of Object.keys(floors)) parts[part] = await page.locator(part).evaluate(heroWords)
      const picture = await pictureWith(page, ".hero-fade * { color: transparent !important }")
      for (const [part, { boxes, glows }] of Object.entries(parts)) {
        expect(glows, `the glows of ${part}`).toEqual([])
        expect(boxes.length).toBeGreaterThan(0)
        const lowest = await blank.evaluate(readContrast, { boxes, picture })
        if (lowest.ratio < (worst[part]?.ratio ?? Infinity)) worst[part] = { ...lowest, at }
      }
      return picture
    })
    for (const [part, floor] of Object.entries(floors)) {
      const { ratio, text, at } = worst[part]
      expect(ratio, `the lowest contrast of "${text}" in the ${theme} theme, at ${at} s`).toBeGreaterThanOrEqual(floor)
    }
  }
  await blank.close()
})

// Runs in the page: the line boxes of the words of a part, each with its color, and each glow around its letters.
function heroWords(part) {
  const boxes = []
  const words = document.createTreeWalker(part, NodeFilter.SHOW_TEXT)
  for (let node = words.nextNode(); node; node = words.nextNode()) {
    if (!node.textContent.trim()) continue
    const range = document.createRange()
    range.selectNodeContents(node)
    const { color } = getComputedStyle(node.parentElement)
    for (const { x, y, width, height } of range.getClientRects())
      if (width > 0) boxes.push({ text: node.textContent.trim(), color, x, y, width, height })
  }
  const glows = [part, ...part.querySelectorAll("*")]
    .map((el) => getComputedStyle(el))
    .flatMap((style) => [style.textShadow, style.filter])
    .filter((value) => value !== "none")
  return { boxes, glows }
}
