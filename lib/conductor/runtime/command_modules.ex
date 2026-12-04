defmodule Conductor.Runtime.CommandModules do
  @moduledoc """
  Runs the Command module of each name of `Conductor.Core.CommandNames` (conductor#64). It fails to compile when its
  map of Command modules does not hold exactly the names of that list, so a new Command name needs its module here.
  ObanUniqueJob calls it for each job it runs.
  """

  alias Conductor.Commands.FreshStart
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.RedrawRoadmap
  alias Conductor.Commands.ReportChange
  alias Conductor.Commands.ReportDelay
  alias Conductor.Commands.ReviewCode
  alias Conductor.Commands.ShowState
  alias Conductor.Commands.StartEngineer
  alias Conductor.Commands.StopEngineer
  alias Conductor.Commands.TellEngineer
  alias Conductor.Commands.WriteSettings
  alias Conductor.Core.CommandNames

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
    report_delay: ReportDelay
  ]

  # The check uses list operators only, so the module depends on no more modules than it runs (Credo's
  # ModuleDependencies, docs/decisions/0006-code-simple-checks.md).
  @names for {name, _module} <- @modules, do: name

  if @names -- CommandNames.all() != [] or CommandNames.all() -- @names != [],
    do: raise("CommandModules must name a module for each Command of CommandNames")

  # Each Command module matches the Scope itself (the Credo check `Conductor.Check.ScopeFirst`), so this module does
  # not name it, and depends on no more modules than it runs.
  @doc "Runs the Command module of `name` with `scope`, a `%Conductor.Scope{}`, and `params`."
  @spec run(atom(), struct(), map()) :: :ok | {:error, term()}
  def run(name, scope, params)

  for {name, module} <- @modules do
    def run(unquote(name), scope, params), do: unquote(module).run(scope, params)
  end
end
