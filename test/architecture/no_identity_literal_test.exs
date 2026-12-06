defmodule Conductor.Architecture.NoIdentityLiteralTest do
  @moduledoc """
  No identity has a literal value in code or config (the guides repo, configuration.md, "When You Add a Setting", step
  3; conductor#115, conductor#259). `Conductor.SettingsRules` holds the check and states its limit.
  """

  use ExUnit.Case, async: true

  alias Conductor.SettingsRules

  test "config/config.exs, config/runtime.exs and lib/ give no identity a literal value" do
    breaks = SettingsRules.identity_breaks()

    assert breaks == [],
           "An identity has no value in code (configuration.md of the guides repo). Read it from .env in " <>
             "config/runtime.exs, and give the tests their stand-in in config/test.exs:\n" <>
             Enum.join(breaks, "\n")
  end

  test "config/test.exs gives a literal stand-in for each identity" do
    stand_ins = SettingsRules.stand_ins()

    for key <- SettingsRules.keys(),
        do:
          assert(
            Enum.any?(stand_ins, &String.ends_with?(&1, ": #{key}")),
            "no stand-in for #{key}"
          )
  end

  test "each form of a literal in config counts, and a comment, a read of .env or another module does not" do
    source = """
    import Config
    # org: "in a comment"
    config :conductor, Conductor.Adapters.GitHost.Gitea,
      read_token: System.get_env("GITEA_TOKEN"),
      org: "an-org"

    if config_env() == :prod do
      config :conductor, Conductor.Adapters.AISession.ClaudeCode, repo_base: ~c"ssh://git@host/org"
      config :conductor, Conductor.Inputs.API.Authenticator, owner: System.fetch_env!("CONDUCTOR_OWNER")
      config :conductor, ConductorWeb.Endpoint, url: [host: "localhost"]
    end
    """

    assert SettingsRules.config_literals("config/config.exs", source) == [
             "config/config.exs:5: org",
             "config/config.exs:8: repo_base"
           ]
  end

  test "each form of a literal in lib/ counts, and a doc or a request path does not" do
    source = ~S'''
    defmodule Conductor.Adapters.Fixture do
      @moduledoc "owner: \"in a doc\""
      @org "an-org"
      def a(opts), do: Keyword.get(opts, :owner, "an-owner")
      def b(config), do: config[:project] || "Conductor"
      def c, do: %{repo_base: "ssh://git@host/org"}
      def d, do: [url: "http://127.0.0.1:3000"]
      def e(org), do: Req.post!(url: "/api/v1/orgs/#{org}", headers: [])
      def f, do: [url: "/api/v1/version", org: setting(:org)]
    end
    '''

    assert SettingsRules.lib_literals("lib/fixture.ex", source) == [
             "lib/fixture.ex:3: org",
             "lib/fixture.ex:4: owner",
             "lib/fixture.ex:5: project",
             "lib/fixture.ex:6: repo_base",
             "lib/fixture.ex:7: url"
           ]
  end
end
