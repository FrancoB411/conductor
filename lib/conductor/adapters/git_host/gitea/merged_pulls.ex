defmodule Conductor.Adapters.GitHost.Gitea.MergedPulls do
  @moduledoc """
  Reads one pull request of Gitea's search of the org's closed pull requests, for `Gitea.merges/2` (conductor#581): its
  Card, its repo, its number and the time of its merge, when Gitea merged it in the period and its body names a Card.
  Pure functions of Gitea's answer, as `Gitea.Workflows` reads a CI file.

  The Card comes from the first line of the body. `Closes #<n>` names an issue of the pull request's own repo, the form
  that links it in Gitea. `Closes <org>/<repo>#<n>` names an issue of any repo: a Card of the org is `<repo>#<n>`, and
  a Card of another org keeps its org, `<org>/<repo>#<n>`.
  """

  @doc """
  The merge of `pull`, one item of the search, as a list of one; none when the pull request is of another org than
  `org`, has no merge from `from` (included) to `to` (excluded), or names no Card on the first line of its body.

      iex> pull = %{
      ...>   "number" => 601,
      ...>   "repository" => %{"full_name" => "dendral/conductor"},
      ...>   "pull_request" => %{"merged" => true, "merged_at" => "2026-12-19T16:53:47Z"},
      ...>   "body" => "Closes #595\\n\\nCard 595"
      ...> }
      iex> Conductor.Adapters.GitHost.Gitea.MergedPulls.merge(pull, "dendral", ~U[2026-12-19 16:00:00Z], ~U[2026-12-19 17:00:00Z])
      [%{card: "conductor#595", merged_at: ~U[2026-12-19 16:53:47Z], repo: "conductor", number: 601}]
  """
  @spec merge(map(), String.t(), DateTime.t(), DateTime.t()) :: [
          %{card: String.t(), merged_at: DateTime.t(), repo: String.t(), number: pos_integer()}
        ]
  def merge(pull, org, from, to) do
    with %{"repository" => %{"full_name" => full_name}, "number" => number} <- pull,
         [^org, repo] <- String.split(full_name, "/", parts: 2),
         %DateTime{} = merged_at <- merged_at(pull),
         true <- within?(merged_at, from, to),
         card when is_binary(card) <- card(pull["body"] || "", org, repo) do
      [%{card: card, merged_at: merged_at, repo: repo, number: number}]
    else
      _other -> []
    end
  end

  @doc "The `since` of the search for the merges from `from`: Gitea reads an RFC 3339 time."
  @spec since(DateTime.t()) :: String.t()
  def since(from), do: DateTime.to_iso8601(from)

  @doc "The order of the merges: the oldest merge first."
  @spec order(%{merged_at: DateTime.t()}) :: integer()
  def order(%{merged_at: merged_at}), do: DateTime.to_unix(merged_at)

  # The time of the merge, to the second; nil for a pull request with none.
  defp merged_at(pull) do
    case DateTime.from_iso8601(get_in(pull, ["pull_request", "merged_at"]) || "") do
      {:ok, at, _offset} -> DateTime.truncate(at, :second)
      {:error, _reason} -> nil
    end
  end

  defp within?(at, from, to),
    do: DateTime.compare(at, from) != :lt and DateTime.compare(at, to) == :lt

  # The Card that the first line of a body closes; nil for a first line that names none.
  defp card(body, org, repo) do
    first = body |> String.split("\n", parts: 2) |> hd()

    case Regex.run(~r/\A\s*closes\s+(?:([\w.-]+)\/([\w.-]+))?#(\d+)\b/i, first) do
      [_line, "", "", number] -> "#{repo}##{number}"
      [_line, ^org, other, number] -> "#{other}##{number}"
      [_line, owner, other, number] -> "#{owner}/#{other}##{number}"
      nil -> nil
    end
  end
end
