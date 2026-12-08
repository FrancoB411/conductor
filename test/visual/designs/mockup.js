// The screen designs' switches (README.md): ?state=<state> shows one data state (the first by default), ?theme=light
// the light theme, ?shot hides the switch bar for the pictures. Not app code: the components of conductor#248 replace
// the designs.
(() => {
  const q = new URLSearchParams(location.search)
  const root = document.documentElement
  if (q.get("theme")) root.dataset.theme = q.get("theme")
  const parts = [...document.querySelectorAll("[data-state]")]
  const states = [...new Set(parts.map((el) => el.dataset.state))]
  const state = states.includes(q.get("state")) ? q.get("state") : states[0]
  parts.forEach((el) => { el.hidden = el.dataset.state !== state })

  document.getElementById("theme-toggle")?.addEventListener("click", () => {
    root.dataset.theme = root.dataset.theme === "light" ? "dark" : "light"
  })
  // The theme switch of the landing page: the buttons of theme_switch/1 (conductor#364).
  document.querySelectorAll("[data-phx-theme]").forEach((button) =>
    button.addEventListener("click", () => { root.dataset.theme = button.dataset.phxTheme }))

  if (q.has("shot") || states.length < 2) return
  const bar = document.createElement("nav")
  bar.className = "fixed bottom-4 right-4 z-50 flex gap-1 rounded-field border border-line bg-base-100 p-1 text-xs shadow-2xl"
  bar.setAttribute("aria-label", "Data states of the design")
  for (const s of states) {
    const link = document.createElement("a")
    const params = new URLSearchParams(location.search)
    params.set("state", s)
    link.href = "?" + params
    link.textContent = s
    link.className = s === state ? "btn btn-xs btn-primary" : "btn btn-xs btn-ghost"
    bar.append(link)
  }
  document.body.append(bar)
})()
