# The Parts of the Screens Have Their States in Phoenix Storybook

## Context

The four release screens (the landing page, the Progress page, the public board and the Controls page) share one
design ([card 248](https://git.dendral.net/dendral/conductor/issues/248)). The Owner approved the screens as whole pages
first; then each part that repeats across them became a function component of `ConductorWeb.ScreenComponents`. The
Owner, Sat 2026-12-05: "Yes we want to design and move components to storybook. it makes the testing much easier. each
component has it's states in one design page." Conductor had no component gallery: no page drew a component in each
of its states.

## Decision

Each shared part has one story page in Phoenix Storybook, the Hex package `phoenix_storybook`
(https://hex.pm/packages/phoenix_storybook).

- **Version:** 1.5.0, released 2026-09-15. **Licence:** MIT. Maintained (github.com/phenixdigital/phoenix_storybook).
- **Dev and test only.** `ConductorWeb.Storybook` and the routes of `ConductorWeb.StorybookRoutes` compile only where
  the package is loaded, so the production build holds none of it.
- **One theme.** The Storybook loads `assets/css/app.css`, the theme file, and no stylesheet of its own.
- **The states are the variations of a story.** `storybook/screen/<part>.story.exs` holds every state of one part;
  `test/visual/designs/README.md` lists them, and the test of card 248 opens each one through the endpoint.
- **Pictures with no server.** `test/visual/stories.exs` saves each story state in the test env, and
  `test/visual/shoot.mjs` takes its pictures at 1440 px and 390 px next to the pictures of the screens.

## Alternatives

- **The HTML designs only, with no gallery.** Rejected: a design page shows a part only in the states its screen
  happens to show, and nothing proves that the component still draws them.
- **A gallery page of our own, a LiveView that renders each component.** Rejected: it would repeat what the package
  does (variations, an isolated frame for each state, a page per component) in code that we maintain.
- **Storybook for JavaScript.** Rejected: it renders JavaScript components and needs Node and its own build; Conductor's
  components are HEEx function components.

## Consequences

- `mix.exs` holds `{:phoenix_storybook, "~> 1.5", only: [:dev, :test]}`.
- A new shared part of a screen gets a story with all its states, and a row in the table "Components" of
  `test/visual/designs/README.md`.
- `mix_unused` ignores `ConductorWeb.ScreenComponents` until the screen Cards call its parts from `lib/`.
