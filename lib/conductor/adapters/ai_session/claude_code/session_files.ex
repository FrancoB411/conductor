defmodule Conductor.Adapters.AISession.ClaudeCode.SessionFiles do
  @moduledoc """
  The files of a session: what Conductor writes before the session starts, the settings of the tool policy
  (`ClaudeCode.PolicySettings`, conductor#72) with the skills of dendral/guides (`ClaudeCode.Skills`, conductor#624), and
  the facts of a file in the clone of a Card (conductor#126).
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardHome
  alias Conductor.Adapters.AISession.ClaudeCode.Clone
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.PolicySettings
  alias Conductor.Adapters.AISession.ClaudeCode.Programs
  alias Conductor.Adapters.AISession.ClaudeCode.Settings
  alias Conductor.Adapters.AISession.ClaudeCode.Skills

  @doc """
  Writes the files that the TechLead's session in `dir` needs before it starts, by `config`: the answers of the one-time
  dialogs, its skills, and its MCP config. Gives the `claude` flags that load the MCP config. The settings job writes
  the settings later, and Claude Code reads its skills at the start, so the skills come here too.
  """
  @spec before_tech_lead(Path.t(), keyword()) :: {:ok, [String.t()]} | {:error, term()}
  def before_tech_lead(dir, config) do
    with :ok <- Settings.accept_dialogs(Place.claude_settings(), dir, :conductor, %{}),
         :ok <- Skills.write(:tech_lead),
         do: PolicySettings.conductor_server(config)
  end

  @doc """
  Makes the Linux user of `card` and writes the files that its Engineer needs before it starts, by `config`: its home,
  its clone in `dir`, unless the folder holds one, then its settings and its skills. Stops at the first step that fails.

  The settings lift no rule and deny no locked file yet: the SessionStart hook of the session hands the write with the
  live grants and the Card's locked files (conductor#126).
  """
  @spec before_engineer(String.t(), Path.t(), keyword()) :: :ok | {:error, term()}
  def before_engineer(card, dir, config) do
    with :ok <- CardHome.write(card, dir, config),
         :ok <- Programs.run_all(Clone.commands(Place.source(card), dir, Place.user(card))),
         do: write(card, [], [], config)
  end

  @doc "The file facts of `path` for the Engineer of `card` (`Clone.file_facts/3`)."
  @spec file_facts(String.t(), String.t()) :: Conductor.Adapters.AISession.file_facts()
  def file_facts(card, path), do: Clone.file_facts(Place.dir(card), path, Place.user(card))

  @doc """
  Writes the settings of `session`, then copies its skills: a grant that lifts a rule never waits on the read of the
  skills. A Card whose Linux user has no home has no session to write.
  """
  @spec write(Place.session(), [String.t()], [String.t()], keyword()) :: :ok | {:error, term()}
  def write(session, lifted, locked, config) do
    with {:ok, place} <- Place.policy_session(session, config),
         :ok <- PolicySettings.write(session, lifted, locked, config, place) do
      Skills.write(session)
    else
      :none -> :ok
      error -> error
    end
  end
end
