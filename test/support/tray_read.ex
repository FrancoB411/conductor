defmodule ConductorWeb.TrayRead do
  @moduledoc """
  The data of the Progress page in the tests of the dependency tray (conductor#465, conductor#476): the page shows a
  running Lane for each Card given, as `ConductorWeb.ProgressRows` builds the data of its tray. The test reads the
  roadmap from the StateKeeper first, so this module stays in the boundary of the web layer.
  """

  alias ConductorWeb.ProgressRows

  @doc "The data of the Progress page (`ProgressRows.of/1`) at `now`, from `roadmap`, with a Lane for each of `cards`."
  @spec show(map(), [String.t()], DateTime.t()) :: map()
  def show(roadmap, cards, now) do
    ProgressRows.of(%{
      now: now,
      lanes: Enum.map(cards, &lane(&1, now)),
      owner: [],
      tech_lead: [],
      roadmap: roadmap,
      today: %{period: nil, hours: []},
      days: [],
      capacity: nil
    })
  end

  defp lane(card, now),
    do: %{
      card: card,
      title: card,
      cause: nil,
      words: "working",
      delayed?: false,
      since: now,
      seconds: 0,
      line: nil,
      pill: {"Working", :moving},
      total: 0,
      eta: nil,
      summary: nil,
      pr: nil
    }
end
