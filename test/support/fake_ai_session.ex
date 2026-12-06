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
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  use Agent

  @behaviour Conductor.Adapters.AISession

  # The start of the prompt of a red CI (priv/prompts/engineer/ci_red.md), and the commit it names.
  @red_ci ~r/\ACI ended red on commit (\S+) /

  @spec start_link(term()) :: Agent.on_start()
  def start_link(_arg), do: Agent.start_link(fn -> [] end, name: __MODULE__)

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
  def calls,
    do:
      Agent.get(__MODULE__, fn events ->
        for event <- Enum.reverse(events), not line?(event), do: event
      end)

  @doc """
  Writes `line` as the state line of the Engineer of `card`, or of the TechLead's session (`:tech_lead`,
  conductor#275), as its hooks do (conductor#53).
  """
  @spec write_line(String.t() | :tech_lead, String.t()) :: :ok
  def write_line(card, line), do: Agent.update(__MODULE__, &[{:line, card, line} | &1])

  @doc "The state line that the hook `hook` writes at `at`, with `input` in the hook input of Claude Code (conductor#53)."
  @spec state_line(String.t(), DateTime.t(), map()) :: String.t()
  def state_line(hook, at, input),
    do:
      Jason.encode!(%{
        "at" => DateTime.to_unix(at),
        "input" => Map.put(input, "hook_event_name", hook)
      })

  @doc "The session name of the Engineer of `card`, as the Claude Code Engineer names it."
  @spec session(String.t()) :: String.t()
  def session(card), do: "card-" <> String.replace(card, "#", "-")

  @impl true
  def allowed_commands(_account), do: []

  @impl true
  def engineers do
    # Newest first, so the first line of a Card that it finds is its state line.
    events = Agent.get(__MODULE__, & &1)
    started = Enum.uniq(for {:start, card, _prompt} <- Enum.reverse(events), do: card)

    # The TechLead's session (`:tech_lead`, conductor#291) is no Engineer.
    for card <- started,
        is_binary(card),
        running?(card),
        do: {card, session(card), Enum.find_value(events, &line_of(&1, card))}
  end

  defp line?(event), do: match?({:line, _card, _line}, event)
  defp line_of({:line, card, line}, card), do: line
  defp line_of(_event, _card), do: nil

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

  # Between turns when the newest state line of the Card is that of the hook `Stop` (conductor#57).
  @impl true
  def between_turns?(card),
    do:
      match?(
        {:ok, %{"input" => %{"hook_event_name" => "Stop"}}},
        Jason.decode(state_line(card) || "")
      )

  # The newest state line of the session, a Card's or the TechLead's (conductor#275).
  @impl true
  def state_line(session),
    do: Agent.get(__MODULE__, fn events -> Enum.find_value(events, &line_of(&1, session)) end)

  # The test Engineer's sessions write no transcript: they used no token.
  @impl true
  def token_use(_card, _since), do: {:ok, %{input: 0, cache_write: 0, output: 0, cache_read: 0}}
end
