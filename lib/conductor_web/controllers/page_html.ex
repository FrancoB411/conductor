defmodule ConductorWeb.PageHTML do
  @moduledoc """
  The pages of `ConductorWeb.PageController`: the landing page, `page_html/home.html.heex` (conductor#46).

  The landing page is the approved screen `test/visual/designs/landing.html` (card 248) on the one theme of
  `assets/css/app.css`, built from Tailwind classes and daisyUI components. Its wing marks are
  `ConductorWeb.ScreenComponents.wing_mark/1`, and its hero scene `hero_scene/1`, which the start page shows too. The
  parts of this page alone are `ConductorWeb.LandingComponents` and `ConductorWeb.LandingPictures`, each with its story
  (conductor#396). The rules that classes cannot hold are in `assets/css/landing.css`, and its
  motion in `assets/js/landing/`.
  """
  use ConductorWeb, :html

  import ConductorWeb.LandingComponents
  import ConductorWeb.LandingPictures
  import ConductorWeb.ScreenComponents, only: [hero_scene: 1, theme_switch: 1, wing_mark: 1]

  embed_templates "page_html/*"
end
