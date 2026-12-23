defmodule Conductor.MixProject do
  use Mix.Project

  def project do
    [
      app: :conductor,
      version: "0.2.1",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      compilers: compilers(Mix.env()),
      listeners: [Phoenix.CodeReloader],
      deps: deps(),
      aliases: aliases(),
      docs: docs(),
      unused: unused(),
      test_coverage: [tool: ExCoveralls],
      # Fixture .exs files are data for the tests, not tests; test/laws/support/ holds the laws and their Lean lemmas.
      test_ignore_filters: [
        &String.starts_with?(&1, "test/fixtures/"),
        &String.starts_with?(&1, "test/laws/support/")
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [
        precommit: :test,
        coveralls: :test,
        "coveralls.cobertura": :test,
        "test.partitions": :test,
        "test.e2e": :test
      ]
    ]
  end

  def application do
    [mod: {Conductor.Application, []}, extra_applications: [:logger, :runtime_tools]]
  end

  # test/support holds code the tests share, such as the feature-file check (test/support/features.ex). Public, so the
  # test of conductor#56 reads the folders that the dev compile of `mix precommit` compiles.
  @doc false
  def elixirc_paths(:test), do: ["lib", "test/support"]

  # The laws env (conductor#64, ADR 0023) is the test env with Lynx, and the laws module and its Lean lemmas.
  def elixirc_paths(:laws), do: ["lib", "test/support", "test/laws/support"]
  def elixirc_paths(_env), do: ["lib"]

  # The boundary compiler checks the map of the app (lib/conductor/boundaries.ex). It is a dev and test dependency,
  # so the production build does not run it.
  # mix_unused fails the build on a public function of lib/ that no code of lib/ calls (conductor#56). It runs first, as
  # its docs say, and in dev only: in test, a call from test/support/ would count, and the helpers of test/support/
  # would count as unused. `mix precommit` and CI compile in dev for it. Public, so the test of conductor#56 reads it.
  @doc false
  def compilers(:prod), do: [:phoenix_live_view] ++ Mix.compilers()

  def compilers(env) when env in [:test, :laws],
    do: [:boundary, :phoenix_live_view] ++ Mix.compilers()

  def compilers(_env), do: [:unused, :boundary, :phoenix_live_view] ++ Mix.compilers()

  # mix_unused gives a warning for each public function of lib/ that no code of lib/ calls, and `mix compile
  # --warnings-as-errors` fails on it (docs/decisions/0019-unused-code-fails-the-build.md). The list holds only the
  # entry points that code outside lib/ calls, and the names that Phoenix, Ecto, Swoosh and Gettext make or call by
  # name. Each line has its reason in the comment above it; test/features/conductor_56_test.exs checks it.
  defp unused do
    [
      severity: :warning,
      ignore: [
        # `use` and the compiler make these, such as __using__/1, __components__/0 and __phoenix_verify_routes__/1.
        {:_, ~r/^__.+__\??$/, :_},
        # CommandModules calls it when it compiles, and mix_unused sees no call at compile time.
        {Conductor.Core.CommandNames, :all, 0},
        # Each reader of the Board columns calls it when it compiles, into a module attribute, and mix_unused sees no
        # call at compile time (conductor#587).
        {Conductor.Core.CommandPicker, :columns, 2},
        # The CommandPicker's move reads it inside its module; the Lean law LaterFollowsTheStageOrder proves it, so it
        # stays public (conductor#545).
        {Conductor.Core.CommandPicker, :later?, 2},
        # known/3 reads the done jobs through it; the laws of the Stops run generated done jobs through it, so it stays
        # public (conductor#545).
        {Conductor.Runtime.StateKeeper.StopView, :of_jobs, 1},
        # ObanUniqueJob calls it when it compiles, and mix_unused sees no call at compile time (conductor#574).
        {Conductor.Runtime.CommandModules, :names, 0},
        # The Authorizer calls it when it compiles, and mix_unused sees no call at compile time (conductor#126).
        {Conductor.Authorizer.RuleNames, :by_action, 1},
        # The supervisor of the work calls it, through child_spec/1 (conductor#126).
        {Conductor.Inputs.Sensors.Clock, :first_read, 0},
        # The CommandPicker calls it when it compiles, and mix_unused sees no call at compile time.
        {Conductor.Core.CommandNames, :name!, 1},
        # ObanUniqueJob calls it when it compiles, and mix_unused sees no call at compile time.
        {Conductor.Runtime.CommandModules, :run_off_board, 0},
        # shortcut: [sc-cc6f72fd] no caller in lib/ yet: a Command that needs its Card on the Board adds that one
        # Card to Draft; the upgrade path is conductor#49
        {Conductor.Adapters.GitHost, :add, 2},
        # A supervisor calls child_spec/1 by name.
        {:_, :child_spec, 1},
        # The supervisor of the app calls it, through child_spec/1.
        {Conductor.Runtime.StateKeeper, :start_link, 1},
        # The supervisor of the work calls it, through child_spec/1 (conductor#564).
        {Conductor.Runtime.LoginWatch, :start_link, 1},
        # The supervisor of the work calls it, through child_spec/1 (conductor#696).
        {Conductor.Runtime.ObanUniqueJob.PutBack, :start_link, 1},
        # The supervisor of the work calls it, through child_spec/1.
        {Conductor.Runtime.Deploy.Check, :start_link, 1},
        # The supervisor of the lock calls it, through child_spec/1.
        {Conductor.Runtime.Deploy.Lock, :start_link, 1},
        # The supervisor of the app calls it, through child_spec/1.
        {ConductorWeb.Telemetry, :start_link, 1},
        # The supervisor of the app calls it, through child_spec/1 (conductor#611).
        {Conductor.Inputs.PageLoads, :start_link, 1},
        # scripts/check-shortcut-tags.sh calls it with plain elixir, before Mix fetches any dependency (conductor#119).
        {Conductor.ShortcutTags, :check, 1},
        # scripts/check-shortcut-tags.sh --card calls it with plain elixir, as check/1 above (conductor#311).
        {Conductor.ShortcutTags, :card, 2},
        # scripts/check-retired-words.exs calls it with plain elixir, before Mix fetches any dependency (conductor#54).
        {Conductor.RetiredWords, :check, 1},
        # Conductor.Start calls it when it compiles, and mix_unused sees no call at compile time (conductor#328).
        {Conductor.Start.EnvExample, :names, 0},
        # config/runtime.exs calls it at the boot of each copy, before any code of lib/ runs (conductor#115).
        {Conductor.Runtime.Deploy.Settings, :load, 1},
        # config/runtime.exs calls it at the boot of each copy, before any code of lib/ runs (conductor#686).
        {Conductor.Runtime.Deploy.ReleasePath, :without_bin, 2},
        # An operator runs it with bin/conductor eval, and rel/overlays/bin/migrate does too.
        {Conductor.Release, :migrate, 0},
        # An operator runs it with bin/conductor eval.
        {Conductor.Release, :rollback, 2},
        # LetMe calls it by name for each `allow role:` of Conductor.Authorizer.Policy.
        {Conductor.Authorizer.Policy.Checks, :role, 3},
        # LetMe calls it by name for each `own_card: true` of Conductor.Authorizer.Policy.
        {Conductor.Authorizer.Policy.Checks, :own_card, 3},
        # LetMe calls it by name for each `deny refused_by:` of Conductor.Authorizer.Policy (conductor#72).
        {Conductor.Authorizer.Policy.Checks, :refused_by, 3},
        # LetMe calls it by name for each `granted_card: true` of Conductor.Authorizer.Policy (conductor#325).
        {Conductor.Authorizer.Policy.Checks, :granted_card, 3},
        # LetMe calls it by name for each `granted_setting: true` of Conductor.Authorizer.Policy (conductor#336).
        {Conductor.Authorizer.Policy.Checks, :granted_setting, 3},
        # Telemetry calls it at the end of each read of a pull Sensor, by the capture that attach/0 gives it
        # (conductor#205).
        {Conductor.Inputs.SensorReads, :handle_event, 4},
        # Telemetry calls it at the end of each page load, by the capture that attach/0 gives it (conductor#611).
        {Conductor.Inputs.PageLoads, :handle_event, 4},
        # Plug.Parsers of the endpoint calls it by its {module, function, args}, and mix_unused sees no call.
        {Conductor.Inputs.API.RawBody, :read_body, 2},
        # Phoenix makes the functions of the API router and calls them by name.
        Conductor.Inputs.API.Router,
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.Pipeline, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.QueryRoute, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.CommandRoute, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.MCPRoute, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.HookDispatch, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.HookRoute, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.SessionEndRoute, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.PermissionDeniedRoute, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.GiteaWebhook, :_, :_},
        # The API router calls init/1 and call/2 of each of its plugs by name.
        {Conductor.Inputs.API.NoRoute, :_, :_},
        # The Authenticator calls the module of its `linux_user` config, and mix_unused sees no call by name.
        {Conductor.Inputs.API.Authenticator.ProcNet, :_, :_},
        # Ecto makes each function of the Repo.
        Conductor.Runtime.Storage.Repo,
        # Swoosh makes each function of the Mailer.
        Conductor.Mailer,
        # Gettext makes each function of the Gettext backend.
        ConductorWeb.Gettext,
        # Phoenix makes the router pipelines and calls them by name.
        ConductorWeb.Router,
        # Phoenix makes the endpoint functions and calls them by name.
        ConductorWeb.Endpoint,
        # The `plug Plug.Static` macro of the endpoint and the `~p` routes call it, and mix_unused sees neither call.
        {ConductorWeb, :static_paths, 0},
        # The Storybook stories (storybook/screen/) call each part until the screen Cards build their pages from them
        # (conductor#248; conductor#46, conductor#182, conductor#203).
        ConductorWeb.ScreenComponents,
        # phoenix_storybook makes the functions of the Storybook backend and calls them by name.
        ConductorWeb.Storybook,
        # The stories of storybook/screen/ call it, outside lib/.
        ConductorWeb.Storybook.StoryBox,
        # The stories of the Engineers panel call each part until card 427 builds the Progress page from them
        # (conductor#453).
        ConductorWeb.LaneComponents,
        # The parts of the Engineers panel call it, and only the stories call them until card 427 (conductor#453).
        {ConductorWeb.LaneLayout, :tray, 2},
        # The stories of the Engineers panel call it, until the Progress page of card 427 does (conductor#453).
        {Conductor.Core.Stops, :pill, 1},
        # The stories of the Engineers panel call it, outside lib/ (conductor#453).
        ConductorWeb.Storybook.LaneSamples,
        # The router calls it when it compiles, and mix_unused sees no call at compile time.
        {ConductorWeb.StorybookRoutes, :routes, 0},
        # The router calls it when it compiles, as it calls the Storybook routes.
        {ConductorWeb.DevRoutes, :routes, 0},
        # LiveDashboard calls metrics/0 by name.
        {ConductorWeb.Telemetry, :metrics, 0},
        # The router calls each controller action by name.
        {~r/^ConductorWeb\..*Controller$/, :_, 2},
        # Phoenix calls each view and template by name.
        ~r/^ConductorWeb\..*(HTML|JSON)$/,
        # HEEx templates call these component functions.
        ConductorWeb.CoreComponents,
        # HEEx templates call these layout functions.
        ConductorWeb.Layouts
      ]
    ]
  end

  defp deps do
    [
      {:phoenix, "~> 1.8"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:ecto_sqlite3, "~> 0.26"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2"},
      {:phoenix_live_dashboard, "~> 0.9"},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5", runtime: Mix.env() == :dev},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:daisyui,
       github: "saadeghi/daisyui",
       tag: "v5.5.20",
       sparse: "packages/bundle",
       app: false,
       compile: false,
       depth: 1},
      {:swoosh, "~> 1.16"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:gettext, "~> 1.0"},
      {:dns_cluster, "~> 0.2.0"},
      {:bandit, "~> 1.14"},
      {:jason, "~> 1.4"},
      {:req, "~> 0.5"},
      {:yaml_elixir, "~> 2.13"},
      {:let_me, "~> 3.0"},
      # The time zone database, pure Elixir with its data built in and no download at run time: with none, Elixir knows
      # only UTC, and each time for a person shows in the Owner's time zone (Conductor.Core.OwnerTime, conductor#343).
      {:tz, "~> 0.28"},
      # Keeps background work as jobs in the app's SQLite database (config/runtime.exs, the oban_jobs migration).
      {:oban, "~> 2.24"},
      # Watches the Claude login file of Conductor's user, so each change is copied to the running Engineers
      # (Conductor.Runtime.LoginWatch, conductor#564). It needs inotifywait, from inotify-tools of the Nix devShell.
      {:file_system, "~> 1.1"},
      # Periodic runs each poll loop at an interval, and skips a tick while the last run still goes (Conductor.Runtime.Poller).
      {:parent, "~> 0.13"},
      # Reads the Story of a Card for SpecValid (Conductor.Core.CardSpec, conductor#199), the parser that Cabbage reads
      # the feature tests with, so a Story that passes is a feature file that Cabbage reads.
      {:gherkin, "~> 2.0"},
      # Also in prod: the build of each Deploy runs `mix docs`, and the release serves the Docs at /docs (conductor#363).
      {:ex_doc, "~> 0.40", only: [:dev, :test, :laws, :prod], runtime: false},
      {:lazy_html, ">= 0.1.0", only: [:test, :laws]},
      # Record and replay for code that calls an outside service (AGENTS.md, "Testing").
      {:req_cassette, "~> 0.6", only: [:test, :laws]},
      {:excoveralls, "~> 0.18", only: [:test, :laws]},
      # Property tests.
      {:stream_data, "~> 1.1", only: [:test, :laws]},
      # Runs each card's scenarios (test/features/*.feature) as ExUnit tests (AGENTS.md, "Testing").
      # shortcut: [sc-24a77253] Cabbage 0.4.1 is little maintained and warns that ExUnit.Case.register_test/4 is
      # deprecated; the upgrade path is to fork or replace it when an Elixir or OTP upgrade breaks it, conductor#114
      {:cabbage, "~> 0.4", only: [:test, :laws]},
      # Lynx checks the laws of test/laws/ with Lean, for every input (conductor#64). Only in the laws env: its compile
      # builds Lean with `lake`, which only the Nix devShell has (ADR 0023).
      {:lynx, "~> 0.2", only: :laws},
      # Builds test data with the app's factory module (test/support/factory.ex; dendral/guides testing.md, "The Data States").
      {:ex_machina, "~> 2.8", only: [:test, :laws]},
      # Replaces a module's function in a test; test/test_helper.exs lists the modules to copy.
      {:mimic, "~> 2.0", only: [:test, :laws]},
      # Code security scan and dependency audit (code-scan workflow, scripts/code-scan-selfcheck.sh).
      {:sobelow, "~> 0.13", only: [:dev, :test, :laws], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test, :laws], runtime: false},
      # Credo's standard checks on every PR (`mix precommit`; .credo.exs).
      {:credo, "~> 1.7", only: [:dev, :test, :laws], runtime: false},
      # Each part of the app calls only the parts it may. Its `use Boundary` macro is compiled into each part through
      # Conductor.Boundaries.Declare, so every env compiles; runtime: false keeps it out of the release, and the
      # compiler runs in dev and test only.
      {:boundary, "== 0.12.0", only: [:dev, :test, :laws], runtime: false},
      # The component gallery: one story page per shared part of the screens, with all its states (conductor#248).
      # Dev and test only: lib/conductor_web/storybook.ex and its routes compile only where it is loaded.
      {:phoenix_storybook, "~> 1.5", only: [:dev, :test]},
      # Fails the build on a public function that nothing in lib/ calls (guides/architecture/changing-code.md).
      {:mix_unused, "~> 0.4.1", only: [:dev, :test, :laws], runtime: false}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["compile", "tailwind conductor", "esbuild conductor"],
      "assets.deploy": [
        "tailwind conductor --minify",
        "esbuild conductor --minify",
        "phx.digest"
      ],
      # The one list of checks. The engineer runs it before each commit; a new gate goes here and nowhere else.
      precommit: [
        "compile --warnings-as-errors",
        # Fails on a public function of lib/ that no code of lib/ calls: mix_unused runs in dev only (conductor#56).
        "cmd env MIX_ENV=dev mix compile --warnings-as-errors",
        # Fails on a compile-time loop between modules, and names it (conductor#5).
        "xref graph --format cycles --label compile-connected --fail-above 0",
        "format --check-formatted",
        "deps.unlock --check-unused",
        "credo --strict",
        # The suite in partitions at the same time, as CI runs it (conductor#407), with coverage: it runs once and
        # writes cover/cobertura.xml for the next step.
        "test.partitions --cover",
        # Fails on a changed line that no test runs, and names it: the gate of CI, with its base origin/master. The
        # merge base is the base, as diff-cover takes it, and the step reads no master (conductor#415).
        "cmd elixir scripts/changed-lines-covered.exs --compare-branch=origin/master",
        # Fails on a change of the decision core with no law in test/laws/, and names each core file: the gate of the
        # CI step "A core change has its law", with its base origin/master (conductor#474).
        "cmd elixir scripts/core-change-has-law.exs --compare-branch=origin/master",
        # Fails on a line that the branch adds to the old test GitHost: a new Gitea rule goes into the Gitea twin. The
        # CI step "The old test GitHost takes no new rule" runs the same shell line, with its base (conductor#607).
        "cmd sh -c 'diff=$(git diff --numstat \"$1\"... -- test/support/adapters/git_host/fake.ex) || exit 1; added=${diff%%[!0-9]*}; [ \"${added:-0}\" -eq 0 ] || { echo \"test/support/adapters/git_host/fake.ex takes no new line (docs/decisions/20261219211001-one-gitea-stand-in.md). Teach the rule to the Gitea twin, test/support/adapters/git_host/gitea/twin.ex.\"; exit 1; }' fake-takes-no-new-line origin/master"
      ]
    ]
  end

  defp docs do
    [
      main: "readme",
      output: "priv/static/docs",
      # ExDoc names the page of an extra by the base name of its file. Two READMEs would take readme-1.html and
      # readme-2.html, and leave `main` with no page, so the README of guides/ takes its own name (conductor#372).
      extras:
        [
          "README.md",
          "AGENTS.md",
          {"LICENSE", filename: "license"},
          {"guides/README.md", filename: "guides"}
        ] ++
          (Enum.sort(Path.wildcard("guides/**/*.md")) -- ["guides/README.md"]),
      groups_for_extras: [Guides: ~r/guides\//]
    ]
  end
end
