defmodule Mix.Tasks.Guidelines.Check do
  @shortdoc "Fails when engineering-guidelines.md differs from the app template's"
  @moduledoc """
  Fails, and names the app, when this app's `engineering-guidelines.md` differs from the app template's
  (app-template#13). CI runs it on every PR (`.gitea/workflows/pr-qa.yml`).

      GITEA_TOKEN=... mix guidelines.check --app dendral/<repo> --server <gitea root url>

  The app template itself needs neither the server nor the token: its copy is the source.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor

  alias Conductor.Guidelines

  @impl Mix.Task
  def run(argv) do
    {opts, _, _} = OptionParser.parse(argv, strict: [app: :string, server: :string])
    # A missing input gives no verdict, never a pass.
    app = opts[:app] || Mix.raise("guidelines.check needs --app <owner/repo>")
    Application.ensure_all_started(:req)

    case Guidelines.check(app, server: opts[:server], token: System.get_env("GITEA_TOKEN")) do
      :ok ->
        Mix.shell().info("#{Guidelines.file_name()} of #{app} matches #{Guidelines.template()}'s")

      {:error, message} ->
        Mix.raise(message)
    end
  end
end
