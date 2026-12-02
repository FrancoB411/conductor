defmodule Conductor.Features.Conductor71Test do
  # dendral/conductor#71: a Check runs again when any Fact it reads changes. The Fingerprinter hashes every Fact that a
  # CheckStep names, and the StateKeeper reuses a saved result while that fingerprint stays the same.
  # Each step runs the real Fingerprinter, the real StateKeeper and the real fingerprint lists check.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and it writes to the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-71.feature"

  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.FingerprintLists
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  # Scenario: The same Facts give the same fingerprint

  defgiven ~r/^a CheckStep and its Facts\z/, _, _state do
    {:ok, %{step: Conductor.CardTextCheckStep, text: "### Story\nThe Owner moves the Card.\n"}}
  end

  defwhen ~r/^the Fingerprinter hashes them twice, once with CRLF line ends and trailing spaces\z/,
          _,
          %{step: step, text: text} do
    windows = "### Story  \r\nThe Owner moves the Card. \r\n"

    {:ok,
     %{
       fingerprints: [
         Fingerprinter.fingerprint(step, %{card_text: text}),
         Fingerprinter.fingerprint(step, %{card_text: windows})
       ]
     }}
  end

  defthen ~r/^both fingerprints are the same v1 hash\z/, _, %{fingerprints: [first, second]} do
    assert first == second
    assert first =~ ~r/\Av1:[0-9a-f]{64}\z/
    :ok
  end

  # Scenario: A changed Fact runs the Check again
  # Scenario: A Fact the Check does not read changes nothing

  # CI failed on the newest commit of the Card's pull request, so the StateKeeper saved the result Fail of CIGreen.
  defgiven ~r/^a CheckStep with a saved result\z/, _, %{card: card} do
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = StateKeeper.update(%PullRequest{card: card, number: 7, head: "c1", ci: "failure"})
    assert %{result: :fail} = saved = StateKeeperReads.results(card)[CIGreen]
    {:ok, %{saved: saved}}
  end

  # CI runs again on the same commit and passes: the pull request changes, and its newest commit does not.
  defwhen ~r/^one Fact it reads changes and the newest commit stays the same\z/, _, %{card: card} do
    :ok = StateKeeper.update(%PullRequest{card: card, number: 7, head: "c1", ci: "success"})
  end

  defthen ~r/^the StateKeeper runs the CheckStep again\z/, _, %{card: card, saved: saved} do
    assert %{result: :pass, fingerprint: fingerprint} = StateKeeperReads.results(card)[CIGreen]
    refute fingerprint == saved.fingerprint
    assert StateKeeperReads.facts(card).pull_request.head == "c1"
    assert StateKeeperReads.stage(card) == :review
    :ok
  end

  # The Owner drags the Card into another column; CIGreen does not read the column. A pure CheckStep gives the same
  # result each time, so the step first marks the saved result Pass: only a reuse keeps that mark.
  defwhen ~r/^a Fact that the CheckStep does not read changes\z/, _, %{card: card} do
    :ok = StateKeeperReads.replace_result(card, CIGreen, :pass)
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
  end

  defthen ~r/^the StateKeeper reuses the saved result\z/, _, %{card: card, saved: saved} do
    assert StateKeeperReads.results(card)[CIGreen] == %{saved | result: :pass}
    # A new run of CIGreen on the failed CI would keep the Card in Build.
    assert StateKeeperReads.stage(card) == :review
    :ok
  end

  # Scenario: A CheckStep that names no Facts fails the build

  defgiven ~r/^a CheckStep module that does not name the Facts it reads\z/, _, _state do
    {:ok, %{module: Conductor.UnnamedCheckStep}}
  end

  # The architecture test runs the same check on the CheckSteps of lib/ (test/architecture/fingerprint_lists_test.exs).
  defwhen ~r/^the architecture test runs\z/, _, %{module: module} do
    {:ok, %{check: FingerprintLists.check([CIGreen, module])}}
  end

  defthen ~r/^the build fails and names the module\z/, _, %{check: check} do
    assert {:error, message} = check
    assert message =~ "Conductor.UnnamedCheckStep"
    refute message =~ "CIGreen"
    :ok
  end
end
