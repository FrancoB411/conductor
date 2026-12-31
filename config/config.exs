# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :conductor,
  ecto_repos: [Conductor.Runtime.Storage.Repo],
  generators: [timestamp_type: :utc_datetime],
  # The Owner's time zone, an IANA name: each time that Conductor writes for a person, such as the Delay email and the
  # TechLead's to-do list, shows in it (Conductor.Core.OwnerTime, conductor#343). Another owner sets their own here.
  # Stored times keep UTC.
  owner_time_zone: "America/New_York",
  # The GitHub repo of Conductor, where the landing page sends a visitor to read the source (conductor#375). It is the
  # address of the product, the same for every user, so it lives here and not in .env.
  github_url: "https://github.com/FrancoB411/conductor",
  # The address of the public site (conductor#375). The preview card of its landing page names it, as a chat app needs
  # an absolute URL (ConductorWeb.LandingPage.public_assigns/0, conductor#420).
  public_url: "https://conductor.dendral.net"

# The time zone database of Elixir, which knows only UTC without one (conductor#343).
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# Background jobs: Oban keeps them in the app's SQLite database. The new copy puts back each job that a hand-over of
# Deploy stopped before its queue starts (`Conductor.Runtime.ObanUniqueJob.PutBack`, conductor#696). Lifeline is the
# second guard: it puts back each job that is still `executing` after 12 minutes (conductor#40, ADR 0028). 12 minutes is
# the longest Command limit, the review limit of 10 minutes (`timeout_secs` of the Reviewer below), plus 2
# (conductor#545). No Cron.
# The jobs table holds about 900 jobs after 1,000 Card runs (ObanUniqueJob states the bound): the StateKeeper deletes
# the jobs of a Card that reaches Done after they ran, and the Pruner deletes each job that ran more than 30 days ago
# (conductor#196, docs/decisions/20261205042153-done-card-jobs-go.md).
config :conductor, Oban,
  repo: Conductor.Runtime.Storage.Repo,
  engine: Oban.Engines.Lite,
  notifier: Oban.Notifiers.PG,
  queues: [default: 10],
  plugins: [],
  lifeline: [rescue_after: {12, :minutes}],
  pruner: [max_age: {30, :days}]

# The Git host the GitHost Adapter talks to: the Gitea module, which reads and merges only the Cards of the one
# project named by its title (docs/decisions/0004-gitea-adapter.md). config/runtime.exs sets its URL, its organization,
# the project and the tokens, from GITEA_URL, GITEA_ORG, GITEA_PROJECT and the GITEA_ tokens of .env.example.
config :conductor, :git_host, Conductor.Adapters.GitHost.Gitea

# The Pollers of the Sensors (conductor#205), when enabled (config/runtime.exs: BOARD_POLLER_ENABLED=true in production
# only): each pull Sensor, such as the board reconcile of the Build and Review columns, reads every 10 seconds, and the
# Clock every second. The Poller stops a read that runs past 60 seconds: a board reconcile reads each Card of Build and
# Review, a few Gitea calls each, and ends in a few seconds.
config :conductor, Conductor.Runtime.Poller,
  enabled: false,
  every: 10_000,
  clock_every: 1_000,
  # The Measures Sensor reads every 10 minutes: a day's measures are due once, after the day ends (conductor#94).
  measures_every: 600_000,
  # A read of the Measures Sensor that fails runs again after 30 seconds (conductor#722).
  measures_retry: 30_000,
  # The Capacity Sensor reads every 10 minutes (conductor#669).
  capacity_every: 600_000,
  # The CI Sensor reads every 10 minutes, and stops a read that runs past 5 seconds (conductor#670).
  ci_every: 600_000,
  ci_timeout: 5_000,
  # The MasterCI Sensor reads every 30 seconds (conductor#777), so Deploy, which checks each minute, sees a green commit
  # at its next check.
  master_ci_every: 30_000,
  timeout: 60_000

