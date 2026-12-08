defmodule Conductor.Features.Conductor126Test do
  # dendral/conductor#126: the tool policy closes the gaps of its first build. A new session gets the live grants of
  # its Account, and an Engineer's file rules follow git and the Card: a locked file that the Card's Implementation
  # Plan names is no longer denied, and no Card opens a secret file.
  #
  # The steps run the real Claude Code Engineer with its stand-ins (test/support/claude_code_test_setup.ex), and the
  # real hook of its settings, as Claude Code runs it, against a real server of the Endpoint
  # (test/support/hook_server.ex). The Owner sends the grant through the Endpoint, and the steps drain Oban, so
  # ObanUniqueJob writes the settings.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-126.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.HookServer
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    start_supervised!(Fake)
    setup = TestSetup.setup(tmp)
    server = start_supervised!(HookServer)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :api_urls, [HookServer.url(server)])
    )

    :ok = StateKeeper.update(%Column{card: setup.card, column: "Build"})
    {:ok, Map.put(setup, :conn, build_conn())}
  end

  # Scenario: A new session gets the live grants

  defgiven ~r/^the Owner's live grant lifts a rule for an Account\z/,
           _,
           %{conn: conn, card: card} do
    start_session(card)
    line = "the engineer of #{card} may push the branch to master once"
    reply = conn |> as(LinuxUserHeader.owner(), nil) |> command("grant", %{"line" => line})
    assert %{"granted" => %{"rule" => "push_master"}} = json_response(reply, 201)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defwhen ~r/^Conductor starts a new session for that Account\z/, _, %{card: card} do
    # The restart starts a new session in the same clone; its start writes the settings with no rule lifted.
    assert ClaudeCode.restart(card, "You are the Engineer of Card #{card}.", nil) == :ok
    started = session(card)
    assert "Bash(git push *master*)" in deny(started)
    {:ok, %{session: run_session_start(started)}}
  end

  defthen ~r/^the session's settings do not hold that rule\z/, _, %{session: session} do
    refute "Bash(git push *master*)" in deny(session)
    # The other deny rules stay.
    assert "Edit(**/.claude/settings.local.json)" in deny(session)
  end

  # Scenario: The Engineer settings allow a locked file that the Card names

  defgiven ~r/^a Card whose spec names AGENTS.md as a deliverable\z/, _, %{card: card} do
    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: """
        ### Implementation Plan
        - `AGENTS.md`: the Engineer adds the link to the new guide.

        ### Out of Scope
        - `PHOENIX.md`: card 9.
        """
      })

    :ok
  end

  defwhen ~r/^Conductor writes the Engineer's settings\z/, _, %{card: card} do
    {:ok, %{session: start_session(card)}}
  end

  defthen ~r/^the settings do not deny an edit of AGENTS.md\z/, _, %{session: session} do
    refute Enum.any?(deny(session), &(&1 =~ "AGENTS.md"))
    # A locked file that only the Out of Scope names stays denied.
    assert "Edit(**/PHOENIX.md)" in deny(session)
    assert "Write(**/engineering-guidelines.md)" in deny(session)
  end

  # Scenario: No Card opens a git-ignored file

  defgiven ~r/^a Card whose spec names .envrc\z/, _, %{card: card} do
    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: "### Implementation Plan\n- `.envrc`: the Engineer sets the new variable.\n"
      })

    session = start_session(card)
    File.write!(Path.join(session.dir, ".gitignore"), ".envrc\n")
    File.write!(Path.join(session.dir, ".envrc"), "export SECRET=x\n")
    {:ok, %{session: session}}
  end

  defwhen ~r/^the Engineer tries to read .envrc\z/, _, %{session: session} do
    read = %{
      "tool_name" => "Read",
      "tool_input" => %{"file_path" => Path.join(session.dir, ".envrc")}
    }

    edit = %{
      "tool_name" => "Edit",
      "tool_input" => %{"file_path" => Path.join(session.dir, ".envrc")}
    }

    {:ok, %{read: HookServer.run_hook(session, read), edit: HookServer.run_hook(session, edit)}}
  end

  defthen ~r/^the tool policy denies it\z/, _, %{read: read, edit: edit, session: session} do
    for {out, 0} <- [read, edit] do
      assert %{"hookSpecificOutput" => %{"permissionDecision" => "deny"}} = Jason.decode!(out)
    end

    # The settings deny it too, when the hook breaks.
    assert "Read(**/.envrc)" in deny(session)
  end

  # Starts the Engineer of `card`, then runs the SessionStart hook of its settings, as Claude Code does at the start of
  # the session, and runs the jobs that the hook hands. The session's settings and its folder.
  defp start_session(card) do
    assert AISession.start(card, [], nil) == :ok
    run_session_start(session(card))
  end

  # Runs the SessionStart hook of `session`, then the jobs that it hands; the settings after them.
  defp run_session_start(session) do
    input = %{"source" => "startup", "session_id" => "s#{System.unique_integer([:positive])}"}
    # The hook prints the session's context (conductor#81).
    assert {~s({"hookSpecificOutput":) <> _context, 0} =
             HookServer.run_hook(session, input, "SessionStart")

    Oban.drain_queue(queue: :default)
    session(session.card)
  end

  # The Engineer's clone is in the home of its Card's Linux user (conductor#107).
  defp session(card) do
    dir = Place.dir(card)
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    %{card: card, dir: dir, settings: settings}
  end

  defp deny(session), do: session.settings["permissions"]["deny"]

  defp command(conn, name, body) do
    conn
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> post("/api/commands/#{name}", Jason.encode!(body))
  end
end
