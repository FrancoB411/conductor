defmodule Conductor.Test.FailedDeploy do
  @moduledoc """
  A failed Deploy that the TechLead reads in its to-do list through the real Endpoint, for the tests of the secret
  filter (conductor#743, conductor#756). The named StateKeeper holds the failed Deploy, so a test that uses it is not
  async.
  """

  use Boundary, top_level?: true, check: [in: false, out: false]

  import Conductor.Test.APIRequests, only: [as: 3]
  import ExUnit.Callbacks, only: [on_exit: 1]
  import Phoenix.ConnTest

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  @doc "The setup of a test: the database, and no failed Deploy after the test."
  def setup(tags) do
    Conductor.DataCase.setup_sandbox(tags)
    on_exit(fn -> StateKeeper.update(%DeployFailed{}) end)
    {:ok, %{conn: build_conn()}}
  end

  @doc "The one item of the to-do list for a failed Deploy whose error and log tail are `text`."
  def item(conn, text) do
    failed = %DeployFailed{commit: "3f2a9c1", step: "build", error: text, log_tail: text}
    :ok = StateKeeper.update(failed)
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
    %{"items" => items} = json_response(get(tech_lead, "/api/queries/to_do"), 200)
    [item] = Enum.filter(items, &(&1["cause"] == "deploy-failed"))
    item
  end
end