# The repos whose green Cards merge without a second CI run when master changed other files (conductor#777,
# Conductor.Core.SecondCI). MERGE_WITHOUT_SECOND_CI names other repos, or `off` for none (config/runtime.exs).
config :conductor, :merge_without_second_ci, ["conductor"]

# The login watch (conductor#564) waits 500 ms after an event of the login file. So the events of one write give one
# copy of the login.
config :conductor, Conductor.Runtime.LoginWatch, settle: 500

# The CILog Sensor (conductor#341) stops a read of the CI logs of a Card that runs past 60 seconds, as the Poller
# stops a read: a test log is about 4 MB, and a red CI has a few failed jobs.
config :conductor, Conductor.Inputs.Sensors.CILog, timeout: 60_000

# The DraftCards Sensor stops its read of the Draft column, for "build <n>" in the TechLead's chat, after 1.5 seconds
# (conductor#713): the hook that sends the line waits 2 seconds for the answer.
config :conductor, Conductor.Inputs.Sensors.DraftCards, timeout: 1_500

# Deploy (conductor#40, lib/conductor/runtime/deploy.ex): the two copies of Conductor, Blue and Green, in the folders
# of `home`, and their web ports. `front_door` is the fixed address of Conductor (conductor#132): the copy that holds the
# lock also answers on it, so a caller asks one port whichever copy works. `copy` and `standby` come
# from CONDUCTOR_COPY and CONDUCTOR_STANDBY (config/runtime.exs); a Conductor with no copy takes no lock and deploys
# nothing. Times in milliseconds, except the build and smoke times in seconds. The worst case of a Deploy is one check,
# the build with its migration, and the smoke test: 60 s + 240 s + 300 s = 10 minutes (conductor#40).
# Each copy runs as a release of MIX_ENV=prod (conductor#188, Phoenix "Deploying with Releases"): the standby runs
# `checkout`, then `build`, then `migrate`, all with MIX_ENV=prod, before it starts `server` and smoke tests it. The
# start command (lib/conductor/start.ex) runs the same `build`, `migrate` and `server`. `:commit` in a checkout step is
# the commit of the Deploy.
config :conductor, Conductor.Runtime.Deploy,
  # The repo of Conductor itself: Deploy takes a commit of its master only when CI passed on it (conductor#777).
  repo: "conductor",
  home: "~/conductor",
  copy: nil,
  standby: nil,
  ports: %{"blue" => 4011, "green" => 4012},
  front_door: 4010,
  every: 60_000,
  take_every: 1_000,
  wait_every: 2_000,
  build_secs: 240,
  smoke_secs: 300,
  # RollBack (conductor#211): after the hand-over, the old copy watches the new copy this long, and takes the lock back
  # when the new copy crashes in it. 5 minutes: the common bake time of a deploy, and the first 30 Poller passes (10 s)
  # and 5 checks of master of the new copy. The new copy deploys nothing in it.
  watch_secs: 300,
  # The failed-commit file keeps at most this many characters of the error, and bytes of the end of the build log.
  error_chars: 2_000,
  # The build log keeps the last log_bytes of a build, and the server log of a copy moves to its old log at this size
  # (config/runtime.exs): the two server logs of a copy hold at most 20 MB (guides/architecture/capacity.md).
  log_bytes: 10_000_000,
  checkout: [
    ~w(git fetch --quiet origin master),
    ["git", "checkout", "--quiet", "--force", "--detach", :commit]
  ],
  build: [
    ~w(mix deps.get --only prod),
    ~w(mix compile),
    ~w(mix assets.deploy),
    # The Docs of this commit, which the release serves at /docs (conductor#363).
    ~w(mix docs),
    ~w(mix release --overwrite)
  ],
  # Each migration only adds (guides/architecture/changing-code.md), so the copy that works runs on the new schema.
  migrate: ["_build/prod/rel/conductor/bin/conductor", "eval", "Conductor.Release.migrate()"],
  server: ~w(_build/prod/rel/conductor/bin/conductor start)

