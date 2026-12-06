defmodule Conductor.Features.Conductor160Test do
  # dendral/conductor#160: Conductor takes a Card's pull request from Gitea's own link, the `pull_ref` item of the
  # Card's timeline that Gitea sets to `closes`, and never from a rule of its own. The steps drive the real Gitea
  # Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), which links a pull request to a Card
  # by Gitea's rule: a close keyword with `#<n>` or `<owner>/<repo>#<n>`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-160.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.StateKeeperReads

  # Fri 2026-12-04, 11:17 AM EST: the Engineer of conductor#141 ends its turn with its pull request open.
  @t0 ~U[2026-12-04 16:17:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)

    # The StateKeeper keeps the Cards of every test by name, so each scenario names a repository of its own.
    card = Twin.add_card("links-#{System.unique_integer([:positive])}")
    Twin.move(card, "Build")
    tick(card)
    {:ok, %{card: card, n: number(card)}}
  end

  # Scenario: The short form links and closes

  defgiven ~r/^an open pull request in the Card's repo whose body says "Closes #<n>"\z/,
           _,
           %{card: card, n: n} do
    Twin.open_pull_request(card, "c0ffee1", [], body: "Closes ##{n}\n\nThe Engineer's work.")
    Twin.ci(card, "success")
    {:ok, %{pull: Twin.pull_request(card).number}}
  end

  # Scenario: A form the GitHost does not close on is a Stop

  defgiven ~r/^an open pull request on branch "\*\/<n>-\*" whose body says "Closes conductor#<n>"\z/,
           _,
           %{card: card} do
    open_unlinked(card)

    # The Engineer, which Conductor started at the move into Build, ended its turn: it waits.
    FakeAISession.write_line(card, stop_line(@t0, "PR open."))
    {:ok, %{pull: Twin.pull_request(card).number}}
  end

  # Scenario: An edit that removes the keyword removes the link

  defgiven ~r/^a pull request whose link the GitHost set to "neutered"\z/, _, %{card: card, n: n} do
    Twin.open_pull_request(card, "c0ffee1", [], body: "Closes ##{n}\n\nThe Engineer's work.")
    Twin.edit_pull_body(card, "The Engineer's work, for ##{n}.")
    assert Twin.link(card) == "neutered"
    :ok
  end

  defwhen ~r/^Conductor reads the Card\z/, _, %{card: card} do
    tick(card)
    :ok
  end

  defthen ~r/^the Card's Facts name that pull request\z/, _, %{card: card, pull: pull} do
    assert %{number: ^pull, head: "c0ffee1", merged: false} =
             StateKeeperReads.facts(card).pull_request

    :ok
  end

  # Conductor moves the green Card into Review, merges its pull request, and Gitea closes the Card on the merge.
  defthen ~r/^the Card moves to Done when the pull request merges\z/, _, %{card: card} do
    tick(card)
    tick(card)
    assert %{merged: true} = Twin.pull_request(card)
    assert StateKeeperReads.stage(card) == :done
    assert Twin.column(card) == "Done"
    assert Twin.state(card) == "closed"
  end

  defthen ~r/^the Card's Facts name no pull request\z/, _, %{card: card} do
    assert StateKeeperReads.facts(card).pull_request.number == nil
    assert StateKeeperReads.stage(card) == :build
    :ok
  end

  defthen ~r/^Conductor records a Stop "pull-request-unlinked" that names the pull request and the form "Closes #<n>"\z/,
          _,
          %{card: card, n: n, pull: pull} do
    StopsPass.run(DateTime.add(@t0, 60))
    assert {:ok, [stop]} = Stops.of_card(card)
    assert stop.cause == "pull-request-unlinked"
    assert stop.text =~ "pull request ##{pull}"
    assert stop.text =~ "`Closes ##{n}`"
  end

  # Scenario: The repair closes a Card whose merged pull request lost its link

  defgiven ~r/^an open Card with a merged pull request on branch "\*\/<n>-\*" and no "closes" link\z/,
           _,
           %{card: card} do
    open_unlinked(card)
    Twin.owner_merges(card)
    assert Twin.state(card) == "open"
    {:ok, %{pull: Twin.pull_request(card).number}}
  end

  # The repair prints its result to the test's Mix shell, not to the terminal.
  defwhen ~r/^the repair runs\z/, _, _ do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)

    try do
      Mix.Tasks.Conductor.RepairLinks.run([])
    after
      Mix.shell(shell)
    end

    assert_received {:mix_shell, :info, ["The repair of conductor#160 ran." <> _]}
    :ok
  end

  defthen ~r/^the Card is closed with a comment that names the pull request, and it reaches Done\z/,
          _,
          %{card: card, pull: pull} do
    assert Twin.state(card) == "closed"
    assert [comment] = Twin.comments(card)
    assert comment =~ ~r/pull request ##{pull}\b/i
    assert Twin.column(card) == "Done"
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # The Engineer opens a pull request on the Card's branch whose body says `Closes <repo>#<n>`, a form that Gitea does
  # not link.
  defp open_unlinked(card) do
    Twin.open_pull_request(card, "c0ffee1", [],
      body: "Closes #{card}\n\nThe Engineer's work.",
      branch: "feature/#{number(card)}-links"
    )
  end

  defp number(card), do: card |> String.split("#") |> List.last() |> String.to_integer()

  # The state line that the Stop hook writes at `at`, with the Engineer's last message.
  defp stop_line(at, message),
    do:
      Jason.encode!(%{
        "at" => DateTime.to_unix(at),
        "input" => %{"hook_event_name" => "Stop", "last_assistant_message" => message}
      })
end
