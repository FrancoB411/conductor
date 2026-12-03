defmodule Conductor.Adapters.Engineer do
  @moduledoc """
  Starts the Engineer of a Card, gives it a Fresh Start, and tells it that CI ended red (guides/architecture/modules.md,
  section 7). The StartEngineer, FreshStart and TellEngineer Commands act through it.

  Each AI coding tool is one module that implements this behaviour, as each Git host is one module of the GitHost
  Adapter. The module builds every command it runs in Elixir: no shell script, and no command string in config. The
  config names the module in use (`config :conductor, :engineer`): `Conductor.Adapters.Engineer.ClaudeCode`
  (`engineer/claude_code.ex`). The tests name the test Engineer (`test/support/fake_engineer.ex`).
  """

  require Logger

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @doc "True when an Engineer runs on the Card. The answer outlives a Conductor restart."
  @callback running?(card()) :: boolean()

  @doc "Starts the Engineer of the Card in the Card's own clone."
  @callback start(card()) :: :ok | {:error, term()}

  @doc "Clears the session of the Card's running Engineer, then gives it its first prompt again."
  @callback fresh_start(card()) :: :ok | {:error, term()}

  @doc "Tells the Card's running Engineer that CI ended red on `commit`, and keeps its session."
  @callback tell(card(), commit :: String.t()) :: :ok | {:error, term()}

  @doc """
  Writes the settings of the session of `account` (the TechLead's, or a Card's Engineer's): the deny rules of the
  tool policy but those of `lifted`, and the hook that asks the API before each tool call (conductor#72).
  """
  @callback write_settings(account :: String.t(), lifted :: [String.t()]) ::
              :ok | {:error, term()}

  @doc "True when an Engineer runs on `card`."
  @spec running?(card()) :: boolean()
  def running?(card), do: engineer().running?(card)

  @doc "Starts the Engineer of `card` in its clone."
  @spec start(card()) :: :ok | {:error, term()}
  def start(card), do: engineer().start(card)

  @doc "Clears the session of the Engineer of `card`, and gives it its first prompt again."
  @spec fresh_start(card()) :: :ok | {:error, term()}
  def fresh_start(card), do: engineer().fresh_start(card)

  @doc "Tells the Engineer of `card` that CI ended red on `commit`."
  @spec tell(card(), String.t()) :: :ok | {:error, term()}
  def tell(card, commit), do: engineer().tell(card, commit)

  @doc """
  Writes the settings of the TechLead's session at Conductor's start (conductor#72). A failed write stops no start: it
  logs the reason, and the API still refuses each refused command of the TechLead.
  """
  # shortcut: the start lifts no rule of a live grant of the TechLead; upgrade: the start reads the live grants.
  @spec write_tech_lead_settings() :: :ok
  def write_tech_lead_settings do
    case write_settings(Conductor.Scope.tech_lead_account(), []) do
      :ok -> :ok
      {:error, reason} -> Logger.error("the TechLead's settings: #{inspect(reason)}")
    end
  end

  @doc "Writes the settings of the session of `account`, with the deny rules `lifted` left out."
  @spec write_settings(String.t(), [String.t()]) :: :ok | {:error, term()}
  def write_settings(account, lifted), do: engineer().write_settings(account, lifted)

  defp engineer, do: Application.fetch_env!(:conductor, :engineer)
end
