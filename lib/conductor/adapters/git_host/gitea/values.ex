defmodule Conductor.Adapters.GitHost.Gitea.Values do
  @moduledoc """
  Turns values of a Gitea answer into those of the GitHost Adapter: the text of a file, the changed Cards of a search,
  and the time of an answer (conductor#797). The functions are pure.
  """

  alias Conductor.Adapters.GitHost

  @months ~w(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)

  @doc """
  The text of a file, which Gitea gives in base64, with a line end after each 60 signs.

      iex> Conductor.Adapters.GitHost.Gitea.Values.decode("SGVs\\nbG8=\\n")
      "Hello"
  """
  @spec decode(String.t()) :: String.t()
  def decode(content), do: content |> String.replace(~r/\s/, "") |> Base.decode64!()

  @doc "The text of a file in base64, as Gitea takes it."
  @spec encode(String.t()) :: String.t()
  def encode(text), do: Base.encode64(text)

  @doc "Each Card of `org` in `issues`, the items of Gitea's search of issues (`GitHost.changed_cards/1`)."
  @spec changed([map()], String.t()) :: [GitHost.changed()]
  def changed(issues, org) do
    for %{"repository" => %{"full_name" => full_name}} = issue <- issues,
        [^org, repo] <- [String.split(full_name, "/", parts: 2)] do
      {:ok, updated_at, _offset} = DateTime.from_iso8601(issue["updated_at"])

      %{
        card: "#{repo}##{issue["number"]}",
        title: issue["title"],
        open: issue["state"] == "open",
        milestone: get_in(issue, ["milestone", "id"]),
        updated_at: updated_at
      }
    end
  end

  @doc """
  The time of Gitea in the `Date` header of `response`, in whole seconds.

      iex> response = Req.Response.new(headers: %{"date" => ["Wed, 30 Dec 2026 21:27:09 GMT"]})
      iex> Conductor.Adapters.GitHost.Gitea.Values.time(response)
      ~U[2026-12-30 21:27:09Z]
  """
  @spec time(Req.Response.t()) :: DateTime.t()
  def time(response) do
    [_weekday, day, month, year, time, "GMT"] =
      response |> Req.Response.get_header("date") |> hd() |> String.split(" ")

    month = Enum.find_index(@months, &(&1 == month)) + 1
    date = Date.new!(String.to_integer(year), month, String.to_integer(day))
    DateTime.new!(date, Time.from_iso8601!(time))
  end
end
