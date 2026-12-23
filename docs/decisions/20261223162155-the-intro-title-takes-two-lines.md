# The Title of the Landing Page's Intro Takes Two Lines at Full Size

## Context

On a desktop the title of the intro took four lines in the left column. That column was much taller than the Lane cards
beside it, so the section looked out of balance. On 2026-12-23 the Owner sent a picture of the problem.

## Decision

The Owner approved mockup A of
[card 716: The landing page puts the title of its intro across the top and the three promises beside the Lane cards, instead of stacking the title and the promises in the left column](https://git.dendral.net/dendral/conductor/issues/716):

- **A. The title keeps its full size and takes two lines across both columns.** It matches the size of the section
  titles below it.

Rejected:

- **B. The title on one line.** The title fits on one line only when it is smaller than the section titles.

## Consequences

- On a desktop the promises and the Lane cards stand side by side at the same height.
- The title stands above both columns, so the row below it starts lower on the page.
- On a phone the page stays as it was.
- The height of the Lane cards sets the height of the promises. A fourth promise makes each row shorter.
