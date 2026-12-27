import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/conductor start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :conductor, ConductorWeb.Endpoint, server: true
end

config :conductor, ConductorWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# A copy of Conductor on the workstation reads Conductor's own settings, ~/conductor/.env, at each boot, before any
# setting below (conductor#115, Conductor.Runtime.Deploy.Settings). So the copy gets the same settings whoever starts
# it: make start, a Deploy, or the Deploy of an older copy whose env holds no setting of the file.
if config_env() == :prod and System.get_env("CONDUCTOR_COPY") not in [nil, ""] do
  Conductor.Runtime.Deploy.Settings.load(Path.join(System.fetch_env!("HOME"), "conductor/.env"))
end

# Erlang's launcher puts the release's bin/, which holds the release's own program `conductor`, before the PATH.
# Each session that Conductor starts gets this PATH, so the release's bin/ goes: there `conductor` names the command
# of scripts/conductor (conductor#686, Conductor.Runtime.Deploy.ReleasePath).
case {System.get_env("RELEASE_ROOT"), System.get_env("PATH")} do
  {root, path} when is_binary(root) and is_binary(path) ->
    System.put_env("PATH", Conductor.Runtime.Deploy.ReleasePath.without_bin(path, root))

  _not_a_release ->
    :ok
end

# A setting with an empty value counts as not set: a copy of .env.example may hold `NAME=` (conductor#115).
setting = fn name -> if (value = System.get_env(name)) not in [nil, ""], do: value end

# Each Engineer runs as its Card's Linux user through sudo, which resets the environment (conductor#107). So the user
# gets the PATH and the locale of Conductor, and finds the same tools. Each Engineer's BEAM also takes a fixed share
# of the workstation's cores (conductor#456; guides/architecture/capacity.md, "The Engineers and CI Share the Cores"):
# `schedulers_per_runtime` schedulers and dirty CPU schedulers, 4 when CONDUCTOR_ENGINEER_SCHEDULERS is not set, and
# no busy-wait of an idle scheduler. A value that is not a whole number from 1 to 64 gets a warning, and 4.
schedulers_per_runtime =
  case Integer.parse(setting.("CONDUCTOR_ENGINEER_SCHEDULERS") || "4") do
    {n, ""} when n in 1..64 ->
      n

    _other ->
      IO.warn(
        "CONDUCTOR_ENGINEER_SCHEDULERS is not a whole number from 1 to 64: each Engineer's runtime takes 4 schedulers",
        []
      )

      4
  end

n = schedulers_per_runtime

config :conductor, Conductor.Adapters.AISession.ClaudeCode,
  schedulers_per_runtime: schedulers_per_runtime,
  user_env:
    for(name <- ["PATH", "LANG", "LC_ALL"], value = setting.(name), do: {name, value}) ++
      [{"ERL_FLAGS", "+S #{n}:#{n} +SDcpu #{n}:#{n} +sbwt none +sbwtdcpu none +sbwtdio none"}]

# The Gitea module of the GitHost Adapter: it reads with the role token of the reads, and merges with the
# reviewer's token, since only the reviewer and the Owner may merge (docs/decisions/0004-gitea-adapter.md). Every name
# here is in .env.example; no secret and no identity has a default in code (dendral/guides configuration.md, ADR
# 20261205165805).
config :conductor, Conductor.Adapters.GitHost.Gitea,
  read_token: setting.("GITEA_TOKEN"),
  merge_token: setting.("GITEA_REVIEWER_TOKEN")

# The Git host, its Board and the Owner: identities, so they have no default in code. The tests and the laws keep the
# stand-ins of config/test.exs, whatever the shell sets. A production start with one of them missing stops, below.
if config_env() not in [:test, :laws] do
  # The address that the Owner opens Gitea at, in each Gitea link that Conductor writes (conductor#505). With none,
  # the links name GITEA_URL. A value with no scheme or no host gets a warning, and the links name GITEA_URL.
  public_url =
    with url when is_binary(url) <- setting.("GITEA_PUBLIC_URL"),
         %URI{scheme: scheme, host: host}
         when scheme in ["http", "https"] and host not in [nil, ""] <-
           URI.parse(url) do
      url
    else
      nil ->
        nil

      _not_full ->
        IO.warn(
          "GITEA_PUBLIC_URL is not a full address, such as https://git.example.org: the links name GITEA_URL",
          []
        )

        nil
    end

  config :conductor, Conductor.Adapters.GitHost.Gitea,
    url: setting.("GITEA_URL"),
    public_url: public_url,
    org: setting.("GITEA_ORG"),
    project: setting.("GITEA_PROJECT")

  config :conductor, Conductor.Adapters.AISession.ClaudeCode,
    repo_base: setting.("ENGINEER_REPO_BASE")

  # The files of Conductor's home that each Card's Linux user gets (conductor#107): paths in that home, separated by
  # commas. With none, the list of config/config.exs stays.
  if home_files = setting.("ENGINEER_HOME_FILES") do
    config :conductor, Conductor.Adapters.AISession.ClaudeCode,
      home_files: String.split(home_files, ",", trim: true)
  end

  config :conductor, Conductor.Inputs.API.Authenticator, owner: setting.("CONDUCTOR_OWNER")
