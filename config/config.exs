# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :conductor,
  ecto_repos: [Conductor.Runtime.Storage.Repo],
  generators: [timestamp_type: :utc_datetime]

# Background jobs: Oban keeps them in the app's SQLite database. No Pruner or Lifeline plugin yet.
config :conductor, Oban,
  repo: Conductor.Runtime.Storage.Repo,
  engine: Oban.Engines.Lite,
  notifier: Oban.Notifiers.PG,
  queues: [default: 10],
  plugins: false

# The Git host the GitHost Adapter talks to: the Gitea module, which reads and merges only the Cards of the one
# project named by its title (docs/decisions/0004-gitea-adapter.md). config/runtime.exs sets its URL and tokens.
config :conductor, :git_host, Conductor.Adapters.GitHost.Gitea
config :conductor, Conductor.Adapters.GitHost.Gitea, org: "dendral", project: "Conductor"

# The board reconcile: the Poller reads the Cards of the Build and Review columns every 10 seconds, when enabled
# (config/runtime.exs: BOARD_POLLER_ENABLED=true in production only).
config :conductor, Conductor.Runtime.Poller, enabled: false, every: 10_000

# The Owner merges each pull request by hand: Conductor picks no merge (conductor#20). Only the walking-skeleton test
# of conductor#15 turns it on. shortcut: the merge stays off until card 6b adds the CheckStep Reversible.
config :conductor, :auto_merge, false

# The Engineer Adapter: the module of the AI coding tool that each Card's Engineer runs. It builds its commands in
# Elixir, so config names the module only.
config :conductor, :engineer, Conductor.Adapters.Engineer.ClaudeCode

# The clone of each Card is <folder>/<repo>-<n>, cloned from <repo_base>/<repo>.git. claude_settings is the settings
# file of Claude Code for the Linux user of Conductor, where the Engineer folder is trusted before each start.
# keys_pause is the wait in milliseconds between two keys that the Fresh Start types into a session.
config :conductor, Conductor.Adapters.Engineer.ClaudeCode,
  folder: "/var/lib/conductor/engineers",
  repo_base: "ssh://git@dendral-git/dendral",
  claude_settings: "~/.claude.json",
  keys_pause: 500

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
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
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
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "\x24time \x24metadata[\x24level] \x24message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# The token folder (conductor#97): Conductor.Tokens writes each Engineer token and the TechLead token there, inside the
# Engineer folder. config/runtime.exs moves it with ENGINEER_FOLDER.
config :conductor, Conductor.Tokens, folder: "/var/lib/conductor/engineers/.tokens"

# The Authenticator of the API (conductor#97): the Owner's Linux user, who needs no token. The webhook secret of Gitea
# comes from GITEA_WEBHOOK_SECRET (config/runtime.exs).
config :conductor, Conductor.Inputs.API.Authenticator, owner: "francob411"

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
