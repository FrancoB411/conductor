defmodule Conductor.Features.Conductor456Test do
  # dendral/conductor#456: the Engineers and CI share the workstation. Each Elixir runtime of an Engineer and of a CI
  # job runs a fixed count of schedulers, and no idle scheduler spins: one environment variable, ERL_FLAGS, and no
  # program in front of a command, and one CPU weight of the kernel for the CI user's slice.
  # The first scenario reads config/runtime.exs as a start of Conductor reads it, and runs a real BEAM as the Card's
  # Linux user through the stand-in sudo (test/fixtures/shell/sudo), in place of `mix test`. The second runs a real BEAM
  # with the env of pr-qa.yml. The third reads the CPU weights that systemd gives the slices of the workstation's real
  # users: the platform setup of dendral/Dendral-Platform writes the CI user's weight, so the scenario carries the tag
  # card_users, and only a run on the workstation checks it (`mix test --only card_users`).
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
    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)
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

  # Scenario: CI comes first

  defgiven ~r/^six Engineers and four CI jobs keep the CPU busy\z/, _, _state do
    # The weight holds at each moment of load, so the test needs no load: it names the users whose slices compete.
    {passwd, 0} = System.cmd("getent", ["passwd"])
    engineer = Enum.find_value(String.split(passwd, "\n"), &card_user_uid/1)
    {:ok, %{ci: uid("dendral-ci"), engineer: engineer}}
  end

  defwhen ~r/^the kernel shares the CPU\z/, _, %{ci: ci, engineer: engineer} = state do
    {:ok, Map.merge(state, %{ci_weight: cpu_weight(ci), engineer_weight: cpu_weight(engineer)})}
  end

  defthen ~r/^the CI user's slice has a CPU weight 4 times an Engineer's\z/, _, state do
    assert state.ci_weight == 4 * state.engineer_weight
    :ok
  end

  # Both scenarios

  defthen ~r/^its BEAM runs with (?<n>\d+) schedulers and scheduler busy-wait off\z/,
          %{n: n},
          %{beam: beam} do
    assert beam == [n, n | @busy_wait_off]
    :ok
  end

  defp uid(user) do
    {out, 0} = System.cmd("id", ["-u", user])
    String.trim(out)
  end

  # The uid of a line of /etc/passwd whose user is a Card user (card-<repo>-<n>), or nil.
  defp card_user_uid(line) do
    case String.split(line, ":") do
      ["card-" <> _rest, _password, uid | _more] -> uid
      _other -> nil
    end
  end

  # The CPU weight of the slice of the user `uid`, as systemd gives it: a slice with no weight set has the default 100.
  defp cpu_weight(uid) do
    {out, 0} =
      System.cmd("systemctl", ["show", "user-#{uid}.slice", "--property", "CPUWeight", "--value"])

    case String.trim(out) do
      "[not set]" -> 100
      weight -> String.to_integer(weight)
    end
  end
end
