defmodule ConductorWeb.LandingPictures do
  @moduledoc """
  The pictures of the landing page (conductor#656): each shows one claim of the page at work, in sample data. The deck of
  Lane cards and the small graph look like the parts of the Progress page and take its status pill
  (`ConductorWeb.LaneComponents.status_pill/1`). They are samples of their own, as the real parts hold links and presses
  that a picture has not. Each has one story page in `storybook/screen/`. Their look is the approved screen
  `test/visual/designs/landing.html`.
  """

  use Phoenix.Component

  import ConductorWeb.LaneComponents, only: [status_pill: 1]

  # The sample Lane cards, from the front of the deck to the back: the number, the title, the time and the pull request.
  @lanes [
    {"#21", "A customer pays with Apple Pay", "38m", "PR 40 ↗"},
    {"#22", "The search finds a typo", "31m", "PR 41 ↗"},
    {"#23", "Each invoice arrives as a PDF", "26m", "PR 42 ↗"},
    {"#24", "Dark mode follows the phone", "19m", "PR 43 ↗"},
    {"#25", "A new user signs in with one tap", "12m", "PR 44 ↗"},
    {"#26", "The home page loads in one second", "9m", "PR 45 ↗"}
  ]

  @doc """
  The deck of sample Lane cards. `data-slot` names the place of a card: 3 is the front, which covers the ones behind it,
  and a card with no slot waits out of sight. `assets/js/landing/pictures.js` walks the front card to Merged and brings
  the next one; without it, and under reduced motion, the deck stands still. The rules of the slots are in
  `assets/css/landing.css`. Each pill has the same width, so a new word moves nothing beside it.
  """
  @spec lane_deck(map()) :: Phoenix.LiveView.Rendered.t()
  def lane_deck(assigns) do
    assigns = assign(assigns, lanes: Enum.with_index(@lanes))

    ~H"""
    <div
      data-lane-deck
      class="relative h-57.5 min-w-0 overflow-hidden"
      role="img"
      aria-label="A stack of Cards. The front Card goes from Working to CI, Queued, Merging and Merged, then the next one takes its place."
    >
      <article
        :for={{{number, title, time, pr}, index} <- @lanes}
        data-slot={if index < 4, do: 3 - index}
        class="deck-card absolute inset-x-0 top-0 h-30 rounded-box border border-line bg-base-100 px-3.5 data-[slot=3]:border-accent"
      >
        <div class="flex h-9.5 items-center gap-2">
          <span class="mr-auto font-mono text-note text-muted">{number}</span>
          <b class="text-note font-semibold tabular-nums">{time}</b>
          <.status_pill
            word={if index == 0, do: "CI", else: "Working"}
            kind={if index == 0, do: :machine, else: :moving}
          />
        </div>
        <h3 class="mt-2 truncate text-lg font-semibold leading-card tracking-tight">{title}</h3>
        <p class="mt-1.5 text-sm text-accent">{pr}</p>
      </article>
    </div>
    """
  end

  @doc "The panel of a picture beside the words of a section: its title, then the picture."
  attr :title, :string, required: true
  slot :inner_block, required: true

  @spec picture(map()) :: Phoenix.LiveView.Rendered.t()
  def picture(assigns) do
    ~H"""
    <div data-picture class="min-w-0 rounded-box border border-line bg-base-100 p-4.5">
      <h3 class="mb-3 text-sm font-semibold text-muted">{@title}</h3>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "A moment of the night, an item of an `<ol>`: its time, a dot in the color of its kind, and what happened."
  attr :time, :string, required: true
  attr :kind, :atom, values: [:broke, :conductor, :done, :idle], required: true
  slot :inner_block, required: true

  @spec moment(map()) :: Phoenix.LiveView.Rendered.t()
  def moment(assigns) do
    ~H"""
    <li class="group grid grid-cols-[calc(var(--spacing)*16.5)_auto_minmax(0,1fr)] gap-3 pb-4 last:pb-0">
      <time class="whitespace-nowrap text-right font-mono text-xs leading-5.5 text-muted">{@time}</time>
      <span class="relative" aria-hidden="true">
        <span class="absolute -bottom-6.5 left-1/2 top-3 w-px -translate-x-1/2 bg-line group-last:hidden"></span>
        <span class={["relative mt-1.5 block size-2.5 rounded-full", dot_class(@kind)]}></span>
      </span>
      <span class="text-sm leading-5.5 [&_b]:font-semibold">{render_slot(@inner_block)}</span>
    </li>
    """
  end

  defp dot_class(:broke), do: "bg-error"
  defp dot_class(:conductor), do: "bg-accent"
  defp dot_class(:done), do: "bg-success"
  defp dot_class(:idle), do: "bg-idle"

  @doc """
  What the agent tried, an item of a `<ul>`: the command or the pull request, the verdict, and the rule of the user that
  it broke. `passed` gives the verdict the color of a pass.
  """
  attr :act, :string, required: true
  attr :verdict, :string, required: true
  attr :passed, :boolean, default: false
  slot :inner_block, doc: "the rule that the act broke"

  @spec attempt(map()) :: Phoenix.LiveView.Rendered.t()
  def attempt(assigns) do
    ~H"""
    <li class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1.5 border-t border-line/50 py-3 first:border-t-0 first:pt-0 last:pb-0">
      <code class="min-w-0 flex-1 basis-45 font-mono text-note leading-normal wrap-anywhere">{@act}</code>
      <.status_pill word={@verdict} kind={if @passed, do: :moving, else: :broke} fixed={false} />
      <p :if={@inner_block != []} class="basis-full text-sm text-muted">
        {render_slot(@inner_block)}
      </p>
    </li>
    """
  end

  @doc "A home folder of one Linux user on the machine: what an agent runs there, or, with `you`, the files of the user."
  attr :name, :string, required: true
  attr :you, :boolean, default: false
  slot :inner_block, required: true

  @spec user_home(map()) :: Phoenix.LiveView.Rendered.t()
  def user_home(assigns) do
    ~H"""
    <div class={[
      "rounded-card px-3.5 py-3 text-note leading-relaxed wrap-anywhere",
      if(@you,
        do: "border-(length:--border-graph) border-accent text-muted",
        else: "border border-dashed border-line font-mono"
      )
    ]}>
      <b class="mb-1 block font-sans text-sm font-semibold text-base-content">{@name}</b>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "A small graph of sample Cards: two wait on the Card that an agent works on, and the last one waits on both."
  @spec sample_graph(map()) :: Phoenix.LiveView.Rendered.t()
  def sample_graph(assigns) do
    ~H"""
    <div
      class="relative grid min-w-0 grid-cols-2 gap-x-3 gap-y-7"
      role="img"
      aria-label="A graph: two Cards wait on the Card Sign in with email, and Launch waits on both."
    >
      <svg
        class="absolute inset-0 size-full fill-none stroke-line stroke-thin"
        viewBox="0 0 100 100"
        preserveAspectRatio="none"
      >
        <path
          vector-effect="non-scaling-stroke"
          d="M50 15 L25 50 L50 85 M50 15 L75 50 L50 85"
        />
      </svg>
      <.graph_node
        number="#12"
        word="Working"
        kind={:moving}
        class="col-span-full w-5/8 justify-self-center border-success bg-base-100 bg-linear-to-b from-success/5 to-success/5"
      >
        Sign in with email
      </.graph_node>
      <.graph_node number="#14" word="Blocked" kind={:person} class="border-line bg-base-100">
        Save a draft order
      </.graph_node>
      <.graph_node number="#15" word="Blocked" kind={:person} class="border-line bg-base-100">
        Invite a teammate
      </.graph_node>
      <.graph_node
        number="#18"
        word="Draft"
        kind={:not_running}
        class="col-span-full w-5/8 justify-self-center border-line bg-base-100"
      >
        Launch to the first ten users
      </.graph_node>
    </div>
    """
  end

  defp graph_node(assigns) do
    ~H"""
    <div class={["relative min-w-0 rounded-card border px-2.75 py-2.5 text-note leading-card", @class]}>
      <div class="mb-1.5 flex flex-wrap items-center justify-between gap-1">
        <span class="font-mono text-xs text-muted">{@number}</span>
        <.status_pill word={@word} kind={@kind} fixed={false} />
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