# The locked files (conductor#84, conductor#99): an Engineer changes one only when the Card names it at the Owner's move
# into Build. `locked_files` gives a repo of the Board its own list; a repo with no list uses `app_template_files`, the
# copies that every app holds from the app template. Conductor reads each list at compile time.
config :conductor, Conductor.Core.Approval,
  app_template_files: ["AGENTS.md", "PHOENIX.md", "engineering-guidelines.md"],
  locked_files: %{}

# The time budget of each Cause of a Stop, in seconds, or nil for none (conductor#83, conductor#94). Each key is one
# Cause: the keys are the one list of Causes, and a Stop of any other Cause cannot start (conductor#536). A Stop past
# its budget is a Delay. `merge-not-run` starts once the merge budget passed, which Conductor sets from its own merge
# history (`Conductor.Core.Stops.merge_budget/1`), so its own budget is 0. `session-not-ended` never becomes a Delay.
# Conductor reads the budgets at compile time.
config :conductor, Conductor.Core.Stops,
  budgets: %{
    "owner-decision" => 1800,
    # An Engineer's question, a spent code review, or a Card with no pull request: the TechLead decides (conductor#650).
    "tech-lead-decision" => 1800,
    "guard-refused" => 1800,
    "ci-running" => 1800,
    "ci-failed" => 900,
    "conductor-error" => 1800,
    "merge-not-run" => 0,
    "session-not-ended" => nil,
    "engineer-waiting" => nil,
    "merge-waiting" => nil,
    "engineer-not-started" => 600,
    # An Engineer that keeps dying soon after its start gets no new start (conductor#654): the TechLead decides.
    "engineer-keeps-dying" => 1800,
    "blocked" => 1800,
    "spec-invalid" => 1800,
    "pull-request-unlinked" => 1800,
    # A lost login (conductor#564): Conductor restarts the Engineer once, so a Stop that lasts 30 minutes waits on the
    # TechLead.
    "logged-out" => 1800
  },
  # The seconds from the start of an Engineer to its first hook (conductor#472). Within it the Card has no Stop; past
  # it the Card gets `engineer-not-started`. Most Engineers send their first hook within a minute: the clone and the AI
  # Coding Tool start, then Conductor types the first prompt.
  start_budget: 300,
  # The seconds that a Command of a Card may stay queued or run, and that a Card may wait on Conductor's next Command,
  # before the Card gets `conductor-error` (conductor#492). Within it the Card has no Stop: "Conductor acts".
  acting_budget: 600

# The budget of each capacity signal (conductor#669): the one list. The Owner changes a value here. Each is a percentage,
# but the two of CI. `cpu` is the busy share of the processors of a machine, as the average of 30 minutes (conductor#801);
# its chart on the Progress page reads the same budget. `container` is the memory of a container, of its own limit.
# `ci_queue` and `ci_idle` are minutes (conductor#670): the 90th percentile of the queue wait of the CI jobs, and how long
# a CI job waits while the runner runs nothing. The TechLead's to-do list contains each signal near its budget or past it
# (conductor#782).
#
# `levels` is the one place of the warning levels: the shares of a budget at which a warning of the TechLead starts
# (`warn`) and under which it ends (`until`). A kind that is not named has the `default` level. `ci_learned` is the
# learned budget of a CI job, 1.25 times its usual run time: a job that does not change is at 80% of it, so it warns
# later. A run time under `least`, in minutes, gives no warning. `cpu` warns at its budget itself, as CI work often keeps
# the processors at 80% of it, and `trend: false` gives no warning for a trend while the processors have room.
config :conductor, Conductor.Core.Capacity,
  budgets: %{
    memory: 85,
    swap: 50,
    disk: 85,
    cpu: 90,
    container: 90,
    ci_queue: 5,
    ci_idle: 30
  },
  levels: %{
    default: %{warn: 0.8, until: 0.75},
    cpu: %{warn: 1.0, until: 0.9, trend: false},
    ci_idle: %{warn: 10 / 30, until: 10 / 30},
    ci_learned: %{warn: 0.9, until: 0.85, least: 1}
  }

