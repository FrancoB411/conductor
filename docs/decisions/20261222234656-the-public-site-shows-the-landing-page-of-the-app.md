# The Public Site Shows the Landing Page of the App, and Changes Before the Launch

**Status:** accepted. The Owner approved the mockup and its deploy on 2026-12-22 in
[card 656: The landing page at conductor.dendral.net says what Conductor does that an agent alone cannot, for the v0.2.1 launch, instead of only listing its four features](https://git.dendral.net/dendral/conductor/issues/656).
The TechLead picked the one shared template in the same Card.

## Context

The new landing page says one promise in three parts. The approved mockup is one dark HTML file, and the live page has
a light theme and a theme switch too. The app shows the landing page at `/landing`, and conductor.dendral.net shows it
to the public. A merge to `master` deploys the public site. An earlier rule of the Owner was: "do not change the
deployed site before the launch".

## Decision

1. **The app and the public site share one template.** The Engineer changes `home.html.heex`, and `mix site.build`
   writes the public page from it.
2. **The deployed site changes before the v0.2.1 launch.** The Owner said: "Okay, this looks terrific. Let's ship and
   deploy it. Just make sure that you don't get rid of the existing functionality of the themes and everything." This
   ends the earlier rule.
3. **Only the landing page takes the stronger accent.** The accent of the light theme is too pale for text over the
   drifting lights of that page. So the landing page draws its accent as `--accent-strong`, a darker green in light. In
   dark it is the same green as before. The read-back of the Card names this change.

## Alternatives

- **A separate static page for the public site.** Rejected: the two pages would drift apart, and the theme switch would
  need a second copy.
- **A darker accent for the whole light theme.** Rejected: it changes each other page of the app, and the Card leaves
  those pages out.

## Consequences

- One change of the template changes both pages, and one set of baselines holds both.
- The mockup's colors become the tokens of the theme, so the page keeps its light theme.
- In light, the green of the landing page is darker than the green of the app's other pages.
- The merge of the Card shows the new page to the public at once, before the launch.
