defmodule Conductor.Features.Conductor216Test do
  # dendral/conductor#216: Conductor reads the input label by its full scoped name, `change/irreversible`, so the org
  # label and the repo label read as one. The steps drive the real Gitea Adapter and the GitHost Sensor through the
  # Gitea twin (test/support/adapters/git_host/gitea/twin.ex). The label names come from the label list of the org and
  # the repo (test/fixtures/gitea_labels.json).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-216.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.CheckSteps.Reversible
  alias Conductor.GiteaLabels
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok
  end

  # Scenario: The repo and org labels read as one

  defgiven ~r/^a Card with the org label irreversible and no repo label\z/, _, _ do
    org_label = GiteaLabels.irreversible("org")
    {:ok, %{card: labeled_card([org_label]), org_label: org_label}}
  end

  defwhen ~r/^the Reversible CheckStep runs\z/, _, %{card: card} do
    {:ok, %{result: Reversible.check(StateKeeperReads.facts(card))}}
  end

  defthen ~r/^it gives Fail, as for the repo label Irreversible\z/, _, %{
    result: result,
    org_label: org_label
  } do
    assert result == :fail

    repo_label = GiteaLabels.irreversible("repo")
    assert repo_label == org_label
    assert Reversible.check(StateKeeperReads.facts(labeled_card([repo_label]))) == :fail

    # A Card with the old unscoped names passes: Conductor reads the label by its full scoped name only.
    assert Reversible.check(
             StateKeeperReads.facts(labeled_card(["Irreversible", "irreversible"]))
           ) == :pass
  end

  # A Card of its own repository with `labels`, which the GitHost Sensor has read once.
  defp labeled_card(labels) do
    card = Twin.add_card("labels-#{System.unique_integer([:positive])}")
    Enum.each(labels, &Twin.label(card, &1))
    :ok = Sensors.GitHost.read(card)
    card
  end
end
