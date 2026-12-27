# capture_log: Cabbage logs each step; the log shows only for a failed test.
# exclude: the laws of conductor#64 need Lean; the laws job runs them with `MIX_ENV=laws mix test --only laws`.
# The tests of broken copies (law_mutants, conductor#613) need Lean too.
# The checks on the real Claude Code need claude, tmux and a login, which CI lacks: `mix test --only real_claude`.
# The checks on real Card users need the root helper and its sudo rule of the workstation (conductor#107): `mix test
# --only card_users`.
# A pending stub names a Card that is not built yet (conductor#138, test/support/pending_feature.ex): `mix test --only
# pending` lists what is left, and the Card turns its stubs into real tests.
# A Scenario of an Epic test that does not pass yet carries the :gap tag (conductor#201,
# guides/architecture/card-lifecycle.md, "Epic done"): `mix test --only gap` lists what the Epic still lacks.
# The end-to-end checks open pages in a real browser (Playwright, test/visual/): `mix test --only e2e`; the job e2e of
# CI installs the browser and runs them in two parts at the same time, `mix test.e2e 1` and `mix test.e2e 2`
# (conductor#438).
# The scenarios of conductor#368 and conductor#385 run the real diff-cover, which the step "Changed lines are covered"
# of CI installs and runs them with: `mix test --only diff_cover`. The one of conductor#385 also needs `npm ci` in
# test/visual.
# The scenario of conductor#376 runs the real gitleaks, which the step "The full Secret Scan finds a secret in an old
# commit" of CI installs and runs it with: `mix test --only gitleaks`.
# The laws env prints the case count of this run (conductor#613, Conductor.LawCases). So the log of the job laws names
# it.
if Mix.env() == :laws, do: IO.puts(Conductor.LawCases.summary())

# The helper loads each module of Conductor in one order before any test. Then the code of a story state keeps one
# order of its attributes, whichever test runs first (Conductor.StoryPages.load_modules/0, conductor#582).
:ok = Conductor.StoryPages.load_modules()

ExUnit.start(
  capture_log: true,
  exclude: [
    :laws,
    :law_mutants,
    :real_claude,
    :pending,
    :gap,
    :card_users,
    :e2e,
    :diff_cover,
    :gitleaks
  ]
)

# A test writes only inside its own tmp folder, never into the workspace repo (conductor#385): the run fails when its
# tests changed the HEAD, the refs or the shallow file of the repo of this clone.
Conductor.WorkspaceGit.guard(File.cwd!())

# Mimic: list each module a test replaces a function of, one `Mimic.copy` line each, before the first test runs.
# Example: Mimic.copy(Req)
# The tests of the GitHost reads of the TechLead's start text and of its Checked line (conductor#310): a read that
# raises or never answers.
Mimic.copy(Conductor.Adapters.GitHost.Fake)

# The passes of the Measures Sensor on the old test GitHost, which holds no text of a session (conductor#596).
Mimic.copy(Conductor.Adapters.GitHost)
Mimic.copy(Conductor.FakeAISession)

# The test of the Measures Sensor gives the page loads of its period, or a store that does not answer (conductor#611).
Mimic.copy(Conductor.Inputs.PageLoads)
# The tests of ObanUniqueJob make the write of the Action log fail (conductor#59).
Mimic.copy(Conductor.Runtime.StateKeeper)
# conductor#737: a read of a missing CI log one minute later.
Mimic.copy(Conductor.Inputs.Sensors.Clock)
# conductor#545: a failed write of the result of a run into its job.
Mimic.copy(Oban.Repo)
Mimic.copy(Conductor.Runtime.StateKeeper.ActionTable)
Mimic.copy(Conductor.Runtime.StateKeeper.StopTable)
Mimic.copy(Conductor.Inputs.API.Queries.WhoAmI)

# Each Command module, read from lib/conductor/commands/ (conductor#249): a new Command adds no line here.
for name <- Conductor.Core.CommandNames.all(),
    do: Mimic.copy(Module.concat(Conductor.Commands, Macro.camelize(Atom.to_string(name))))

Mimic.copy(Req)
Mimic.copy(Conductor.Inputs.API.Queries.WhoAmI)

# The load work test of the pages (conductor#603) counts the reads of each Query and the graph drawings of each load.
for query <- [Controls, Lanes, Performance, Roadmap, ToDo],
    do: Mimic.copy(Module.concat(Conductor.Inputs.API.Queries, query))

Mimic.copy(ConductorWeb.LaneComponents)

# The Gitea twin, for the whole suite: the Gitea Adapter's url points at it (test/support/adapters/git_host/gitea/twin.ex, conductor#63).
# Each new Card's text passes SpecValid (conductor#199).
:ok = Conductor.Adapters.GitHost.Gitea.Twin.start(card_body: Conductor.Test.CardText.valid())

Ecto.Adapters.SQL.Sandbox.mode(Conductor.Runtime.Storage.Repo, :manual)

# The custom Credo checks (credo/checks/, .credo.exs) are not part of the app; their tests (test/credo/checks/) load
# them here, once. In `mix precommit` the `credo` task has started Credo already, so the result is not matched.
_started = Application.ensure_all_started(:credo)
for file <- Enum.sort(Path.wildcard("credo/checks/*.ex")), do: Code.require_file(file)
