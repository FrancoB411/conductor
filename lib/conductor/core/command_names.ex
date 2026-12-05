defmodule Conductor.Core.CommandNames do
  @moduledoc """
  The one list of Command names (conductor#64). The CommandPicker picks a Command only by a name of this list, and
  ObanUniqueJob runs the Command module of each name through `Conductor.Runtime.CommandModules`, which fails to
  compile when its map of Command modules does not hold exactly these names. A new Command adds its name here, its
  module in `lib/conductor/commands/`, and that module to the map of CommandModules.
  """

  @names [
    :start_engineer,
    :merge_pull_request,
    :tell_engineer,
    :fresh_start,
    :move_card,
    :report_change,
    :write_settings,
    :redraw_roadmap,
    :stop_engineer,
    :review_code,
    :show_state,
    :report_delay,
    :post_checks,
    :remove_building_label
  ]

  @doc "The name of each Command."
  @spec all() :: [atom()]
  def all, do: @names

  @doc """
  `name`, when the list holds it; it raises otherwise. The CommandPicker calls it when it compiles, so a name that the
  list lacks fails the build.
  """
  @spec name!(atom()) :: atom()
  def name!(name) when name in @names, do: name
end
