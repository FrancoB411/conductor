# A Milestone Bar Is Calm, and a Shipped Bar Is a Dark Muted Green

**Status:** accepted. The Owner approved version 6 of the mockup on 2026-12-21: "that's approved. Bring that over to
build. It looks great." The Owner chose it for
[card 667: Each milestone bar of the Progress page is 4 px at 80% of its color, and a shipped milestone's bar is a dark muted green](https://git.dendral.net/dendral/conductor/issues/667).

## Context

[Card 662](https://git.dendral.net/dendral/conductor/issues/662) gave each milestone row a full-width bar, 6 px high,
in the bright accent green. The Owner said that the bars were too thick and too bright, and that they hurt the eyes.
The Owner also said that a shipped milestone must not look like an active milestone. In the dark theme, the accent is
10.9:1 against the track, which gives glare on a long bar. In the light theme, the accent is only 2.87:1 against the
track, below the WCAG 1.4.11 floor of 3:1 for graphics.

## Decision

1. **A thin bar.** Each milestone bar is 4 px high in both panels.
2. **A calm open bar.** An open milestone's bar draws its done part and its running part at 80 % of their colors.
   The light theme draws the done part in a darker green, `#307723`, so that it passes 3:1. The light accent
   elsewhere does not change.
3. **A muted shipped bar.** A shipped milestone's bar draws its done part in a dark muted green at full color: dark
   `#507647`, light `#6c8d62`. The Shipped panel dims the milestone's name.
4. **A floor of 3:1.** Each bar color, at its opacity over the track, passes 3:1 against the track and the panel.

## Alternatives

- **Open bars toned down to 4.5:1 (mockup version 5).** Rejected by the Owner: "the milestones now look like they're
  disabled."
- **Keep the 6 px bright bar for open and shipped milestones.** Rejected: it gives glare, and a shipped milestone looks
  active.

## Consequences

- The bar tokens `bar-done` and `bar-shipped` of `assets/css/app.css` hold the bar colors. A change of the accent no
  longer changes the bar.
- `test/conductor_web/components/milestone_bar_contrast_test.exs` fails when a bar color drops below 3:1. The dark
  shipped color passes at about 3.03:1, so a darker shipped green fails the test.
- `test/visual/designs/progress-motion.html` holds the approved bar, and the visual tests compare the page with it.
