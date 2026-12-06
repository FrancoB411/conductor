defmodule Conductor.Inputs.Sensors.GitHost.EpicReader do
  @moduledoc """
  Reads the `Epic` Fact of a Card for the GitHost Sensor (conductor#201; guides/architecture/card-lifecycle.md, "Epic
  done"): the Epic that the Card's text names on its `Epic:` line, the Feature under the Epic's `### Epic` heading, and
  the Epic test on the newest commit of the Card's pull request. `Conductor.Core.Epic` reads each part. It reads
  through the GitHost Adapter and changes nothing.

  A Card of no Epic costs no read. A Card of an Epic costs one read of the Epic, and, once its pull request has a
  commit, one read of each of the two files of the Epic test on that commit. An Epic that the Sensor cannot read gives
  one problem, so `SpecValid` fails the Card until the next read finds it: a Card never builds against an Epic that
  Conductor has not read.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Epic
  alias Conductor.Core.Facts.Epic, as: EpicFact

  @doc "The `Epic` Fact of `card`, from `body`, its text, and `head`, the newest commit of its pull request or nil."
  @spec read(String.t(), String.t(), String.t() | nil) :: EpicFact.t()
  def read(card, body, head) do
    case Epic.of(card, body) do
      nil -> %EpicFact{card: card}
      epic -> read_epic(card, epic, head)
    end
  end

  defp read_epic(card, epic, head) do
    case GitHost.card(epic) do
      {:ok, text} ->
        {scenarios, problems} = Epic.feature(epic, text.body)

        %EpicFact{
          card: card,
          epic: epic,
          open?: text.state == "open",
          scenarios: scenarios,
          problems: problems,
          test: test(card, epic, head)
        }

      {:error, _reason} ->
        %EpicFact{card: card, epic: epic, problems: ["the Epic #{epic} cannot be read"]}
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
