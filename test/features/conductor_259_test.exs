defmodule Conductor.Features.Conductor259Test do
  # dendral/conductor#259: the build fails on each break of the settings rules of conductor#115. Each Given gives the
  # check of its rule and the files that it reads; the When runs that check (Conductor.SettingsRules), as the tests of
  # test/architecture/ run it on this clone at each build.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-259.feature"

  alias Conductor.SettingsRules

  @adapter "lib/conductor/adapters/fixture.ex"

  # Scenario: Only the start-up code reads the OS env

  defgiven ~r/^a module in lib\/ that calls System.get_env, System.fetch_env or System.put_env\z/,
           _,
           _ do
    source = """
    defmodule Conductor.Adapters.Fixture do
      def org, do: System.get_env("GITEA_ORG")
      def url, do: System.fetch_env("GITEA_URL")
      def set, do: System.put_env("GITEA_ORG", "x")
    end
    """

    {:ok, %{files: [{@adapter, source}]}}
  end

  defgiven ~r/^the module is not on the list of start-up modules\z/, _, %{files: files} do
    for {path, _source} <- files, do: refute(Map.has_key?(SettingsRules.start_up(), path))

    {:ok,
     %{
       check: &SettingsRules.env_breaks/1,
       expected: [
         "#{@adapter}:2: Conductor.Adapters.Fixture calls System.get_env",
         "#{@adapter}:3: Conductor.Adapters.Fixture calls System.fetch_env",
         "#{@adapter}:4: Conductor.Adapters.Fixture calls System.put_env"
       ]
     }}
  end

  # Scenario: No identity has a literal value in code or config

  defgiven ~r/^config\/config.exs, config\/runtime.exs or a module in lib\/ gives a literal value to the Git host URL, its organization, its project, the Engineer repo base or the Owner\z/,
           _,
           _ do
    config = """
    import Config
    config :conductor, Conductor.Adapters.GitHost.Gitea, url: "http://127.0.0.1:3000", org: "an-org"
    """

    runtime = """
    import Config
    config :conductor, Conductor.Adapters.AISession.ClaudeCode, repo_base: "ssh://git@host/an-org"
    """

    module = """
    defmodule Conductor.Adapters.Fixture do
      def project(opts), do: Keyword.get(opts, :project, "a-project")
      def owner, do: [owner: "an-owner"]
    end
    """

    {:ok,
     %{
       check: fn [configs, libs] -> SettingsRules.identity_breaks(configs, libs) end,
       files: [
         [{"config/config.exs", config}, {"config/runtime.exs", runtime}],
         [{@adapter, module}]
       ],
       expected: [
         "config/config.exs:2: org",
         "config/config.exs:2: url",
         "config/runtime.exs:2: repo_base",
         "#{@adapter}:2: project",
         "#{@adapter}:3: owner"
       ]
     }}
  end

  # Scenario: The test stand-ins stay in the tests

  defgiven ~r/^config\/test.exs gives stand-in identities to the tests\z/, _, _ do
    stand_ins = SettingsRules.stand_ins()

    for key <- SettingsRules.keys(),
        do: assert(Enum.any?(stand_ins, &String.ends_with?(&1, ": #{key}")))

    # The check of this clone: config/config.exs, config/runtime.exs and lib/, as each build runs it.
    {:ok, %{check: fn [] -> SettingsRules.identity_breaks() end, files: []}}
  end

  # Scenario: Core reads no app config at run time

  defgiven ~r/^a module in lib\/conductor\/core\/ calls Application.get_env, Application.fetch_env or Application.fetch_env!\z/,
           _,
           _ do
    path = "lib/conductor/core/fixture.ex"

    source = """
    defmodule Conductor.Core.Fixture do
      def a, do: Application.get_env(:conductor, :a)
      def b, do: Application.fetch_env(:conductor, :b)
      def c, do: Application.fetch_env!(:conductor, :c)
    end
    """

    {:ok,
     %{
       check: &SettingsRules.core_breaks/1,
       files: [{path, source}],
       expected: [
         "#{path}:2: Conductor.Core.Fixture calls Application.get_env",
         "#{path}:3: Conductor.Core.Fixture calls Application.fetch_env",
         "#{path}:4: Conductor.Core.Fixture calls Application.fetch_env!"
       ]
     }}
  end

  # The steps that the scenarios share.

  defwhen ~r/^the architecture check runs\z/, _, %{check: check, files: files} do
    {:ok, %{breaks: check.(files)}}
  end

  defthen ~r/^the check fails and names the module and the line\z/, _, %{
    breaks: breaks,
    expected: expected
  } do
    assert breaks == expected
  end

  defthen ~r/^the check fails and names the file, the line and the setting\z/, _, %{
    breaks: breaks,
    expected: expected
  } do
    assert breaks == expected
  end

  defthen ~r/^the check passes\z/, _, %{breaks: breaks} do
    assert breaks == []
  end
end
