defmodule ConductorWeb.PageHTML do
  @moduledoc """
  The pages of `ConductorWeb.PageController`: the landing page, `page_html/home.html.heex` (conductor#46).

  The landing page is the approved screen `test/visual/designs/landing.html` (card 248) on the one theme of
  `assets/css/app.css`, built from Tailwind classes and daisyUI components. Its wing marks are
  `ConductorWeb.ScreenComponents.wing_mark/1`, and its hero scene `hero_scene/1`, which the start page shows too; the
  parts below repeat only on this page. The rules that classes cannot hold are in `assets/css/landing.css`, and its
  motion in `assets/js/landing/`.
  """
  use ConductorWeb, :html

  import ConductorWeb.ScreenComponents, only: [hero_scene: 1, wing_mark: 1]

  embed_templates "page_html/*"

  # A section of the landing page: a line above it, its heading and the paragraphs under the heading; the inner block
  # holds what follows them.
  attr :title, :string, required: true
  attr :id, :string, default: nil
  slot :lead, required: true, doc: "the paragraphs under the heading"
  slot :inner_block

  defp section(assigns) do
    ~H"""
    <section class="border-t border-line py-16 lg:py-20">
      <div>
        <h2
          id={@id}
          class="max-w-4xl scroll-mt-28 text-4xl font-bold leading-tight tracking-tight text-pretty sm:text-5xl lg:text-6xl"
        >
          {@title}
        </h2>
        {render_slot(@lead)}
      </div>
      {render_slot(@inner_block)}
    </section>
    """
  end

  # A paragraph under a section heading.
  slot :inner_block, required: true

  defp lead(assigns) do
    ~H"""
    <p class="mt-5 max-w-prose leading-relaxed text-muted">{render_slot(@inner_block)}</p>
    """
  end

  # A box of two side by side: what Conductor does about the problem of its section.
  attr :title, :string, required: true
  slot :inner_block, required: true

  defp feature(assigns) do
    ~H"""
    <div class="rounded-box border border-line bg-linear-to-b from-base-300 to-base-100 p-6 shadow-2xl">
      <h3 class="mb-2.5 text-xl font-bold tracking-tight sm:text-2xl">{@title}</h3>
      <p class="leading-relaxed text-muted">{render_slot(@inner_block)}</p>
    </div>
    """
  end

  # A step of "As Easy as 1, 2, 3" on its line; the last step has a filled dot.
  attr :title, :string, required: true
  attr :last, :boolean, default: false
  slot :inner_block

  defp step(assigns) do
    ~H"""
    <li class="relative border-line pb-6 pl-6 last:pb-0 sm:border-t sm:pb-0 sm:pl-0 sm:pr-4 sm:pt-6">
      <span
        class={[
          "absolute -left-1.5 top-1 size-3 rounded-full border-2 sm:-top-1.5 sm:left-0",
          if(@last, do: "border-accent bg-accent", else: "border-primary bg-base-200")
        ]}
        aria-hidden="true"
      ></span>
      <h3 class="text-xl font-bold tracking-tight sm:text-2xl">{@title}</h3>
      <p :if={@inner_block != []} class="mt-2 text-muted">{render_slot(@inner_block)}</p>
    </li>
    """
  end

  # One adapter: its role, with its icon when it has one, and the tool that Conductor ships for it.
  attr :role, :string, required: true
  attr :tool, :string, required: true
  slot :icon

  defp adapter(assigns) do
    ~H"""
    <div class={[
      "flex justify-between gap-4 rounded-box border border-line bg-linear-to-b from-base-300 to-base-100 px-5 py-4",
      if(@icon == [], do: "items-baseline", else: "items-center")
    ]}>
      <dt class={["text-sm font-medium text-accent", @icon != [] && "flex items-center gap-3"]}>
        {render_slot(@icon)}{@role}
      </dt>
      <dd class="text-right text-xl font-semibold tracking-tight">{@tool}</dd>
    </div>
    """
  end

  # A button whose link Conductor has not got yet: it does nothing, and its tip says "Coming soon".
  attr :class, :any, required: true
  slot :inner_block, required: true

  defp coming_soon(assigns) do
    ~H"""
    <span class="tooltip" data-tip="Coming soon">
      <button type="button" class={["btn", @class]} aria-disabled="true">
        {render_slot(@inner_block)}
      </button>
    </span>
    """
  end
end
