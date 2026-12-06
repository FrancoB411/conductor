defmodule Conductor.Adapters.AISession.ClaudeCode.Place do
  @moduledoc """
  Where the Engineer of a Card runs, and where its files are (conductor#107):

  - As the Card's Linux user, `card-<repo>-<n>` (`ClaudeCode.CardUser`), in its home: the clone `~/<repo>-<n>`, the
    hooks file `~/<repo>-<n>.settings.json`, the state line `~/<repo>-<n>.state`, the log `~/<repo>-<n>.log`, and
    Claude Code's transcripts in `~/.claude/projects`. Each Engineer that Conductor starts runs here.
  - As the Linux user of Conductor, in the Engineer folder `folder`: the same names in that folder. An Engineer that a
    copy of Conductor before conductor#107 started runs here, until it stops. Such a Card has a clone in the Engineer
    folder, and its Linux user has no home.

  The model file of a Card, `<folder>/<repo>-<n>.model`, stays in the Engineer folder for both: Conductor reads it,
  and the Engineer need not.

  The TechLead's session (`:tech_lead`, conductor#291) runs as the Linux user of Conductor, in the folder
  `<folder>/tech-lead`, with the same names beside it: `tech-lead.settings.json`, `tech-lead.state` and
  `tech-lead.model`. Its `tmux` session is `tech-lead`.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.CardHome
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.Config
  alias Conductor.Adapters.AISession.ClaudeCode.Hook
  alias Conductor.Adapters.AISession.ClaudeCode.PolicySettings
  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser

  @typedoc "The session of a Card's Engineer, named by its Card, or the TechLead's session (conductor#291)."
  @type session :: String.t() | :tech_lead

  @doc """
  The Linux user of the session: `:conductor` for the TechLead and in the Engineer folder, else `{:card, card}`.
  """
  @spec user(session()) :: SessionUser.t()
  def user(:tech_lead), do: :conductor

  def user(card) do
    if SessionUser.dir?(:conductor, Path.join(dir(card, :conductor), ".git")) and
         not SessionUser.dir?(:conductor, CardUser.home(card)),
       do: :conductor,
       else: {:card, card}
  end

  @doc "`command`, run as the Linux user of the Engineer of `card`."
  @spec command(session(), {atom(), [String.t()]}) :: term()
  def command(card, command), do: SessionUser.command(user(card), command)

  @doc """
  The clone of `card` for `user`: `<folder>/<repo>-<n>` for the Linux user of Conductor, `<home>/<repo>-<n>` for the
  Card's. The hooks file, the state line and the log are this path with `.settings.json`, `.state` and `.log`.
  """
  @spec dir(session(), SessionUser.t()) :: Path.t()
  def dir(:tech_lead, :conductor), do: Path.join(Config.setting(:folder), "tech-lead")
  def dir(card, :conductor), do: Path.join(Config.setting(:folder), dash(card))
  def dir(card, {:card, card}), do: Path.join(CardUser.home(card), dash(card))

  @doc "Makes the folder of the TechLead's session, `<folder>/tech-lead`, when it is not there, and gives it."
  @spec tech_lead_dir() :: {:ok, Path.t()} | {:error, term()}
  def tech_lead_dir do
    dir = dir(:tech_lead, :conductor)

    case SessionUser.make_dir(:conductor, dir) do
      :ok -> {:ok, dir}
      {:error, reason} -> {:error, {:tech_lead_folder, dir, reason}}
    end
  end

  @doc "The model file of `card`, in the Engineer folder."
  @spec model_file(session()) :: Path.t()
  def model_file(card), do: dir(card, :conductor) <> ".model"

  @doc "The folder of the transcripts of Claude Code for `user`."
  @spec projects(SessionUser.t()) :: Path.t()
  def projects(:conductor), do: Config.setting(:claude_projects)
  def projects({:card, card}), do: Path.join(CardUser.home(card), ".claude/projects")

  @doc "The `tmux` session of `card`: `card-<repo>-<n>`; `tech-lead` for the TechLead."
  @spec session(session()) :: String.t()
  def session(:tech_lead), do: "tech-lead"
  def session(card), do: "card-" <> dash(card)

  @doc "The repo that the clone of `card` comes from: `<repo_base>/<repo>.git`."
  @spec source(String.t()) :: String.t()
  def source(card) do
    [repo, _number] = String.split(card, "#", parts: 2)
    "#{Config.setting(:repo_base)}/#{repo}.git"
  end

  @doc "The settings file of Claude Code of the Linux user of Conductor (`claude_settings`)."
  @spec claude_settings() :: Path.t()
  def claude_settings, do: Path.expand(Config.setting(:claude_settings))

  @doc """
  The place of the session of `account` for its settings (`PolicySettings.session()`), by `config`; `:none` for a
  Card whose Linux user has no home, so no session to write.
  """
  @spec policy_session(String.t(), keyword()) ::
          {:ok, PolicySettings.session()} | :none | {:error, term()}
  def policy_session(account, config) do
    case PolicySettings.card(account) do
      nil -> PolicySettings.tech_lead_session(config)
      card -> engineer_session(card, user(card), config)
    end
  end

  @doc """
  The folder of the session of `account` and the Linux user who reads it: `<folder>/tech-lead` as the Linux user of
  Conductor for the TechLead, the clone as the Engineer's user for a Card.
  """
  @spec session_dir(String.t()) :: {Path.t(), SessionUser.t()}
  def session_dir(account) do
    case PolicySettings.card(account) do
      nil -> {dir(:tech_lead, :conductor), :conductor}
      card -> card |> user() |> then(&{dir(card, &1), &1})
    end
  end

  defp engineer_session(card, :conductor, config) do
    with {:ok, script} <- Hook.install(config) do
      token_file = Conductor.Tokens.file(dash(card))

      {:ok,
       %{dir: dir(card, :conductor), script: script, token_file: token_file, user: :conductor}}
    end
  end

  # The path comes from the app's config and the Card's repo and number.
  # sobelow_skip ["Traversal.FileModule"]
  defp engineer_session(card, user, _config) do
    if SessionUser.dir?(:conductor, CardUser.home(card)) do
      script = CardHome.script(card, "api_hook.sh")

      {:ok,
       %{dir: dir(card, user), script: script, token_file: CardHome.token_file(card), user: user}}
    else
      :none
    end
  end

  defp dash(card), do: String.replace(card, "#", "-")
end
