// A press on the strip of a Lane card puts that card on top of its stack (conductor#497): the strip dispatches
// `conductor:bring-to-top` on its card (ConductorWeb.LaneComponents.lane_strip/1), and this moves `data-top` to it.
// It is a plain DOM change, not a sticky JS command of LiveView, so the next render of the page draws `data-top` again
// from the card that the page puts on top. app.js imports it; the Storybook loads it as its own file.
//
// The card glides to the top (conductor#569): the listener measures each Lane card, the tray and each panel below
// before the move, and each one slides from its old place in `--t-glide` (FLIP, assets/js/progress_motion.js). The body
// of the new top card and the tray link fade in after 35 % of the glide. With reduced motion, the card is on top at once.
import { after, curve, measure, ms, reduced, slide } from "./progress_motion.js"

window.addEventListener("conductor:bring-to-top", ({ target: card }) => {
  const stack = card.parentElement
  const before = measure([...stack.children, ...after(stack)])

  for (const other of stack.children) other.toggleAttribute("data-top", other === card)

  const duration = ms("--t-glide")
  slide(before, duration, curve("--ease-settle"))
  if (reduced()) return

  const fade = { duration, delay: duration * 0.35, easing: "ease-out", fill: "backwards" }
  const body = card.querySelector(":scope > div")
  const link = stack.parentElement.querySelector("[data-tray] a")
  for (const el of [body, link]) el?.animate([{ opacity: 0 }, { opacity: 1 }], fade)
})