# The charts of the section Capacity of the Progress page (conductor#732): the jobs that the CI runner runs at the same
# time (guides/architecture/capacity.md, "The Engineers and CI Share the Cores").
config :conductor, Conductor.Core.CapacityCharts, ci_places: 4

# The fixed budget of the run time of a CI job, in minutes, by its workflow and its name (conductor#670). Every other
# job gets a learned budget (`Conductor.Core.CiCatalog`).
config :conductor, Conductor.Core.CiCatalog,
  jobs: %{"PR QA / laws" => 5, "PR QA / suite" => 8, "PR QA / e2e-1" => 8, "PR QA / e2e-2" => 8}

# The HTTP API of the store of the machine metrics on this machine (priv/systemd/conductor-metrics.service, conductor#668).
config :conductor, Conductor.Adapters.MetricsStore, url: "http://localhost:8428/api/v1"

# The AI Session Adapter: the module of the AI coding tool that each Card's Engineer runs. It builds its commands in
# Elixir, so config names the module only.
config :conductor, :ai_session, Conductor.Adapters.AISession.ClaudeCode

# The AI coding tools that a restart of one Card's Engineer may swap it to, each name with its module (conductor#212).
config :conductor, :ai_session_tools, %{"claude_code" => Conductor.Adapters.AISession.ClaudeCode}

# The TechLead (conductor#291): Conductor starts it when no session of it runs, through the AI Session Adapter.
# :tech_lead false starts none (TECH_LEAD=off, config/runtime.exs). :tech_lead_tool names its tool in
# :ai_session_tools; nil names the tool of :ai_session. :tech_lead_handoffs is the folder of its hand-offs: its first
# prompt names the newest file there. config/runtime.exs moves the folder to ~/conductor/handoffs.
config :conductor, :tech_lead, true
config :conductor, :tech_lead_tool, nil
config :conductor, :tech_lead_handoffs, "/var/lib/conductor/handoffs"

# The seconds within which the TechLead reads an item of its to-do list after Conductor typed it into its session; an
# item that no read list holds by then goes on the Owner's list as `not-acknowledged` (conductor#275).
config :conductor, :ack_within, 600

# From this time, a marker comment counts only with Conductor's signature (conductor#760). It lies after the Deploy of
# conductor#760: the version before it writes its comments with no signature, and those still count.
config :conductor, Conductor.Adapters.GitHost.MarkerSignature,
  signed_from: ~U[2026-12-28 00:00:00Z]

# The clone of each Card is <folder>/<repo>-<n>, cloned from <repo_base>/<repo>.git (ENGINEER_REPO_BASE,
# config/runtime.exs). claude_settings is the settings
# file of Claude Code for the Linux user of Conductor, where the Engineer folder is trusted before each start.
# keys_pause is the wait in milliseconds between two keys that the Fresh Start types into a session. stop_wait is the
# longest wait in milliseconds for Claude Code to quit after "/exit", before the Stop ends its tmux session (conductor#58).
# api_urls are the addresses of the API that the hook of each session asks before each tool call (conductor#72): the
# front door only, which leads to the copy that holds the lock (conductor#132). hook_secs is the hook's whole wait for them.
config :conductor, Conductor.Adapters.AISession.ClaudeCode,
  folder: "/var/lib/conductor/engineers",
  claude_settings: "~/.claude.json",
  keys_pause: 500,
  # The models that a restart of one Card's Engineer may name, as `claude --model` takes them (conductor#212).
  models: ["opus", "sonnet", "haiku"],
  stop_wait: 20_000,
  api_urls: ["http://127.0.0.1:4010"],
  hook_secs: 2,
  # Each Engineer runs as the Linux user of its Card, card-<repo>-<n>, with its home in `homes` (conductor#107). The
  # root helper `user_helper` makes and removes that user; scripts/setup-session-helper.sh installs it once, with its
  # sudo rule. Each start copies into the home the Claude login of Conductor's user (`claude_login`, without its
  # refresh token), and the files `home_files` of Conductor's home (ENGINEER_HOME_FILES, config/runtime.exs): what the
  # Engineer needs to push to the Git host and to reach the Gitea MCP server.
  homes: "/home",
  user_helper: "/opt/dendral-session-helper/session-user-root.sh",
  claude_login: "~/.claude/.credentials.json",
  home_files: [
    ".gitconfig",
    ".claude/settings.json",
    ".mix",
    ".ssh/config",
    ".ssh/known_hosts",
    ".ssh/dendral_git",
    ".ssh/dendral_git.pub",
    ".config/dendral/gitea-mcp.token"
  ]

