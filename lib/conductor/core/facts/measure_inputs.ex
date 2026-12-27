defmodule Conductor.Core.Facts.MeasureInputs do
  @moduledoc """
  A Fact that the Measures Sensor reads at each pass for today, and once for each period whose Performance measures
  are due (conductor#94, conductor#581; `Conductor.Core.Measures`): what Conductor knows of the period only from the
  outside world. The StateKeeper adds what it records itself (the starts of the Engineers, the Stops, the Delays and
  the failed Deploys),
  and computes the measures: on read for today, and once for a due period, which it saves.

  - `period`, `from`, `to`: the period, such as `2026-12-17`, `2026-W49` or `last-24-hours`, its start and its end.
    The today Fact holds the tray's window, the last 24 hours (conductor#619). The window ends at the time of the read.
  - `merges`: each pull request that Gitea merged in the period, with its Card, the time of its merge, its merge commit
    (nil for none), the combined state of master's statuses on that commit (nil for none), and the result of each CI
    job that ended on it, by the job's name (conductor#671), such as the jobs of the nightly run of master.
  - `budget_merges`: in a Fact of today, the merges of the merge budget (conductor#537). They are the newest merges of
    reversible pull requests with green CI, the newest first. Each has its Card, and the times that Gitea stamped on
    its green CI and on its merge. Empty in a Fact of a due period.
  - `owner_messages`: the time of each line that the Owner typed in the TechLead chat log in the period, or
    `:not_measured` when the log could not be read.
  - `page_loads` (conductor#611): each page load of the period that Conductor keeps, as the start of its hour and its
    seconds, or `:not_measured` when the store of page loads did not answer. Conductor keeps the loads of today only.
  - `texts` (conductor#596): the time, the count of sentences and the count of rule breaks of each text that the
    TechLead or an Engineer wrote in the period, never the text. `:not_measured` when Conductor could not read the
    TechLead chat log.
  """

  @type t :: %__MODULE__{
          period: String.t(),
          from: DateTime.t(),
          to: DateTime.t(),
          merges: [Conductor.Core.Measures.merge()],
          budget_merges: [%{card: String.t(), green_at: DateTime.t(), merged_at: DateTime.t()}],
          owner_messages: [DateTime.t()] | :not_measured,
          page_loads: [{DateTime.t(), number()}] | :not_measured,
          texts: [Conductor.Core.Measures.text()] | :not_measured
        }

  @enforce_keys [:period, :from, :to, :merges, :owner_messages]
  defstruct [
    :period,
    :from,
    :to,
    :merges,
    :owner_messages,
    budget_merges: [],
    page_loads: [],
    texts: []
  ]
end
