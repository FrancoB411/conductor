defmodule Conductor.Inputs.API.SettingsJobTest do
  # conductor#72, TechLead review of PR 116, item 8: the start writes no file. It hands the Command write_settings of
  # the TechLead to ObanUniqueJob, which writes the settings (boundary rule 5).
  # Not async: the test changes the app's config, and the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Ecto.Query, only: [from: 2]

  alias Conductor.Inputs.API.SettingsJob
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    config = Application.fetch_env!(:conductor, SettingsJob)
    on_exit(fn -> Application.put_env(:conductor, SettingsJob, config) end)
  end

  test "the work of a start holds one Task that hands the Command, when the config turns it on" do
    Application.put_env(:conductor, SettingsJob, at_start: false)
    assert SettingsJob.children() == []

    Application.put_env(:conductor, SettingsJob, at_start: true)
    assert [%{id: SettingsJob, start: {Task, :start_link, [_fun]}}] = SettingsJob.children()
  end

  test "the Task of a start hands write_settings of the TechLead as its own job" do
    Application.put_env(:conductor, SettingsJob, at_start: true)
    [%{start: {Task, :start_link, [hand]}}] = SettingsJob.children()
    :ok = hand.()

    assert [
             %{
               "card" => account,
               "lifted" => [],
               "fingerprint" => "dendral-tech-lead:start-" <> _at
             }
           ] =
             Repo.all(from(job in Oban.Job, select: job.args))

    assert account == Scope.tech_lead_account()
  end
end
