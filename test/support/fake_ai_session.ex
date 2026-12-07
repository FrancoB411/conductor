defmodule Conductor.FakeAISession do
  @moduledoc """
  The test Engineer: an in-memory AI Session Adapter (an `Agent`) that records each start and each Fresh Start with the
  first prompt it got, each text it types (a prompt of a red CI or a notice of an Input) and each stop, and runs nothing. An Engineer runs from its start until
  its stop. The tests
  name it as the AI Session Adapter in config/test.exs, so the StartEngineer Command acts on it as it would on a tool.
  """

  # Its own top-level boundary: a test Engineer implements the AI Session Adapter, and nothing else calls it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Adapters,
      Conductor.Core,
      Conductor.Inputs,
      Conductor.Runtime
    ],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.AISession

  # The start of the prompt of a red CI (priv/prompts/engineer/ci_red.md), and the commit it names.
  @red_ci ~r/\ACI ended red on commit (\S+) /

  # A new test Engineer runs no session. The StateKeeper outlives each test, so it forgets the Engineers that the newest
  # `Engineers` Fact of an earlier test named: they would count as running against the Engineer limit (conductor#203).
  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg) do
    _state =
      :sys.replace_state(Conductor.Runtime.StateKeeper, &put_in(&1.turns.seen.running, []))

    Agent.start_link(fn -> [] end, name: __MODULE__)
  end

  @doc "Each Card whose Engineer got a Fresh Start, in order."
  @spec fresh_starts() :: [String.t()]
  def fresh_starts, do: for({card, _prompt} <- fresh_start_prompts(), do: card)

  @doc "The prompt of each Fresh Start, as `{card, prompt}`, in order (conductor#165)."
  @spec fresh_start_prompts() :: [{String.t(), String.t()}]
  def fresh_start_prompts,
    do:
      Agent.get(__MODULE__, fn events ->
        for {:fresh_start, card, prompt} <- Enum.reverse(events), do: {card, prompt}
      end)

  @doc "Each prompt of a red CI, as `{card, commit}`, in order: the commit that the prompt names."
  @spec prompts() :: [{String.t(), String.t()}]
  def prompts,
    do:
      for(
        {card, text} <- tells(),
        [_text, commit] <- [Regex.run(@red_ci, text)],
        do: {card, commit}
      )

  @doc """
  Each notice of a new Input, as `{card, text}`, in order (conductor#57): each text it got but a red CI prompt. A text
  typed into the TechLead's session, such as its to-do list, has `:tech_lead` for its Card (conductor#275).
  """
  @spec notices() :: [{String.t() | :tech_lead, String.t()}]
  def notices, do: for({card, text} <- tells(), not Regex.match?(@red_ci, text), do: {card, text})

  defp tells,
    do:
      Agent.get(__MODULE__, fn events ->
        for {:tell, card, text} <- Enum.reverse(events), do: {card, text}
      end)

  @doc "Each Card whose running Engineer stopped, in order (conductor#58)."
  @spec stops() :: [String.t()]
  def stops,
    do:
      Agent.get(__MODULE__, fn events -> for {:stop, card} <- Enum.reverse(events), do: card end)

  @doc "Each Card whose Engineer started, in order."
  @spec starts() :: [String.t()]
  def starts, do: for({card, _prompt} <- first_prompts(), do: card)

  @doc "The first prompt of each start, as `{card, prompt}`, in order (conductor#103)."
  @spec first_prompts() :: [{String.t(), String.t()}]
  def first_prompts,
    do:
      Agent.get(__MODULE__, fn events ->
        for {:start, card, prompt} <- Enum.reverse(events), do: {card, prompt}
      end)

  @doc "Each call of Conductor on the test Engineer, in order: each start, Fresh Start and prompt."
  @spec calls() :: [term()]
  def calls, do: Agent.get(__MODULE__, &Enum.reverse/1)

  @doc "The session name of the Engineer of `card`, as the Claude Code Engineer names it."
  @spec session(String.t()) :: String.t()
  def session(card), do: "card-" <> String.replace(card, "#", "-")

  @impl true
  def allowed_commands(_account), do: []

  @impl true
  def engineers do
    events = Agent.get(__MODULE__, & &1)
    started = Enum.uniq(for {:start, card, _prompt} <- Enum.reverse(events), do: card)

    # The TechLead's session (`:tech_lead`, conductor#291) is no Engineer.
    for card <- started, is_binary(card), running?(card), do: {card, session(card)}
  end

  # The newest start or stop of the Card tells whether its Engineer runs.
  @impl true
  def running?(card),
    do:
      Agent.get(__MODULE__, fn events ->
        Enum.find_value(events, false, fn
          {:start, ^card, _prompt} -> true
          {:stop, ^card} -> :stopped
          _other -> nil
        end) == true
      end)

  # Records a stop only for a running Engineer, as a real Engineer that does not run has nothing to end.
  @impl true
  def stop(card) do
    if running?(card), do: Agent.update(__MODULE__, &[{:stop, card} | &1]), else: :ok
  end

  @impl true
  def start(card, prompt), do: Agent.update(__MODULE__, &[{:start, card, prompt} | &1])

  # A restart is a stop of a running Engineer, then a start; a model goes to its own record (conductor#212).
  @impl true
  def restart(card, prompt, model) do
    :ok = end_session(card)
    if model, do: Agent.update(__MODULE__, &[{:model, card, model} | &1])
    start(card, prompt)
  end

  @impl true
  def end_session(card), do: stop(card)

  @impl true
  def models, do: ["opus", "sonnet"]

  @impl true
  def fresh_start(card, prompt),
    do: Agent.update(__MODULE__, &[{:fresh_start, card, prompt} | &1])

  # The application writes the TechLead's settings at its start, before a test starts the test Engineer.
  @impl true
  def write_settings(account, lifted, locked) do
    if Process.whereis(__MODULE__),
      do: Agent.update(__MODULE__, &[{:write_settings, account, lifted, locked} | &1]),
      else: :ok
  end

  # Each path is a file of the Card's clone that git tracks: the test Engineer has no clone.
  @impl true
  def file_facts(_card, path), do: %{inside: true, ignored: false, relative: path}

  @impl true
  def tell(card, text), do: Agent.update(__MODULE__, &[{:tell, card, text} | &1])

  # The test Engineer's sessions write no transcript: they used no token.
  @impl true
  def token_use(_card, _since), do: {:ok, %{input: 0, cache_write: 0, output: 0, cache_read: 0}}

  # The lines that the Owner typed in the TechLead's session, as the test set them, from `since` on (conductor#94).
  @impl true
  def owner_lines(since) do
    lines = Agent.get(__MODULE__, &Enum.find_value(&1, [], fn event -> match_lines(event) end))
    {:ok, for(line <- lines, line.at >= since, do: line)}
  end

  defp match_lines({:owner_lines, lines}), do: lines
  defp match_lines(_event), do: nil

  @doc "Sets the lines that the Owner typed in the TechLead's session (conductor#94)."
  @spec set_owner_lines([%{at: integer(), text: String.t()}]) :: :ok
  def set_owner_lines(lines), do: Agent.update(__MODULE__, &[{:owner_lines, lines} | &1])
end
