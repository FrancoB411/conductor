# The Light Theme Draws a Darker Line, and an Outline Button Takes the Border of Its Text

**Date:** Wed 2026-12-23

**Status:** accepted. The Owner saw the pictures on 2026-12-23 and said: "The light theme needs to have some contrast
against its background". The Owner approved
[card 721: The light theme draws each line, outline button and hero text with enough contrast, instead of pale lines and text that the moving picture hides](https://git.dendral.net/dendral/conductor/issues/721)
by moving it into Build.

## Context

The light line color had a contrast of 1.47:1 against the page. WCAG 1.4.11 asks for 3:1 at the edge of a control. Each
outline button replaced the border of daisyUI with that pale line. On a phone, the moving picture of the hero took the
contrast of "It's done now." down to 1.13:1, and large text needs 3:1.

On [card 364](https://git.dendral.net/dendral/conductor/issues/364) the Owner rejected a stronger shade over the hero
picture in light. The log held no record of that decision. This record replaces it.

## Decision

1. **The light line is darker.** `--line` of the light theme is `#7d8995`: 3.27:1 against the page and 3.57:1 against a
   card. The dark line stays.
2. **An outline button has no border color of its own.** daisyUI's `btn-outline` draws the border in the text color.
3. **The hero shade is stronger and wider, in both themes.** It is a flat ellipse behind the words. The words then keep
   their contrast at each moment of the motion.

## Alternatives

- **A glow behind the letters.** Rejected by the Owner: "That never looks good."
- **A green border on the outline button.** Rejected: it has 2.8:1 over the hero picture.
- **A new color for the borders of buttons only.** Rejected: the cards and the dividers of the light theme stay pale.

## Consequences

- Each page of the app shows darker lines in light, because all pages read the one line color.
- The border of an outline button is brighter in dark too, because it has the color of the text there.
- The start page shows the same hero scene, so its picture has the stronger shade too.
- The hero picture shows less behind the words.
- `test/conductor_web/components/line_contrast_test.exs` fails when a line drops below 3:1, or when an outline button
  gets a border color. `test/features/conductor_721_test.exs` reads the hero in a real browser.
