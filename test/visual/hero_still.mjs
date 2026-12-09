// Makes the still picture of the hero, priv/static/images/hero-first-frame.webp (conductor#387): a capture of the first
// frame of the motion, in its graphite look. The page shows it only when the motion cannot run.
//
// It opens the landing design (designs/landing.html) at 1536 x 1024, the size of the picture, with motion allowed and
// with no animation frame, so the motion draws only its first frame (time 0). It fits the scene to the window, so the
// motion draws that frame at the picture's size, then lays the lens pass over the sculpture and saves both as one WebP
// picture. The picture keeps the alpha of the canvases, so it shows on the dark and the light theme as the motion does.
// One picture serves both looks: landing.spec.mjs ("the still picture is the first frame of the motion in each look")
// checks it against the motion's first frame in the light and the graphite theme.
//
// Run from the repo root: `mix tailwind designs && (cd test/visual && node hero_still.mjs)`.
import { writeFile } from "node:fs/promises"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { launch, serve } from "./serve.mjs"

const width = 1536
const height = 1024
const target = join(fileURLToPath(new URL(".", import.meta.url)), "../../priv/static/images/hero-first-frame.webp")

const { origin, close } = await serve()
const browser = await launch()
try {
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1, reducedMotion: "no-preference" })
  await page.route("**/*", (route) => (route.request().url().startsWith(origin) ? route.continue() : route.abort()))
  // No animation frame: the motion draws its first frame on start and on each resize, and never a later one.
  await page.addInitScript(() => { window.requestAnimationFrame = () => 0 })
  await page.goto(`${origin}/landing.html?state=page&theme=dark&shot`)
  await page.waitForFunction(() => document.querySelector(".study-scene[data-live]"))
  const data = await page.evaluate(async ([width, height]) => {
    const scene = document.querySelector(".study-scene")
    scene.style.cssText = `position: fixed; inset: 0; width: ${width}px; height: ${height}px; z-index: 100`
    const [sculpture, lens] = scene.querySelectorAll("canvas")
    // The resize draws the first frame again at the picture's size.
    await new Promise((done) => {
      const sized = () => (sculpture.width === width ? done() : setTimeout(sized, 20))
      sized()
    })
    await new Promise((done) => setTimeout(done, 200))
    const picture = document.createElement("canvas")
    picture.width = width
    picture.height = height
    const context = picture.getContext("2d")
    context.drawImage(sculpture, 0, 0, width, height)
    if (lens.width > 0) context.drawImage(lens, 0, 0, width, height)
    return picture.toDataURL("image/webp", 0.9)
  }, [width, height])
  await writeFile(target, Buffer.from(data.replace(/^data:image\/webp;base64,/, ""), "base64"))
  console.log(`wrote ${target}`)
} finally {
  await browser.close()
  close()
}
