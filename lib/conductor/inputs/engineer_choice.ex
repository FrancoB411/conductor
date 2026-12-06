defmodule Conductor.Inputs.EngineerChoice do
  @moduledoc """
  The models and the AI Coding Tools that a restart of one Card's Engineer may name (conductor#212), as the AI Session
  Adapter reads them from the config. The API checks the names of a restart with it before it keeps the Command, so a
  wrong name gets its answer at once; `SessionStart` lists them for each TechLead session. The API boundary may not
  call the Adapters, so this module is its one way to the names.
  """

  alias Conductor.Adapters.AISession

  @doc "`:ok` when the config lists `model` and `tool` (nil for none); else an error that names the listed values."
  @spec check(String.t() | nil, String.t() | nil) :: :ok | {:error, String.t()}
  def check(model, tool), do: AISession.check_choice(model, tool)

  @doc "The names of the models of the default tool."
  @spec models() :: [String.t()]
  def models, do: AISession.models()

  @doc "The names of the tools."
  @spec tools() :: [String.t()]
  def tools, do: AISession.tools()
end
