defmodule Conductor.Commands.WriteSettingsTest do
  # conductor#72: the Command write_settings has the Engineer Adapter write a session's settings with the lifted
  # rules, and only the system Scope and the Owner may run it.
  # Not async: the test Engineer is a named process.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Conductor.Adapters.Engineer
  alias Conductor.Adapters.Engineer.ClaudeCode
  alias Conductor.Commands.WriteSettings
  alias Conductor.Scope

  test "the system Scope writes the settings; an Engineer may not" do
    start_supervised!(Conductor.FakeEngineer)
    params = %{account: "dendral-tech-lead", lifted: ["push_master"]}

    assert WriteSettings.run(Scope.system(), params) == :ok

    assert WriteSettings.run(Scope.for_engineer("conductor#1"), params) ==
             {:error, :unauthorized}

    assert Agent.get(Conductor.FakeEngineer, & &1) == [
             {:write_settings, "dendral-tech-lead", ["push_master"]}
           ]
  end

  @tag :tmp_dir
  test "the start writes the TechLead's settings, and logs a failed write without stopping", %{
    tmp_dir: tmp
  } do
    engineer = Application.fetch_env!(:conductor, :engineer)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, :engineer, engineer)
      Application.put_env(:conductor, ClaudeCode, config)
    end)

    Application.put_env(:conductor, :engineer, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :folder, tmp))

    assert Engineer.write_tech_lead_settings() == :ok
    assert File.exists?(Path.join(tmp, "tech-lead/.claude/settings.local.json"))

    # A file where the folder of the hooks must be: the write fails.
    blocked = Path.join(tmp, "blocked")
    File.write!(blocked, "")
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :folder, blocked))

    assert capture_log(fn -> assert Engineer.write_tech_lead_settings() == :ok end) =~
             "the TechLead's settings"
  end
end
