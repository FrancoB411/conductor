defmodule Conductor.MeasuresWorld do
  @moduledoc """
  The data that the Performance measures read, for the feature tests of the Progress tray (conductor#581,
  conductor#619). `use Conductor.MeasuresWorld` gives the test these steps:

    * `cards(n)`: `n` new Card names;
    * `merged(card, merged_at, ci \\\\ "success")`: Gitea merged the pull request of `card` at `merged_at`, and the
      statuses of its merge commit on master give `ci`;
    * `action(card, command, result, at)`: one entry of the Action log, as the StateKeeper writes it;
    * `stop(card, cause, began_at, ended_at)`: one ended Stop of `card`, as the StateKeeper writes it;
    * `value_at(today, at, name)`: the value of the measure `name` at the hour that starts at `at`, in `today`, the
      result of the Query of the tray.

  The steps go into the test module, as those of `Conductor.DataCase` do: a test is in no boundary, so it writes the
  tables of the StateKeeper and the merges of the test GitHost.
  """

  defmacro __using__(_opts) do
    quote do
      defp cards(n), do: for(_n <- 1..n, do: "conductor##{System.unique_integer([:positive])}")

      defp merged(card, merged_at, ci \\ "success"),
        do: Conductor.Adapters.GitHost.Fake.put_merge(card, merged_at, "merge-of-#{card}", ci)

      defp action(card, command, result, at) do
        alias Conductor.Runtime.Storage.Action
        alias Conductor.Runtime.Storage.Repo

        Repo.insert!(%Action{
          card: card,
          command: command,
          reason: "test",
          result: result,
          at: at
        })
      end

      defp stop(card, cause, began_at, ended_at) do
        alias Conductor.Runtime.Storage.Repo
        alias Conductor.Runtime.Storage.Stop

        Repo.insert!(%Stop{
          card: card,
          cause: cause,
          began_at: began_at,
          ended_at: ended_at,
          ended_by: "engineer"
        })
      end

      defp value_at(today, at, name) do
        %{measures: measures} = Enum.find(today.hours, &(&1.at == at))
        Enum.find(measures, &(&1.name == name)).value
      end
    end
  end
end
