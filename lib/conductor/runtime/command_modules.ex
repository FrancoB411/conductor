defmodule Conductor.Runtime.CommandModules do
  @moduledoc """
  Runs the Command module of each name of `Conductor.Core.CommandNames` (conductor#64). It fails to compile when its
  map of Command modules does not hold exactly the names of that list, so a new Command name needs its module here.
  ObanUniqueJob calls it for each job it runs.
  """

  alias Conductor.Commands.FreshStart
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.PostChecks
  alias Conductor.Commands.RedrawRoadmap
  alias Conductor.Commands.RemoveBuildingLabel
  alias Conductor.Commands.ReportChange
  alias Conductor.Commands.ReportDelay
  alias Conductor.Commands.ReviewCode
  alias Conductor.Commands.ShowState
  alias Conductor.Commands.StartEngineer
  alias Conductor.Commands.StopEngineer
  alias Conductor.Commands.TellEngineer
  alias Conductor.Commands.WriteSettings
  alias Conductor.Core.CommandNames
  alias Conductor.Scope

  @modules [
    start_engineer: StartEngineer,
    merge_pull_request: MergePullRequest,
    tell_engineer: TellEngineer,
    fresh_start: FreshStart,
    move_card: MoveCard,
    report_change: ReportChange,
    write_settings: WriteSettings,
    redraw_roadmap: RedrawRoadmap,
    stop_engineer: StopEngineer,
    review_code: ReviewCode,
    show_state: ShowState,
    report_delay: ReportDelay,
    post_checks: PostChecks,
    remove_building_label: RemoveBuildingLabel
  ]

  if Enum.sort(Keyword.keys(@modules)) != Enum.sort(CommandNames.all()),
    do: raise("CommandModules must name a module for each Command of CommandNames")

  # Each Command module matches the Scope itself (the Credo check `Conductor.Check.ScopeFirst`).
  @doc "Runs the Command module of `name` with `scope` and `params`."
  @spec run(atom(), Scope.t(), map()) :: :ok | {:error, term()}
  def run(name, scope, params)

  for {name, module} <- @modules do
    def run(unquote(name), scope, params), do: unquote(module).run(scope, params)
  end
end
