// Makes the share image, priv/static/images/share.png (conductor#420): the picture of the preview card that a chat app
// shows for a link to conductor.dendral.net. It opens its source, priv/static/images/share.svg, which loads Inter from
// /fonts and the hero picture, at 1200 x 630, the size that chat apps show, and saves a screenshot of it as a PNG.
// test/features/conductor_420_test.exs checks the size of the PNG and that it stays under 300 KB, as WhatsApp drops a
// bigger picture.
//
// It makes an asset, not a baseline: `make baselines` does not run it, and no test compares share.png with a saved
// picture. The Owner approves share.png by eye in the pull request (conductor#420). Run it again after each change to
// share.svg or to the hero picture, look at the new share.png, and commit both files.
//
// It runs only in the Chromium and the fonts that flake.nix pins (conductor#406), so each run draws the same pixels.
// Run from the repo root: `nix develop --command bash -c 'cd test/visual && node share_image.mjs'`.
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { launch, pinned, serve } from "./serve.mjs"

const target = join(fileURLToPath(new URL(".", import.meta.url)), "../../priv/static/images/share.png")

pinned()
const { origin, close } = await serve()
const browser = await launch()
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 })
  await page.route("**/*", (route) => (route.request().url().startsWith(origin) ? route.continue() : route.abort()))
  await page.goto(`${origin}/images/share.svg`)
  await page.evaluate(() => document.fonts.ready)
  // The hero picture behind the text.
  await page.waitForFunction(() => [...document.images].every((image) => image.complete))
  await page.screenshot({ path: target, type: "png" })
  console.log(`wrote ${target}`)
} finally {
  await browser.close()
  close()
}
