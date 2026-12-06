defmodule Conductor.Core.Facts.CardTest do
  # dendral/conductor#216: a contract test on the label list of the org and the repo (test/fixtures/gitea_labels.json).
  # The one label that Conductor reads has one scoped name in both, in an exclusive scope.
  use ExUnit.Case, async: true

  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Core.Facts.Card
  alias Conductor.GiteaLabels

  for owner <- ["org", "repo"] do
    test "the #{owner} names the Irreversible label by the one scoped name that Conductor reads" do
      name = GiteaLabels.irreversible(unquote(owner))
      assert Card.irreversible?([name])

      assert %{"exclusive" => true} =
               Enum.find(GiteaLabels.labels(unquote(owner)), &(&1["name"] == name))
    end
  end

  test "Conductor reads the label by its full scoped name only" do
    assert Card.irreversible?(["Building", "change/irreversible"])

    refute Card.irreversible?([
             "Irreversible",
             "irreversible",
             "risk/irreversible",
             "change/Irreversible"
           ])
  end

  test "the tool policy names the label as the Card Fact does" do
    name = GiteaLabels.irreversible("repo")

    removal = %{
      tool: "mcp__gitea__issue_write",
      input: %{"method" => "remove_label"},
      card: "conductor#1",
      label_ids: %{}
    }

    assert ToolPolicy.refuses?(:remove_irreversible, Map.put(removal, :labels, [name]))
    refute ToolPolicy.refuses?(:remove_irreversible, Map.put(removal, :labels, ["Building"]))

    # The old unscoped names are not the label (conductor#216).
    refute ToolPolicy.refuses?(
             :remove_irreversible,
             Map.put(removal, :labels, ["Irreversible", "irreversible"])
           )
  end
end
