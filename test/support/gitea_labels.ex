defmodule Conductor.GiteaLabels do
  @moduledoc """
  The label list of the org and of conductor in Gitea (test/fixtures/gitea_labels.json; conductor#216): the name of
  each label, and whether its scope is exclusive. The list holds the names after the TechLead's rename of the
  Irreversible label to `change/irreversible`, which the TechLead runs by API right after the deploy of conductor#216.
  """

  @path "test/fixtures/gitea_labels.json"

  @doc ~s(The labels of `owner`, `"org"` or `"repo"`, as `%{"name" => name, "exclusive" => exclusive}`.)
  @spec labels(String.t()) :: [map()]
  def labels(owner), do: @path |> File.read!() |> Jason.decode!() |> Map.fetch!(owner)

  @doc ~s(The one label of `owner` whose words are "irreversible", in any case and in any scope.)
  @spec irreversible(String.t()) :: String.t()
  def irreversible(owner) do
    [name] =
      for %{"name" => name} <- labels(owner),
          name |> String.split(["/", ":"]) |> List.last() |> String.downcase() == "irreversible",
          do: name

    name
  end
end
