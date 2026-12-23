defmodule ConductorWeb.LandingComponents do
  @moduledoc """
  The parts of the landing page (conductor#46), `ConductorWeb.PageHTML`: its sections, the paragraphs under their
  headings, the links of the promise, the blocks of "It's easy to use", its steps and its adapters, and the buttons
  that open a new tab. The pictures beside the words are `ConductorWeb.LandingPictures`. Each has one story page in
  `storybook/screen/` that holds the states the page shows (conductor#396). Their look is the approved screen
  `test/visual/designs/landing.html`, on the one theme of `assets/css/app.css`.
  """

  use Phoenix.Component

  @doc """
  A section of the landing page: a line above it, its heading, what the agent says (`quote`) and the paragraphs
  (`lead`). The inner block is the picture beside them. A section with no `lead` has one column: its inner block, such
  as the steps and the `block/1` parts of "It's easy to use", follows the heading.
  """
  attr :title, :string, required: true
  attr :id, :string, required: true, doc: "the target of a link such as `#finish`"
  attr :quote, :string, default: nil, doc: "the words of the agent, under the heading"
  slot :lead, doc: "the paragraphs under the heading"
  slot :inner_block, required: true

  @spec section(map()) :: Phoenix.LiveView.Rendered.t()
  def section(assigns) do
    ~H"""
    <section
      id={@id}
      class={[
        "grid scroll-mt-20 gap-9 border-t border-line py-16 lg:gap-16 lg:py-22",
        if(@lead == [], do: "grid-cols-1", else: "lg:grid-cols-2 lg:items-center")
      ]}
    >
      <div class="min-w-0">
        <h2 class="text-4xl font-bold leading-title tracking-tight text-balance sm:text-5xl lg:text-6xl">
          {@title}
        </h2>
        <p :if={@quote} class="mt-3.5 text-lg italic text-muted">{@quote}</p>
        {render_slot(@lead)}
      </div>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc "A paragraph under a section heading. Its `<strong>` words are what Conductor does."
  slot :inner_block, required: true

  @spec lead(map()) :: Phoenix.LiveView.Rendered.t()
  def lead(assigns) do
    ~H"""
    <p class="mt-5 max-w-prose leading-relaxed text-muted [&_strong]:font-semibold [&_strong]:text-base-content">
      {render_slot(@inner_block)}
    </p>
    """
  end

  @doc """
  A part of the promise, an item of a `<ul>`: a link to the section of the same name. On a desktop the link stands in
  the middle of its row, as the list shares the height of the Lane cards beside it (conductor#716).
  """
  attr :href, :string, required: true
  slot :inner_block, required: true

  @spec promise(map()) :: Phoenix.LiveView.Rendered.t()
  def promise(assigns) do
    ~H"""
    <li class="border-t border-line/50 lg:grid lg:items-center">
      <a
        href={@href}
        class="flex justify-between gap-3 py-3 text-accent decoration-from-font underline-offset-4 hover:underline"
      >
        {render_slot(@inner_block)}<span class="font-normal text-muted" aria-hidden="true">↓</span>
      </a>
    </li>
    """
  end

  @doc """
  A block of "It's easy to use": its name and its words (`text`), beside its picture or its adapters.
  """
  attr :id, :string, default: nil
  attr :title, :string, required: true
  slot :text, required: true, doc: "the words under the name"
  slot :inner_block, required: true

  @spec block(map()) :: Phoenix.LiveView.Rendered.t()
  def block(assigns) do
    ~H"""
    <div id={@id} class="grid gap-5.5 pt-5 lg:grid-cols-2 lg:items-start lg:gap-16">
      <div class="min-w-0">
        <h3 class="text-3xl font-bold leading-tight tracking-tight">{@title}</h3>
        <p class="mt-2.5 max-w-prose leading-relaxed text-muted">
          {render_slot(@text)}
        </p>
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc """
  A step of "It's easy to use", an item of an `<ol>`: the old way with a line through it, then the new way, and maybe
  who does it. The last step, "Profit.", has no old way: it takes the accent. `assets/js/landing/pictures.js` draws the
  lines when the steps show; without it, and under reduced motion, each line is there from the start.
  """
  attr :old, :string,
    default: nil,
    doc: "the step that Conductor takes over; nil for the last step"

  attr :new, :string, required: true
  slot :inner_block

  @spec step(map()) :: Phoenix.LiveView.Rendered.t()
  def step(assigns) do
    ~H"""
    <li class={["border-l pl-4.5", if(@old, do: "border-line", else: "border-accent")]}>
      <s :if={@old} class="old-step text-lg text-muted no-underline">{@old}</s>
      <p class={[
        "text-2xl font-bold leading-tight tracking-tight",
        if(@old, do: "new-step mt-1", else: "text-accent")
      ]}>
        {@new}
      </p>
      <p :if={@inner_block != []} class="new-step mt-1 max-w-prose leading-relaxed text-muted">
        {render_slot(@inner_block)}
      </p>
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
    <div class="flex items-baseline justify-between gap-4 border-t border-line/50 py-3 first:border-t-0">
      <dt class="text-sm text-accent">{@role}</dt>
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