end

# The webhook of the Activepieces flow that emails the Owner each Delay (conductor#207). Its address is its secret. With
# none, Conductor alerts a Delay on the Board only, and logs a warning. The tests and the laws post to no flow, whatever
# the shell sets.
if config_env() not in [:test, :laws] do
  config :conductor, Conductor.Adapters.Activepieces, url: setting.("ACTIVEPIECES_ALERT_URL")
end

# The seconds after which a Card's Stop names each required check with no status on its newest commit (conductor#122).
# With none, Conductor uses 10 minutes (Conductor.Runtime.StateKeeper.StopView).
if no_ci_started_after = setting.("NO_CI_STARTED_AFTER") do
  config :conductor, :no_ci_started_after, String.to_integer(no_ci_started_after)
end

# The repos whose green Cards merge without a second CI run when master changed other files (conductor#777), separated by
# commas, or `off` for none. With no value, the list of config/config.exs stays. The tests and the laws keep theirs.
if (repos = setting.("MERGE_WITHOUT_SECOND_CI")) && config_env() not in [:test, :laws] do
  config :conductor,
         :merge_without_second_ci,
         if(repos == "off", do: [], else: String.split(repos, [",", " "], trim: true))
end

# The secret that signs each webhook of Gitea (conductor#97). With none, the API takes no webhook.
if gitea_webhook_secret = setting.("GITEA_WEBHOOK_SECRET") do
  config :conductor, Conductor.Inputs.API.Authenticator,
    gitea_webhook_secret: gitea_webhook_secret
end

# The session path that the scan of a reply and a tool output finds (conductor#226): the home folder of the Linux user
# that runs Conductor and its sessions. The tests and the laws keep the stand-in of config/test.exs.
# A start with no HOME, such as a bare systemd unit, still starts, and scans for secrets only.
if config_env() not in [:test, :laws] do
  config :conductor, Conductor.Inputs.OutputScan, session_paths: List.wrap(System.get_env("HOME"))
end

# The charts of the section Capacity (conductor#732): the host name of this machine, which is its label `host` in the store
# of the machine metrics (priv/systemd/conductor-metrics.service).
if config_env() not in [:test, :laws] do
  {:ok, workstation} = :inet.gethostname()
  config :conductor, Conductor.Inputs.Sensors.CapacityHours, workstation: to_string(workstation)
end

# The start command (mix conductor.start, lib/conductor/start.ex) sets the Engineer folder to a folder the user owns. With no ENGINEER_FOLDER,
# the folder of config/config.exs stays. The tests and the laws (config/laws.exs imports test.exs) keep the folders of
# config/test.exs, whatever the shell sets: a local test run in an Engineer's session must not write into the token
# folder of the running Conductor (conductor#118).
if (engineer_folder = System.get_env("ENGINEER_FOLDER")) && config_env() not in [:test, :laws] do
  config :conductor, Conductor.Adapters.AISession.ClaudeCode, folder: engineer_folder
  config :conductor, Conductor.Tokens, folder: Path.join(engineer_folder, ".tokens")
end

# The TechLead (conductor#291): TECH_LEAD=off starts none; with no value Conductor starts it. Its hand-offs are in
# ~/conductor/handoffs, beside Conductor's own settings. The tests and the laws keep config/test.exs.
if config_env() not in [:test, :laws] do
  config :conductor, :tech_lead, setting.("TECH_LEAD") != "off"

  if home = System.get_env("HOME"),
    do: config(:conductor, :tech_lead_handoffs, Path.join(home, "conductor/handoffs"))

  # The program of the AI Coding Tool (conductor#622): the one value that the AISession Adapter, the Reviewer Adapter
  # and the copy into each Card user's home read. With none, config/config.exs gives `claude`, found on PATH.
  if program = setting.("AI_TOOL_PROGRAM"), do: config(:conductor, :ai_tool_program, program)
end

# The board reconcile runs only where BOARD_POLLER_ENABLED=true: production. A preview, dev and the tests read no
# Board and start no Engineer (AGENTS.md, "Previews"). The tests and the laws keep the Poller off, whatever the shell
# sets: an Engineer's shell inherits BOARD_POLLER_ENABLED=true from the running Conductor, and a Poller pass during a
# scenario changes the Facts of its Cards (conductor#134).
if config_env() not in [:test, :laws] do
  config :conductor, Conductor.Runtime.Poller,
    enabled: System.get_env("BOARD_POLLER_ENABLED") == "true"
end

