defmodule Conductor.Commands.StartEngineer do
  @moduledoc """
  Starts the Engineer of a Card: the fix Command of the CheckStep `PullRequestOpen` (docs/decisions/0005-engineer-start.md).

  The Card `<repo>#<n>` gets one clone, `<folder>/<repo>-<n>`, and one `tmux` session, `card-<repo>-<n>`, that runs the
  configured Engineer command in the clone. Then the Card gets the `Building` label. The session is the guard: when it
  runs already, the Command makes no clone and starts no session, so a restart of Conductor never starts a second
  Engineer. A session outlives a Conductor restart, and one Shell call answers whether it runs.

  Config (`config :conductor, Conductor.Commands.StartEngineer`): `folder` (the folder of the clones), `command` (the
  Engineer command; Conductor knows no AI tool, so any tool runs) and `repo_base` (the clone URL of a repo is
  `<repo_base>/<repo>.git`). It asks the Authorizer first; only the system Scope and the Owner may start an Engineer.
  """

  use Conductor.Command

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.Shell
  alias Conductor.Authorizer
  alias Conductor.Scope

  @label "Building"

  @doc "Starts the Engineer of `card` once, when `scope` may start it, and adds the `Building` label."
  @spec run(Scope.t(), %{card: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card}) do
    with :ok <- Authorizer.authorize(scope, :start_engineer, card),
         :ok <- ensure_session(card),
         do: GitHost.add_label(card, @label)
  end

  # Clones and starts the session, unless the session runs. The label comes after, each time, so a failed label add
  # retries with no second Engineer.
  defp ensure_session(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    session = "card-#{repo}-#{number}"

    if Shell.session?(session) do
      :ok
    else
      dir = Path.join(setting(:folder), "#{repo}-#{number}")

      with {:ok, command} <- command(),
           :ok <- Shell.clone("#{setting(:repo_base)}/#{repo}.git", dir),
           do: Shell.start_session(session, dir, command)
    end
  end

  defp command do
    case setting(:command) do
      command when is_binary(command) and command != "" -> {:ok, command}
      _none -> {:error, :no_engineer_command}
    end
  end

  defp setting(key), do: :conductor |> Application.get_env(__MODULE__, []) |> Keyword.get(key)
end
