import Config

# Each test partition has its own SQLite file (conductor#407, `mix test.partitions`): SQLite takes one writer at a time,
# so two partitions on one file would wait on each other. `mix test` with no partition writes conductor_test.db.
config :conductor, Conductor.Runtime.Storage.Repo,
  database: Path.expand("../conductor_test#{System.get_env("MIX_TEST_PARTITION")}.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox,
  # Each CI partition runs on a fixed share of the cores (conductor#456), so a test's write can hold the one writer's
  # lock past Exqlite's default wait of 2 seconds. The next writer waits up to 10 seconds, not "Database busy".
  busy_timeout: 10_000

# Each marker comment of a test needs Conductor's signature, whatever the day (conductor#760).
config :conductor, Conductor.Adapters.GitHost.MarkerSignature,
  signed_from: ~U[2026-01-01 00:00:00Z]

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :conductor, ConductorWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "SsaDucBvxpPZivceW1VSJTiz7Cc2qoOY6BxvfNLMEZXEI6lF3YTRiuDNkCpY27IO",
  server: false

# In test we don't send emails
config :conductor, Conductor.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# A test starts no queue: it runs the jobs of its own queue itself (Oban.Testing).
config :conductor, Oban, queues: false, testing: :manual

# No store of the machine metrics listens on port 9 of the tests, so no test reads the real one of the workstation
# (conductor#732). Conductor.Adapters.MetricsStore.Store stands in for it.
config :conductor, Conductor.Adapters.MetricsStore, url: "http://127.0.0.1:9/api/v1"
config :conductor, Conductor.Inputs.Sensors.CapacityHours, workstation: "Workstation-1"

# The Git host the GitHost Adapter talks to: the in-memory test GitHost (test/support/adapters/git_host/fake.ex).
config :conductor, :git_host, Conductor.Adapters.GitHost.Fake

# No roadmap: a Poller pass of a test reads no dependencies. The feature test of conductor#73 names its own repo.
config :conductor, roadmap: nil

# Each request of the Gitea module goes over HTTP to the Gitea twin, which test/test_helper.exs starts and names as the
# url (test/support/adapters/git_host/gitea/twin.ex). A contract test sends its requests to Req.Test instead, which replays the cassette
# that the test stubs for its own process (Conductor.Adapters.GitHost.Gitea.Cassette), so the contract tests stay async. A test reaches
# no real Gitea. No test config sets a receive_timeout for all Gitea calls: a short one made each test depend on the
# speed of the machine (conductor#140).
# The Git host and the Board of the tests are stand-ins: config/runtime.exs takes no GITEA_URL, GITEA_ORG or
# GITEA_PROJECT in the tests (conductor#115).
config :conductor, Conductor.Adapters.GitHost.Gitea,
  url: "http://127.0.0.1:3000",
  public_url: "https://git.dendral.net",
  org: "dendral",
  project: "Conductor",
  # The tests share one store of the kept ids of the Board and run at the same time, so the Adapter keeps none. A test
  # of the kept ids turns them on (test/support/kept_board_ids.ex, conductor#123).
  board_ids_secs: 0,
  req_options: [adapter: Conductor.Adapters.GitHost.Gitea.Twin.Route]

# The AI Session Adapter: the test Engineer, which records each start and runs nothing (test/support/fake_ai_session.ex).
config :conductor, :ai_session, Conductor.FakeAISession
config :conductor, :ai_session_tools, %{"fake" => Conductor.FakeAISession}

# No TechLead: a pass of the Engineers Sensor in a test starts none. The feature test of conductor#291 turns it on.
config :conductor, :tech_lead, false

# The Reviewer Adapter: the test Reviewer, which gives the saved answer of each round and runs nothing
# (test/support/fake_reviewer.ex).
config :conductor, :reviewer, Conductor.FakeReviewer

# The settings file of Claude Code for a test that starts the Claude Code Engineer with the default config: a file in
# the build folder, never the real ~/.claude.json of the user who runs the tests (conductor#42).
config :conductor, Conductor.Adapters.AISession.ClaudeCode,
  repo_base: "ssh://git@gitea.test/dendral",
  claude_settings: Path.expand("../_build/test/claude.json", __DIR__),
  keys_pause: 0,
  stop_wait: 100,
  # No API listens on port 9 of the tests, so a session wrapper that a test runs gets its refusal at once, and never
  # reaches the API of the running Conductor on the workstation (conductor#117).
  api_urls: ["http://127.0.0.1:9"],
  # The homes of the Card users and the root helper of the tests: the helper's own copy, which the stand-in sudo runs
  # in its test mode (test/support/claude_code_test_setup.ex), never the real one. No real login and no file of the real
  # home reach a test's Card user.
  homes: Path.expand("../_build/test/homes", __DIR__),
  user_helper: Path.expand("../priv/adapters/shell/session-user-root.sh", __DIR__),
  claude_login: Path.expand("../_build/test/claude-login.json", __DIR__),
  home_files: []

# The session path that the scan of a reply and a tool output finds (conductor#226): the stand-in of the home folder of
# the Linux user that runs the sessions, whatever user runs the tests.
config :conductor, Conductor.Inputs.OutputScan, session_paths: ["/home/dendral-session"]

# The token folder of the tests: a folder in the build folder, never the real Engineer folder (conductor#97). Its name
# is .tokens, as in the Engineer folder, so the tool policy sees a token file by the same name (conductor#72).
config :conductor, Conductor.Tokens, folder: Path.expand("../_build/test/.tokens", __DIR__)

# The Authenticator reads the Linux user of a test request from a test header (test/support/linux_user_header.ex), not
# from /proc/net/tcp, and checks the webhooks of the Gitea twin with a test secret (conductor#97).
config :conductor, Conductor.Inputs.API.Authenticator,
  owner: "the-owner",
  linux_user: Conductor.Test.LinuxUserHeader,
  gitea_webhook_secret: "test webhook secret"

# Deploy in the tests of conductor#40 and conductor#188: short waits, and stand-ins for the build, the migration and the
# server of a copy (test/fixtures/shell/deploy/), so no test compiles, migrates or starts a real copy. The checkout is
# the real one of config/config.exs. The tests set `home` and `copy`.
# The login watch of a test joins the events of one write in 20 ms (conductor#564).
config :conductor, Conductor.Runtime.LoginWatch, settle: 20

config :conductor, Conductor.Runtime.Deploy,
  every: 100,
  take_every: 50,
  wait_every: 50,
  smoke_secs: 30,
  # No front door: no test takes the real port 4010. The tests of conductor#132 set a free port.
  front_door: nil,
  # No watch after a hand-over: the old copy exits at once. The tests of RollBack (conductor#211) set their own.
  watch_secs: 0,
  build: [[Path.expand("../test/fixtures/shell/deploy/build", __DIR__)]],
  migrate: [Path.expand("../test/fixtures/shell/deploy/migrate", __DIR__)],
  server: [Path.expand("../test/fixtures/shell/deploy/copy", __DIR__)]

# The tests hand the Command write_settings themselves: no start hands it outside the sandbox (conductor#72).
config :conductor, Conductor.Inputs.API.SettingsJob, at_start: false

# No Clock Fact at the start of the tests: it would write the Stops and the weekly refactor list outside each test's
# sandbox. Each test that reads the time sends its own Clock Fact.
config :conductor, Conductor.Inputs.Sensors.Clock, first_read: false

# The locked files of each repo (conductor#99): the repo `own-list` of the tests of conductor#99 has its own list, and
# every other repo uses the app template's list (config/config.exs).
config :conductor, Conductor.Core.Approval, locked_files: %{"own-list" => ["X.md"]}

# No repo merges without a second CI run (conductor#777): a test of it names its own repo.
config :conductor, :merge_without_second_ci, []

# The Docs at /docs (conductor#363): a stand-in folder of two pages, so no test runs `mix docs`. The build of a Deploy
# writes the real Docs to priv/static/docs.
config :conductor, docs_from: Path.expand("../test/fixtures/docs", __DIR__)

# The read of the Draft column gets a long time limit, so no test depends on the speed of the machine (conductor#713).
# The test of the time limit sets its own.
config :conductor, Conductor.Inputs.Sensors.DraftCards, timeout: 60_000