# The copy of Conductor on the workstation (conductor#40): Blue or Green, and the commit of a standby. Each copy runs
# as a release of MIX_ENV=prod (conductor#188); both use one database, DATABASE_PATH (~/conductor/conductor.db), which
# the start command sets. The tests and the laws are no copy, whatever the shell sets: an Engineer's shell inherits
# CONDUCTOR_COPY from the running Conductor.
if config_env() not in [:test, :laws] do
  config :conductor, Conductor.Runtime.Deploy,
    copy: System.get_env("CONDUCTOR_COPY"),
    standby: System.get_env("CONDUCTOR_STANDBY")
end

# The names of the RELEASE_ variables that the release script of this copy set (conductor#374). A Deploy unsets each
# one for the new copy, so its release script boots with its own sys.config, never the sys.config of this copy.
config :conductor, Conductor.Runtime.Deploy,
  release_env:
    for({name, _value} <- System.get_env(), String.starts_with?(name, "RELEASE_"), do: name)

if config_env() == :dev do
  if database_path = System.get_env("DATABASE_PATH") do
    config :conductor, Conductor.Runtime.Storage.Repo, database: database_path
  end
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :conductor, ConductorWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)\x24"E,
        # Gettext translations
        ~r"priv/gettext/.*\.po\x24"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/conductor_web/router\.ex\x24"E,
        ~r"lib/conductor_web/(controllers|live|components)/.*\.(ex|heex)\x24"E
      ]
    ]
end

if config_env() == :prod do
  # Each setting that the release needs (conductor#188). A missing one stops the start, and the error names it, never
  # a value.
  required = fn name, example ->
    case System.get_env(name) do
      value when value in [nil, ""] ->
        raise "environment variable #{name} is missing. For example: #{example}"

      value ->
        value
    end
  end

  database_path = required.("DATABASE_PATH", "~/conductor/conductor.db")

  # The identities of the Git host, its Board and the Owner (conductor#115): a start with none stops and names it.
  config :conductor, Conductor.Inputs.API.Authenticator,
    owner:
      required.(
        "CONDUCTOR_OWNER",
        "the Owner's Linux user, the account that may act as the Owner"
      )

  config :conductor, Conductor.Adapters.GitHost.Gitea,
    url: required.("GITEA_URL", "http://127.0.0.1:3000"),
    org: required.("GITEA_ORG", "the Gitea organization that owns the Board"),
    project: required.("GITEA_PROJECT", "the title of the Board, a project of that organization")

  config :conductor, Conductor.Adapters.AISession.ClaudeCode,
    repo_base: required.("ENGINEER_REPO_BASE", "ssh://git@gitea.example/my-org")

  config :conductor, Conductor.Runtime.Storage.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base = required.("SECRET_KEY_BASE", "the output of mix phx.gen.secret")

  config :conductor, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :conductor, ConductorWeb.Endpoint, secret_key_base: secret_key_base

  if System.get_env("CONDUCTOR_COPY") in [nil, ""] do
    host = System.get_env("PHX_HOST") || "example.com"

    config :conductor, ConductorWeb.Endpoint,
      url: [host: host, port: 443, scheme: "https"],
      http: [
        # Enable IPv6 and bind on all interfaces.
        # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
        # See the documentation on https://bandit.hexdocs.pm/Bandit.html#t:options/0
        # for details about using IPv6 vs IPv4 and loopback vs public addresses.
        ip: {0, 0, 0, 0, 0, 0, 0, 0}
      ]
  else
    # A copy on the workstation (conductor#188): the settings that `make start` and a Deploy give it. The port, the
    # Engineer folder and the read token by its env name, which a copy cannot run without. It serves the Owner's
    # browser on the workstation only, over HTTP, as the dev copy did.
    port = required.("PORT", "4011")
    _folder = required.("ENGINEER_FOLDER", "~/conductor-engineers")

    _read_token = required.("GITEA_TOKEN", "a Gitea token that reads the Board")

    config :conductor, ConductorWeb.Endpoint,
      url: [host: "localhost", port: String.to_integer(port), scheme: "http"],
      http: [ip: {127, 0, 0, 1}]

    # The server log of a copy (conductor#110, conductor#215): Logger's default handler, OTP's logger_std_h, writes
    # to the file ~/conductor/server-<copy>.log, not to the terminal (Conductor.Runtime.Deploy.Copy).
    # **Bound:** the handler moves the log to server-<copy>.log.0.gz when it passes 10 MB, the log_bytes of Deploy, and
    # keeps one old log: so the logs of a copy hold at most 20 MB, and those of both copies 40 MB, after any uptime
    # (guides/architecture/capacity.md, "The Stores of Deploy").
    # **Remover:** logger_std_h: each move of the log deletes the old log before it.
    copy = System.fetch_env!("CONDUCTOR_COPY")

    config :logger, :default_handler,
      config: [
        file:
          String.to_charlist(Path.join(System.fetch_env!("HOME"), "conductor/server-#{copy}.log")),
        max_no_bytes: 10_000_000,
        max_no_files: 1,
        compress_on_rotate: true
      ]
  end

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :conductor, ConductorWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :conductor, ConductorWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :conductor, Conductor.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://swoosh.hexdocs.pm/Swoosh.html#module-installation for details.
end
