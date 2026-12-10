// Makes the share image, priv/static/images/share.png (conductor#420): the picture of the preview card that a chat app
// shows for a link to conductor.dendral.net. It opens its source, priv/static/images/share.svg, which loads Inter from
// /fonts, at 1200 x 630, the size that chat apps show, and saves a screenshot of it as a PNG.
// test/features/conductor_420_test.exs checks the size of the PNG and that it stays under 300 KB, as WhatsApp drops a
// bigger picture. The background is flat: a soft gradient would make the PNG too big.
//
// Run from the repo root: `(cd test/visual && node share_image.mjs)`.
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { launch, serve } from "./serve.mjs"

const target = join(fileURLToPath(new URL(".", import.meta.url)), "../../priv/static/images/share.png")

const { origin, close } = await serve()
const browser = await launch()
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 })
  await page.route("**/*", (route) => (route.request().url().startsWith(origin) ? route.continue() : route.abort()))
  await page.goto(`${origin}/images/share.svg`)
  await page.evaluate(() => document.fonts.ready)
  await page.screenshot({ path: target, type: "png" })
  console.log(`wrote ${target}`)
} finally {
  await browser.close()
  close()
}
