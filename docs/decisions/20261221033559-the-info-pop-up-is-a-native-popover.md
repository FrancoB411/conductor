# The Info Pop-up of a Chart Is a Native Popover by Its Icon

**Status:** accepted. The Owner approved the design canvas "Progress chart info pop-up" of
[card 645: Each chart of the Progress tray opens an info pop-up that says what it counts, where it stands against its goal and what red means, instead of a bare number the Owner cannot judge](https://git.dendral.net/dendral/conductor/issues/645).

## Context

The Owner could not judge the charts of the Progress tray: no chart said what it counts, what its goal is or what its
grey band means. Each chart needs a short text by the chart itself. The text must not hide the chart, and it must fit
a phone.

## Decision

1. **A pop-up by its icon.** An info icon at the top right of each chart opens a pop-up. The pop-up opens below its
   icon, else above, else in the center of the window, and its arrow points at the icon.
2. **A drawer on a phone.** Under 640 px, the same content opens as a drawer from the bottom. Its height follows its
   content, at most 90 % of the screen.
3. **The browser opens and closes it.** The pop-up is an HTML `popover`. The browser closes it at a click outside, at
   Escape and at the ×, and keeps one open at a time. One small script, `assets/js/measure_info.js`, only places it.
   It loads no library and starts no server call.

## Alternatives

- **One pop-up in the center of the window.** Rejected: it hides the chart that it explains.
- **A placement library, such as Floating UI.** Rejected: one small script covers below, above, sideways and center.
  A library adds a dependency for four cases.
- **A LiveView event that opens the pop-up.** Rejected: each open would wait for a server round trip, and the Card asks
  for no server call.

## Consequences

- A new chart of the tray gets its pop-up from its info text in `ConductorWeb.ProgressMeasures`, with no new code.
- A browser with no `popover` support shows no pop-up. Chrome, Firefox and Safari support it since 2024.
- A placement case past these four, such as a pop-up inside a scroll box, needs a change of the script, or a library.
