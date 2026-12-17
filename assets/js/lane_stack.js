// A press on the strip of a Lane card puts that card on top of its stack at once (conductor#497): the strip dispatches
// `conductor:bring-to-top` on its card (ConductorWeb.LaneComponents.lane_strip/1), and this moves `data-top` to it.
// It is a plain DOM change, not a sticky JS command of LiveView, so the next render of the page draws `data-top` again
// from the card that the page puts on top. app.js imports it; the Storybook loads it as its own file.
window.addEventListener("conductor:bring-to-top", ({ target: card }) => {
  for (const other of card.parentElement.children) other.toggleAttribute("data-top", other === card)
})
