defmodule Conductor.Adapters.AISession.ClaudeCode.Place do
  @moduledoc """
  Where the Engineer of a Card runs, and where its files are (conductor#107):

  Each Engineer runs as its Card's Linux user, `card-<repo>-<n>` (`ClaudeCode.CardUser`), in its home: the clone
  `~/<repo>-<n>`, the log `~/<repo>-<n>.log`, and Claude Code's transcripts in `~/.claude/projects`. It has no second
  place (conductor#273).

  The model file of a Card, `<folder>/<repo>-<n>.model`, is in the Engineer folder: Conductor reads it, and the
  Engineer need not.

  The TechLead's session (`:tech_lead`, conductor#291) runs as the Linux user of Conductor, in the folder
  `<folder>/tech-lead`, with the same names beside it: `tech-lead.settings.json`, `tech-lead.state` and
  `tech-lead.model`. Its `tmux` session is `tech-lead`.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardHome
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Config
  alias Conductor.Adapters.AISession.ClaudeCode.PolicySettings
  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser
  alias Conductor.Scope

  @typedoc "The session of a Card's Engineer, named by its Card, or the TechLead's session (conductor#291)."
  @type session :: String.t() | :tech_lead

  @doc "The Linux user of the session: `:conductor` for the TechLead, `{:card, card}` for a Card's Engineer."
  @spec user(session()) :: SessionUser.t()
  def user(:tech_lead), do: :conductor
  def user(card), do: {:card, card}

  @doc "`command`, run as the Linux user of the Engineer of `card`."
  @spec command(session(), {atom(), [String.t()]}) :: term()
  def command(card, command), do: SessionUser.command(user(card), command)

  @doc """
  The folder of the session: `<home>/<repo>-<n>`, the clone of a Card in the home of its Linux user, or
  `<folder>/tech-lead` for the TechLead. The log of a Card is this path with `.log`.
  """
  @spec dir(session()) :: Path.t()
  def dir(:tech_lead), do: Path.join(Config.setting(:folder), "tech-lead")
  def dir(card), do: Path.join(CardUser.home(card), dash(card))

  @doc "Makes the folder of the TechLead's session, `<folder>/tech-lead`, when it is not there, and gives it."
  @spec tech_lead_dir() :: {:ok, Path.t()} | {:error, term()}
  def tech_lead_dir do
    dir = dir(:tech_lead)

    case SessionUser.make_dir(:conductor, dir) do
      :ok -> {:ok, dir}
      {:error, reason} -> {:error, {:tech_lead_folder, dir, reason}}
    end
  end

  @doc "The model file of the session, in the Engineer folder: `<folder>/<repo>-<n>.model` or `<folder>/tech-lead.model`."
  @spec model_file(session()) :: Path.t()
  def model_file(:tech_lead), do: dir(:tech_lead) <> ".model"
  def model_file(card), do: Path.join(Config.setting(:folder), dash(card) <> ".model")

  @doc """
  The folder of the transcripts of Claude Code of the Linux user of the session: Claude Code's own folder in the home
  of Conductor's user for the TechLead, who runs as that user (conductor#94), else in the home of `card`'s user.
  """
  @spec projects(session()) :: Path.t()
  def projects(:tech_lead), do: Path.expand("~/.claude/projects")
  def projects(card), do: Path.join(CardUser.home(card), ".claude/projects")

  @doc """
  The skills folder of Claude Code of the Linux user of the session (`ClaudeCode.Skills`): beside the Claude login of
  Conductor's user for the TechLead, who runs as that user, else in the home of `card`'s user.
  """
  @spec skills(session()) :: Path.t()
  def skills(:tech_lead), do: Path.join(Path.dirname(claude_login()), "skills")
  def skills(card), do: Path.join(CardUser.home(card), ".claude/skills")

  @doc """
  The `tmux` session of `card`: `card-<repo>-<n>` in lowercase (`Scope.engineer_name/1`); `tech-lead` for the
  TechLead.
  """
  @spec session(session()) :: String.t()
  def session(:tech_lead), do: "tech-lead"
  def session(card), do: Scope.engineer_name(card)

  @doc "The repo that the clone of `card` comes from: `<repo_base>/<repo>.git`."
  @spec source(String.t()) :: String.t()
  def source(card) do
    [repo, _number] = String.split(card, "#", parts: 2)
    "#{Config.setting(:repo_base)}/#{repo}.git"
  end

  @doc "The Claude login of the Linux user of Conductor (`claude_login`), which each Engineer gets a copy of."
  @spec claude_login() :: Path.t()
  def claude_login, do: Path.expand(Config.setting(:claude_login))

  @doc "The settings file of Claude Code of the Linux user of Conductor (`claude_settings`)."
  @spec claude_settings() :: Path.t()
  def claude_settings, do: Path.expand(Config.setting(:claude_settings))

  @doc """
  The place of `session` for its settings (`PolicySettings.session()`), by `config`; `:none` for a Card whose Linux
  user has no home, so no session to write.
  """
  @spec policy_session(session(), keyword()) ::
          {:ok, PolicySettings.session()} | :none | {:error, term()}
  def policy_session(:tech_lead, config), do: PolicySettings.tech_lead_session(config)
  def policy_session(card, _config), do: engineer_session(card)

  @doc """
  The folder of `session` and the Linux user who reads it: `<folder>/tech-lead` as the Linux user of Conductor for
  the TechLead, the clone as the Engineer's user for a Card.
  """
  @spec session_dir(session()) :: {Path.t(), SessionUser.t()}
  def session_dir(session), do: {dir(session), user(session)}

  # The path comes from the app's config and the Card's repo and number.
  # sobelow_skip ["Traversal.FileModule"]
  defp engineer_session(card) do
    if SessionUser.dir?(:conductor, CardUser.home(card)) do
      script = CardHome.script(card, "api_hook.sh")

      {:ok,
       %{
         dir: dir(card),
         script: script,
         token_file: CardHome.token_file(card),
         user: user(card)
       }}
    else
      :none
    end
  end

  defp dash(card), do: CardUser.dash(card)
end
