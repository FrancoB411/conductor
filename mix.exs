defmodule Conductor.MixProject do
  use Mix.Project

  def project do
    [
      app: :conductor,
      version: "0.1.0",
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
      # Fixture .exs files are data for the tests, not tests.
      test_ignore_filters: [&String.starts_with?(&1, "test/fixtures/")]
    ]
  end

  def cli do
    [preferred_envs: [precommit: :test, coveralls: :test, "coveralls.cobertura": :test]]
  end

  def application do
    [mod: {Conductor.Application, []}, extra_applications: [:logger, :runtime_tools]]
  end

  # test/support holds code the tests share, such as the feature-file check (test/support/features.ex).
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # The boundary compiler checks the map of the app (lib/conductor/boundaries.ex). It is a dev and test dependency,
  # so the production build does not run it.
  defp compilers(:prod), do: [:phoenix_live_view] ++ Mix.compilers()

  # mix_unused warns on a public function that nothing in lib/ calls (conductor#23). It runs first, as its docs say.
  defp compilers(_env), do: [:unused, :boundary, :phoenix_live_view] ++ Mix.compilers()

  # mix_unused shows a hint, never a failure, for each public function that nothing calls (conductor#23;
  # docs/decisions/0006-code-simple-checks.md). It does not see calls from HEEx templates, from the router or from
  # a supervisor, so it leaves out the names that Phoenix, Ecto and Swoosh generate or call by name.
  defp unused do
    [
      severity: :hint,
      ignore: [
        # `use` and the compiler make these, such as __using__/1, __components__/0 and __phoenix_verify_routes__/1.
        {:_, ~r/^__.+__\??$/, :_},
        # A supervisor calls child_spec/1 by name.
        {:_, :child_spec, 1},
        # Ecto, Swoosh and Gettext make each function of these modules.
        Conductor.Runtime.Storage.Repo,
        Conductor.Mailer,
        ConductorWeb.Gettext,
        # Phoenix makes the router pipelines and the endpoint functions, and calls static_paths/0 and metrics/0.
        ConductorWeb.Router,
        ConductorWeb.Endpoint,
        {ConductorWeb, :static_paths, 0},
        {ConductorWeb.Telemetry, :metrics, 0},
        # The router calls each controller action, and Phoenix calls each view and template by name.
        {~r/^ConductorWeb\..*Controller$/, :_, 2},
        ~r/^ConductorWeb\..*(HTML|JSON)$/,
        # HEEx templates call these component functions.
        ConductorWeb.CoreComponents,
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
      {:yaml_elixir, "~> 2.12"},
      {:let_me, "~> 3.0"},
      # Keeps background work as jobs in the app's SQLite database (config/runtime.exs, the oban_jobs migration).
      {:oban, "~> 2.24"},
      # Periodic runs each poll loop at an interval, and skips a tick while the last run still goes (Conductor.Runtime.Poller).
      {:parent, "~> 0.13"},
      # Cabbage reads the scenarios with it; test only, so it never reaches production (test/features/app-template-11.feature).
      {:gherkin, "~> 2.0", only: :test},
      {:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false},
      {:lazy_html, ">= 0.1.0", only: :test},
      # Record and replay for code that calls an outside service (AGENTS.md, "Testing").
      {:req_cassette, "~> 0.6", only: :test},
      {:excoveralls, "~> 0.18", only: :test},
      # Property tests.
      {:stream_data, "~> 1.1", only: :test},
      # Runs each card's scenarios (test/features/*.feature) as ExUnit tests (AGENTS.md, "Testing").
      # shortcut: Cabbage 0.4.1 is little maintained and warns that ExUnit.Case.register_test/4 is deprecated;
      # fork or replace it if an Elixir or OTP upgrade breaks it
      {:cabbage, "~> 0.4", only: :test},
      # Builds test data with the app's factory module (test/support/factory.ex; engineering-guidelines.md, "Test data").
      {:ex_machina, "~> 2.8", only: :test},
      # Replaces a module's function in a test; test/test_helper.exs lists the modules to copy.
      {:mimic, "~> 2.0", only: :test},
      # Code security scan and dependency audit (code-scan workflow, scripts/code-scan-selfcheck.sh).
      {:sobelow, "~> 0.13", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      # Credo's standard checks on every PR (`mix precommit`; .credo.exs).
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      # Each part of the app calls only the parts it may. Its `use Boundary` macro is compiled into each part through
      # Conductor.Boundaries.Declare, so every env compiles; runtime: false keeps it out of the release, and the
      # compiler runs in dev and test only.
      {:boundary, "== 0.12.0", only: [:dev, :test], runtime: false},
      # Warns on a public function that nothing in lib/ calls (guides/architecture/changing-code.md).
      {:mix_unused, "~> 0.4.1", only: [:dev, :test], runtime: false}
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
        # Fails on a compile-time loop between modules, and names it (conductor#5).
        "xref graph --format cycles --label compile-connected --fail-above 0",
        "format --check-formatted",
        "deps.unlock --check-unused",
        "credo --strict",
        "test"
      ]
    ]
  end

  defp docs do
    [
      main: "readme",
      output: "priv/static/docs",
      extras: ["README.md", "AGENTS.md"] ++ Enum.sort(Path.wildcard("guides/**/*.md")),
      groups_for_extras: [Guides: ~r/guides\//]
    ]
  end
end
