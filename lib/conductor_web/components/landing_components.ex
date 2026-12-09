defmodule ConductorWeb.LandingComponents do
  @moduledoc """
  The parts that repeat on the landing page (conductor#46), `ConductorWeb.PageHTML`: its sections, the paragraphs under
  their headings, the boxes side by side, the steps, the adapter tiles and the buttons that open a new tab. Each has
  one story page in `storybook/screen/` that holds the states the page shows (conductor#396). Their look is the
  approved screen `test/visual/designs/landing.html`, on the one theme of `assets/css/app.css`.
  """

  use Phoenix.Component

  @doc """
  A section of the landing page: a line above it, its heading and the paragraphs under the heading (`lead`). The inner
  block holds what follows them, such as two `feature/1` boxes side by side.
  """
  attr :title, :string, required: true

  attr :id, :string,
    default: nil,
    doc: "the id of the heading, the target of a link such as `#stopped`"

  slot :lead, required: true, doc: "the paragraphs under the heading"
  slot :inner_block

  @spec section(map()) :: Phoenix.LiveView.Rendered.t()
  def section(assigns) do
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

  @doc "A paragraph under a section heading."
  slot :inner_block, required: true

  @spec lead(map()) :: Phoenix.LiveView.Rendered.t()
  def lead(assigns) do
    ~H"""
    <p class="mt-5 max-w-prose leading-relaxed text-muted">{render_slot(@inner_block)}</p>
    """
  end

  @doc "A box of two side by side, such as Contain and Control: what Conductor does about the problem of its section."
  attr :title, :string, required: true
  slot :inner_block, required: true

  @spec feature(map()) :: Phoenix.LiveView.Rendered.t()
  def feature(assigns) do
    ~H"""
    <div class="rounded-box border border-line bg-linear-to-b from-base-300 to-base-100 p-6 shadow-2xl">
      <h3 class="mb-2.5 text-xl font-bold tracking-tight sm:text-2xl">{@title}</h3>
      <p class="leading-relaxed text-muted">{render_slot(@inner_block)}</p>
    </div>
    """
  end

  @doc """
  A step of "As Easy as 1, 2, 3" on its line, an item of an `<ol>`. The last step has a filled dot.
  """
  attr :title, :string, required: true
  attr :last, :boolean, default: false
  slot :inner_block

  @spec step(map()) :: Phoenix.LiveView.Rendered.t()
  def step(assigns) do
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

  @doc """
  One adapter, an item of a `<dl>`: its role and the tool that Conductor ships for it. It shows no icon (conductor#364).
  """
  attr :role, :string, required: true
  attr :tool, :string, required: true

  @spec adapter(map()) :: Phoenix.LiveView.Rendered.t()
  def adapter(assigns) do
    ~H"""
    <div class="flex items-baseline justify-between gap-4 rounded-box border border-line bg-linear-to-b from-base-300 to-base-100 px-5 py-4">
      <dt class="text-sm font-medium text-accent">{@role}</dt>
      <dd class="text-right text-xl font-semibold tracking-tight">{@tool}</dd>
    </div>
    """
  end

  @doc """
  A button of the landing page that opens another site, or the Docs, in a new tab: the Docs have no link back
  (conductor#375). The span keeps the button its own width in a column, as a stretched flex item would not.
  """
  attr :id, :string, required: true
  attr :href, :string, required: true

  attr :class, :any,
    required: true,
    doc: "the daisyUI button classes, such as \"btn-accent px-5\""

  slot :inner_block, required: true

  @spec new_tab(map()) :: Phoenix.LiveView.Rendered.t()
  def new_tab(assigns) do
    ~H"""
    <span class="relative inline-block">
      <a id={@id} href={@href} target="_blank" rel="noopener" class={["btn", @class]}>
        {render_slot(@inner_block)}
      </a>
    </span>
    """
  end
end