# The program of the AI Coding Tool (conductor#622): the TechLead, each Engineer's copy and each code review run it.
# AI_TOOL_PROGRAM of ~/conductor/.env gives its full path (config/runtime.exs); with none, PATH finds claude.
config :conductor, :ai_tool_program, "claude"

# The Reviewer Adapter: the module of the AI coding tool that runs each code review (conductor#165). It runs the
# program of :ai_tool_program; timeout_secs limits one review; model nil runs the default model of claude, as the
# Engineer does.
config :conductor, :reviewer, Conductor.Adapters.Reviewer.ClaudeCode

config :conductor, Conductor.Adapters.Reviewer.ClaudeCode,
  timeout_secs: 600,
  model: nil

# At each start of the copy that does the work, ObanUniqueJob writes the settings of the TechLead's session with the
# tool policy (conductor#72). The tests turn it off: they hand the Command themselves.
config :conductor, Conductor.Inputs.API.SettingsJob, at_start: true

# The first Clock Fact at each start of the work (conductor#126): the API reads the time from the StateKeeper, so the
# start sends one before the work that asks for it, also with the Pollers off.
config :conductor, Conductor.Inputs.Sensors.Clock, first_read: true

# Configure the endpoint
config :conductor, ConductorWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: ConductorWeb.ErrorHTML, json: ConductorWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Conductor.PubSub,
  live_view: [signing_salt: "+58LcUyJ"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :conductor, Conductor.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  conductor: [
    args:
      ~w(js/app.js js/first_paint.js js/lane_stack.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  conductor: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ],
  # The stylesheet of the screen designs (test/visual/designs/README.md, conductor#248): the theme of app.css and the
  # classes of the designs. `mix tailwind designs` builds it; test/visual/shoot.mjs reads it.
  designs: [
    args: ~w(
      --input=test/visual/designs/designs.css
      --output=test/visual/designs/out/designs.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "\x24time \x24metadata[\x24level] \x24message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# The token folder (conductor#97): Conductor.Tokens writes each Engineer token and the TechLead token there, inside the
# Engineer folder. config/runtime.exs moves it with ENGINEER_FOLDER.
# `endpoint` names the module whose config holds the key that signs each token: Conductor.Tokens reads it here, so no
# compile loop goes from the GitHost Adapter through the Endpoint (conductor#760).
config :conductor, Conductor.Tokens,
  folder: "/var/lib/conductor/engineers/.tokens",
  endpoint: ConductorWeb.Endpoint

# The Authenticator of the API (conductor#97): the Owner's Linux user, who needs no token, comes from CONDUCTOR_OWNER,
# and the webhook secret of Gitea from GITEA_WEBHOOK_SECRET (config/runtime.exs).

# The tool policy (conductor#72): a grant of the Owner lasts write_grant_max_min minutes at most.
config :conductor, Conductor.Inputs.API, write_grant_max_min: 30

# The roadmap graph (conductor#73): the GitHost Sensor reads the dependencies of the open Cards of the milestone
# `milestone` of `repo`, and the milestone's count, on each run of the Poller (conductor#302), and the RedrawRoadmap
# Command writes the graph to the file `path` on the branch `branch` of that repo, not on master (conductor#161).
# config/test.exs sets it to nil, so no Poller pass of a test reads it.
config :conductor, :roadmap,
  repo: "conductor",
  milestone: "Feature parity",
  branch: "roadmap-graph",
  path: "ROADMAP-GRAPH.md"

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
