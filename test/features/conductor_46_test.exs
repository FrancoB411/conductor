defmodule Conductor.Features.Conductor46Test do
  # Pending stubs of card 46: the Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the
  # Phoenix default page. Its approved design is test/visual/designs/landing.html on the one theme of card 248. The
  # Card turns each stub into a Cabbage test first, then builds until it passes (conductor#138, conductor#248).
  use Conductor.PendingFeature, file: "conductor-46.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/46
  # Design: guides/architecture/ui-and-operations.md#1-purpose-and-goals is the nearest section (Legibility); the page
  # is new design: the approved screen test/visual/designs/landing.html (card 248).
  # Build: lib/conductor_web/controllers/page_html/home.html.heex holds the sections of landing.html, from the function
  # components of lib/conductor_web/components/ that card 248 made; the default page goes.
  # Prove: Phoenix.ConnTest: GET / answers 200, holds the heading "That thing you wanted to build? It's done now." and
  # no text of the Phoenix default page.
  # Capacity: none. Laws: none.
  @tag card: 46
  pending "The home URL shows the landing page"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/46
  # Design: guides/architecture/ui-and-operations.md#1-purpose-and-goals is the nearest section; the browser pipeline
  # allows only files that Conductor serves (default-src 'self').
  # Build: the fonts and the hero image in priv/static/ (card 248 added Inter and hero-threshold.webp), the scripts of
  # the design in the esbuild bundle through assets/js/app.js.
  # Prove: Phoenix.ConnTest: each stylesheet, script, image and font that GET / names answers 200.
  # Capacity: none. Laws: none.
  @tag card: 46
  pending "Each stylesheet and script of the page loads"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/46
  # Design: guides/architecture/ui-and-operations.md#1-purpose-and-goals is the nearest section.
  # Build: the motion scripts of the design load through app.js and stop under reduced motion.
  # Prove: Playwright (test/visual/) opens / on the PR preview and finds no console error.
  # Capacity: none. Laws: none.
  @tag card: 46
  pending "The page shows no browser console error"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/46
  # Design: guides/architecture/ui-and-operations.md#1-purpose-and-goals is the nearest section; the look is the
  # approved screen test/visual/designs/landing.html (card 248, test/visual/designs/README.md).
  # Build: the page from the function components that card 248 made, on the theme of assets/css/app.css; no literal
  # color or length (test/architecture/theme_values_test.exs), and the shortcut: tag of home.html.heex goes.
  # Prove: a visual test that snapshots both at 1440 px and 390 px: the real / next to landing.html, and the storybook
  # pages of its components in each story state (Playwright, test/visual/).
  # Capacity: none. Laws: none.
  @tag card: 46
  pending "The page matches the design at desktop and phone width"
end
