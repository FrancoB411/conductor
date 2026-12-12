defmodule Conductor.Features.Conductor456Test do
  # dendral/conductor#456: the Engineers and CI share the workstation. Each Elixir runtime of an Engineer and of a CI
  # job runs a fixed count of schedulers, and no idle scheduler spins: one environment variable, ERL_FLAGS, and no
  # program in front of a command. The third scenario of the Card, the CPU weight of the CI user's slice, is a file of
  # the platform setup, so dendral/Dendral-Platform tests it.
  # The first scenario reads config/runtime.exs as a start of Conductor reads it, and runs a real BEAM as the Card's
  # Linux user through the stand-in sudo (test/fixtures/shell/sudo), in place of `mix test`. The second runs a real BEAM
  # with the env of pr-qa.yml.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test changes the module's config, and puts the stand-in sudo first on the PATH of the whole VM.
  use Cabbage.Feature, async: false, file: "conductor-456.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.CardUser
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup

  @moduletag :tmp_dir

  # The stand-in of `mix test`: a BEAM that prints its schedulers, its dirty CPU schedulers, and the busy-wait flags
  # that the emulator got.
  @probe ~S"""
  wait = for [flag, value] <- Enum.chunk_every(:erlang.system_info(:emu_args), 2, 1, :discard),
             flag in [~c"-sbwt", ~c"-sbwtdcpu", ~c"-sbwtdio"], do: "#{flag}=#{value}"
  IO.puts(Enum.join([:erlang.system_info(:schedulers_online), :erlang.system_info(:dirty_cpu_schedulers_online) | wait], " "))
  """

  @busy_wait_off ["-sbwt=none", "-sbwtdcpu=none", "-sbwtdio=none"]

  # Scenario: An Engineer's runtime takes its share

  defgiven ~r/^Conductor's config "schedulers per runtime" is 4\z/, _, %{tmp_dir: tmp} do
    TestSetup.card_users(tmp)
    # No value in the env: Conductor takes the default, 4.
    previous = System.get_env("CONDUCTOR_ENGINEER_SCHEDULERS")
    System.delete_env("CONDUCTOR_ENGINEER_SCHEDULERS")

    on_exit(fn ->
      if previous, do: System.put_env("CONDUCTOR_ENGINEER_SCHEDULERS", previous)
    end)

    read = Config.Reader.read!("config/runtime.exs", env: :test)[:conductor][ClaudeCode]
    assert read[:schedulers_per_runtime] == 4
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :user_env, read[:user_env]))
    {:ok, %{card: "conductor#5"}}
  end

  defwhen ~r/^the Engineer runs mix test\z/, _, %{card: card} = state do
    {:ok, out} = CardUser.run(card, {:elixir, ["-e", @probe]})
    {:ok, Map.put(state, :beam, String.split(String.trim(out)))}
  end

  # Scenario: A CI job's runtime takes its share

  defgiven ~r/^the CI runner runs a job of pr-qa.yml\z/, _, _state do
    workflow = YamlElixir.read_from_file!(".gitea/workflows/pr-qa.yml")
    {:ok, %{flags: workflow["env"]["ERL_FLAGS"]}}
  end

  defwhen ~r/^the job runs mix test\z/, _, %{flags: flags} = state do
    {out, 0} =
      System.cmd(System.find_executable("elixir"), ["-e", @probe], env: [{"ERL_FLAGS", flags}])

    {:ok, Map.put(state, :beam, String.split(String.trim(out)))}
  end

  # Both scenarios

  defthen ~r/^its BEAM runs with (?<n>\d+) schedulers and scheduler busy-wait off\z/,
          %{n: n},
          %{beam: beam} do
    assert beam == [n, n | @busy_wait_off]
    :ok
  end
end
