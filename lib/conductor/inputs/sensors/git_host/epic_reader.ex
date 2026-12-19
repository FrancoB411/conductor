defmodule Conductor.Inputs.Sensors.GitHost.EpicReader do
  @moduledoc """
  Reads the `Epic` Fact of a Card for the GitHost Sensor (conductor#201, conductor#425; guides/architecture/
  card-lifecycle.md, "Epic done"): the milestone that holds the Card, the Feature in the milestone's description, and
  the Epic test on the newest commit of the Card's pull request. `Conductor.Core.Epic` reads each part. It reads
  through the GitHost Adapter and changes nothing.

  A Card in no milestone costs no read. A Card in a milestone costs one read of the milestone, and, when the milestone
  is an Epic and the pull request has a commit, one read of each of the two files of the Epic test on that commit. A
  plain milestone, with no `gherkin` block, gives the Fact of no Epic. A milestone that the Sensor cannot read gives one
  problem, so `SpecValid` fails the Card until the next read finds it: a Card never builds against a Feature that
  Conductor has not read.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Epic
  alias Conductor.Core.Facts.Epic, as: EpicFact

  @doc """
  The `Epic` Fact of `card`, from `milestone`, the id of the milestone that holds it or nil, and `head`, the newest
  commit of its pull request or nil.
  """
  @spec read(String.t(), pos_integer() | nil, String.t() | nil) :: EpicFact.t()
  def read(card, nil, _head), do: %EpicFact{card: card}

  def read(card, milestone, head) do
    epic = Epic.name(card, milestone)
    {repo, id} = Epic.milestone(epic)

    case GitHost.milestone(repo, Integer.to_string(id)) do
      {:ok, found} ->
        read_epic(card, epic, found, head)

      {:error, _reason} ->
        %EpicFact{
          card: card,
          epic: epic,
          problems: ["the milestone #{epic} cannot be read"]
        }
    end
  end

  defp read_epic(card, epic, found, head) do
    case Epic.feature_text(found.description) do
      nil ->
        %EpicFact{card: card}

      gherkin ->
        {scenarios, problems} = Epic.feature(epic, gherkin)

        %EpicFact{
          card: card,
          epic: epic,
          open?: found.state == "open",
          feature: gherkin,
          scenarios: scenarios,
          problems: problems,
          test: test(card, epic, head)
        }
    end
  end

  # The Epic test on `head`, from the Card's own repo; nil before the pull request has a commit.
  defp test(_card, _epic, nil), do: nil

  defp test(card, epic, head) do
    [repo, _number] = String.split(card, "#", parts: 2)
    {:ok, feature} = GitHost.file(repo, head, Epic.feature_path(epic))
    {:ok, runner} = GitHost.file(repo, head, Epic.runner_path(epic))
    Epic.test(head, feature.text, runner.text)
  end
end
