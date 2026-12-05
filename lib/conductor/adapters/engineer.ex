defmodule Conductor.Adapters.Engineer do
  @moduledoc """
  Starts the Engineer of a Card, gives it a Fresh Start, tells it that CI ended red, ends it, and lists the running
  Engineers with their state lines (guides/architecture/modules.md, section 7). The StartEngineer, FreshStart,
  TellEngineer and StopEngineer Commands act through it, and the Engineers Sensor reads through it.

  Each AI coding tool is one module that implements this behaviour, as each Git host is one module of the GitHost
  Adapter. The module builds every command it runs in Elixir: no shell script, and no command string in config. The
  config names the module in use (`config :conductor, :engineer`): `Conductor.Adapters.Engineer.ClaudeCode`
  (`engineer/claude_code.ex`). The tests name the test Engineer (`test/support/fake_engineer.ex`).

  The prompt of a start and of a Fresh Start belongs to no tool (docs/decisions/0008-prompts-in-one-folder.md), so this
  module fills `priv/prompts/engineer/first.md` with the Card, and the tool's module types the text it gets
  (conductor#103).
  """

  alias Conductor.Prompts

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @typedoc "The tokens of a session (conductor#117)."
  @type tokens :: %{
          input: non_neg_integer(),
          cache_write: non_neg_integer(),
          output: non_neg_integer(),
          cache_read: non_neg_integer()
        }

  @doc "True when an Engineer runs on the Card. The answer outlives a Conductor restart."
  @callback running?(card()) :: boolean()

  @doc "Starts the Engineer of the Card in the Card's own clone, with `prompt` as its first prompt."
  @callback start(card(), prompt :: String.t()) :: :ok | {:error, term()}

  @doc "Clears the session of the Card's running Engineer, then gives it `prompt`, its first prompt, again."
  @callback fresh_start(card(), prompt :: String.t()) :: :ok | {:error, term()}

  @doc "Tells the Card's running Engineer that CI ended red on `commit`, and keeps its session."
  @callback tell(card(), commit :: String.t()) :: :ok | {:error, term()}

  @doc """
  Ends the Engineer of the Card the way a person does, when it runs, then removes the Card's clone, unless the clone
  holds work that is not pushed (conductor#58). It works from what is on the machine, so a second call changes nothing.
  """
  @callback stop(card()) :: :ok | {:error, term()}

  @doc """
  Writes the settings of the session of `account` (the TechLead's, or a Card's Engineer's): the deny rules of the
  tool policy but those of `lifted`, and the hook that asks the API before each tool call (conductor#72).
  """
  @callback write_settings(account :: String.t(), lifted :: [String.t()]) ::
              :ok | {:error, term()}

  @doc """
  Each running Engineer: its Card, its session and its state line as the tool wrote it, or nil before the first line
  (conductor#53).
  """
  @callback engineers() :: [{card(), session :: String.t(), line :: String.t() | nil}]

  @doc """
  The tokens that the sessions of the Card's Engineer used since `since` (Unix seconds), from the tool's own record:
  fresh input, input written to the cache, output, and input read from the cache (conductor#117).
  """
  @callback token_use(card(), since :: integer()) :: {:ok, tokens()} | {:error, term()}

  @doc "True when an Engineer runs on `card`."
  @spec running?(card()) :: boolean()
  def running?(card), do: engineer().running?(card)

  @doc "Starts the Engineer of `card` in its clone, with its first prompt."
  @spec start(card()) :: :ok | {:error, term()}
  def start(card), do: engineer().start(card, first_prompt(card))

  @doc """
  Clears the session of the Engineer of `card`, and gives it its first prompt again. When `review` names a commit whose
  code review failed, the prompt of a failed review, `priv/prompts/engineer/review_failed.md`, follows the first prompt
  (conductor#165).
  """
  @spec fresh_start(card(), String.t() | nil) :: :ok | {:error, term()}
  def fresh_start(card, nil), do: engineer().fresh_start(card, first_prompt(card))

  def fresh_start(card, review),
    do:
      engineer().fresh_start(
        card,
        first_prompt(card) <>
          "\n\n" <> Prompts.fill("engineer/review_failed", card: card, commit: review)
      )

  @doc "Tells the Engineer of `card` that CI ended red on `commit`."
  @spec tell(card(), String.t()) :: :ok | {:error, term()}
  def tell(card, commit), do: engineer().tell(card, commit)

  @doc "Ends the Engineer of `card` when it runs, and removes its clone when the clone holds no work that is not pushed."
  @spec stop(card()) :: :ok | {:error, term()}
  def stop(card), do: engineer().stop(card)

  @doc "Writes the settings of the session of `account`, with the deny rules `lifted` left out."
  @spec write_settings(String.t(), [String.t()]) :: :ok | {:error, term()}
  def write_settings(account, lifted), do: engineer().write_settings(account, lifted)

  @doc "Each running Engineer, with its session and its state line."
  @spec engineers() :: [{card(), String.t(), String.t() | nil}]
  def engineers, do: engineer().engineers()

  @doc "The tokens that the sessions of the Engineer of `card` used since `since` (Unix seconds)."
  @spec token_use(card(), integer()) :: {:ok, tokens()} | {:error, term()}
  def token_use(card, since), do: engineer().token_use(card, since)

  defp engineer, do: Application.fetch_env!(:conductor, :engineer)

  defp first_prompt(card) do
    [_repo, number] = String.split(card, "#", parts: 2)
    Prompts.fill("engineer/first", card: card, number: number)
  end
end
