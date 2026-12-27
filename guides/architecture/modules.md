# Modules

## Purpose and Goals

> "We should have a clear sense of who's responsible for what." (the Owner, 2026-10-26)

This guide defines the design of Conductor: every part, its single job, and the folder and module where it lives. It names only the parts that exist ([About the guides](../README.md)). A Card that adds, moves or removes a part changes this guide in the same pull request.

This design moves three goals forward:

- **Legibility.** A reader finds any part from its name and sees its job from its folder.
- **Reliability.** The build fails when a module calls a part outside its Boundary ([Boundary](boundary.md#how-conductor-keeps-the-rules)).
- **Reproducibility.** Modules in `Conductor.Core` contain only pure functions, so the StateKeeper calculates the same Stage from the same Facts after any restart or Deploy.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

Conductor uses Hexagonal Architecture (ports and adapters) with a functional core and an imperative shell. `Conductor.Inputs`, `Conductor.Commands` and `ConductorWeb` face the roles, `Conductor.Adapters` face outside tools, `Conductor.Config` is an empty Boundary part, `Conductor.Runtime` runs processes, and `Conductor.Core` calculates decisions. Each other group is one folder under `lib/conductor/` and one Boundary part.

(checked by review: an impure call, such as a read of the clock, a file or the network, in `lib/conductor/core/`)

---

## The Parts

### 1. `Conductor.Inputs` (`lib/conductor/inputs/`)

1. **API (`inputs/api/`):** Takes every action that needs authorization. Callers send three kinds through it: a Command, a query, and a webhook that an outside system pushes in.
   - **Authenticator (`inputs/api/authenticator/`):** Proves who a caller is before Conductor takes any Command, query or webhook.
   - **Router (`inputs/api/router.ex`):** Holds every route. The Endpoint forwards `/api` to it.
2. **Sensors (`inputs/sensors/`):** Sensors bring every Fact from the OutsideWorld into Conductor. Only a Sensor reads the OutsideWorld. A pull Sensor reads through an Adapter. A push Sensor sits behind the API, and the API hands it each webhook that it lets in:
   - **GitHost (`sensors/git_host/`):** Reads comments, pull requests, CI status, and the dependencies of the open Cards of the roadmap milestone with the milestone's count and the roadmap graph file on its own branch, `roadmap-graph`. Its `DependencyReader` also reads the open Cards on the Board, in any repo, each with its milestone and its dependencies, the open milestones of the organization, and every Card of each of these milestones, open and closed, with its dependencies, for the dependency tray and the Milestones panel (conductor#485). Its `MarkerReader` reads marker comments. Its `FailedJobReader` reads the log of each failed CI job of a red commit on its own ([Red CI](card-lifecycle.md#red-ci)). A Card's pull request is the one that the Git host links to the Card, by the Git host's own rule.
   - **Board (`sensors/board.ex`):** Reads the Owner's moves on the Board.
   - **DraftCards (`sensors/draft_cards.ex`):** Lists the Cards in Draft on the Board, when a bare number of the Owner's grant line needs them ([Tool Policy](tool-policy.md#4-the-owners-override)). It sends no Fact: the API answers the line with the list.
   - **Clock (`sensors/clock.ex`):** Reads the system clock and emits each tick as a Fact. No other module reads time.
   - **EngineerState (`sensors/engineer_state.ex`):** A push Sensor only. It sits behind the API, and receives each webhook that an Engineer's AI Coding Tool sends. No other module calls it.
   - **SessionEnd (`sensors/session_end.ex`):** A push Sensor that the API calls at the end of each Engineer session. It reads the tokens of the session through the AI Session Adapter, and sends one `SessionEnd` Fact ([UI and Operations](ui-and-operations.md#3-controls-and-token-tracking)).
   - **Engineers (`sensors/engineers.ex`):** Reads through the AI Session Adapter which Engineer sessions run, and whether the TechLead's session runs. It sends one `Engineers` Fact on each Poller pass.
   - **EngineerFiles (`sensors/engineer_files.ex`):** Reads the facts of the files of a Card's Engineer that the tool policy needs, for the API ([Tool Policy](tool-policy.md)). It sends no Fact: the API judges one tool call with the answer.
   - **Measures (`sensors/measures.ex`):** Reads on its own Poller what the Performance measures need from the OutsideWorld. It sends one `MeasureInputs` Fact for each due day or week, and reads again soon after a failed read ([Signal Loop and State](loop-and-state.md#3-sensors), [section 6](#6-conductorruntime-libconductorruntime)).
   - **Capacity (`sensors/capacity.ex`):** Reads the capacity signals of the machines through the MetricsStore Adapter, on its own Poller. It sends one `CapacityRead` Fact ([UI and Operations](ui-and-operations.md#6-capacity-budgets)).
   - **CapacityHours (`sensors/capacity_hours.ex`):** Reads the last 24 hours of the machines through the MetricsStore Adapter, when the Progress page loads. It sends no Fact: the API gives the charts to the page ([UI and Operations](ui-and-operations.md#the-section-capacity)).
   - **MasterCI (`sensors/master_ci.ex`):** Reads the CI result of the newest commits of master through the GitHost Adapter, on its own Poller. It sends one `MasterCI` Fact for each repo ([Signal Loop and State](loop-and-state.md)).
   - **CI (`sensors/ci.ex`):** Reads the runs and the jobs of CI of every repo of the organization through the GitHost Adapter, on its own Poller. It sends one `CiJobs` Fact ([UI and Operations](ui-and-operations.md#the-ci-budgets)).
   - **CILog (`sensors/ci_log.ex`):** Reads the log of each failed CI job of a Card's newest commit through the GitHost Adapter, when the API's query `ci_log` asks, and the API gives its answer to the caller. Each read runs in its own process with a time limit, and sends a `SensorRead` Fact, as each pull Sensor's read does: two failed reads in a row make the CILog Sensor unreachable.
3. **PageLoads (`inputs/page_loads.ex`):** Keeps the duration of each page load of today, at most 500 for each hour, from the telemetry of each background load. It is no Sensor: it reads nothing of the OutsideWorld. The Measures Sensor reads it for the measure "Page load (p90)" ([conductor#611](https://git.dendral.net/dendral/conductor/issues/611)).

---

### 2. `ConductorWeb` (`lib/conductor_web/`)

The pages (Displays). `ConductorWeb` is its own boundary, apart from `Conductor.Commands`: a Display listens to the EventBus in `Conductor.Runtime`, and `Conductor.Runtime` runs the Commands. In one group, the two would make a dependency loop, and the Boundary compiler would fail the build.

1. **Displays (`lib/conductor_web/live/`):** LiveView pages that subscribe to the EventBus, update when Facts change, and send the Owner's Commands through the API ([Boundary](boundary.md#the-rules) rule 7). The Progress page and the Controls page load their snapshot in the background, one load at a time, through `LoadInBackground` ([conductor#603](https://git.dendral.net/dendral/conductor/issues/603)). The Progress page (`ProgressLive`) reads its facts through the queries (`Progress`) and puts them into the words of its parts (`ProgressRows`, `ProgressMeasures`, `CardsPerDay` for the tile "Cards done per day", and `CapacityMeasures` for the section Capacity). After it shows its data, it draws the graph of each open milestone in the background. It draws a Shipped graph only when the Owner opens its drawer. `MilestoneDrawings` picks the next graph and keeps each drawing ([UI and Operations](ui-and-operations.md#2-displays-and-the-progress-page)). The Controls page (`ControlsLive`) reads its values through the controls query of the API and reads it again at each Event of the EventBus (kept by `test/conductor_web/live/controls_live_test.exs`). A page calls no StateKeeper function (checked by review: the boundary compiler cannot tell the StateKeeper from the EventBus, as both are in `Conductor.Runtime`). Static assets live in `priv/static/`.
2. **Endpoint (the rest of `lib/conductor_web/`):** The endpoint, router and controllers serve the HTTP endpoints of the API and hold no business logic.

---

### 3. `Conductor.Commands` (`lib/conductor/commands/`)

One module per Command. A Command that writes a result posts it as a marker comment ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)). `ObanUniqueJob` runs every Command as Conductor's only path out to the OutsideWorld ([Boundary](boundary.md#the-rules) rule 5). A Command owns no files and no scripts; it calls an Adapter function, and the Adapter performs the work. Each Command is one module that names itself (`use Conductor.Command, name: ...`) and declares the params it reads from its job. Conductor finds each Command in `lib/conductor/commands/` when it compiles, so a new Command is one new file and edits no shared list.

---

### 4. `Conductor.Config` (`lib/conductor/config.ex`)

One module, `lib/conductor/config.ex`, declares the Config boundary, and holds no code. No rules file exists: the Transition and Check modules of `core/lifecycle/` are the lifecycle rules. The StateKeeper's helper `runtime/state_keeper/settings.ex` saves each Setting that the Owner sends ([UI and Operations](ui-and-operations.md#3-controls-and-token-tracking)).

---

### 5. `Conductor.Core` (`lib/conductor/core/`)

Modules in `Conductor.Core` contain only pure functions: no processes, no clock reads ([Boundary](boundary.md#the-rules) rule 8), no I/O, and no telemetry calls.

1. **Lifecycle (`core/lifecycle/`):**
   - **Transitions (`lifecycle/transitions/`, `lifecycle/transition.ex`):** Defines the three forward moves between the four Stages of a Card ([Card Lifecycle](card-lifecycle.md#2-stages)). The moves are `DraftToBuild`, `BuildToReview` and `ReviewToDone`. The Stages are `Draft`, `Build`, `Review` and `Done`. Each Transition names the Stage it leaves and its list of Checks. No module defines a Stage: the StateKeeper walks the Transitions to find a Card's Stage. A Card has no separate conditions: what it waits on is the pass and fail list of its next Transition's Checks.
   - **Checks (`lifecycle/checks/`):** Each Check is one module in `core/lifecycle/checks/`. The module also names the Facts it reads, and its fix Command ([Card Lifecycle](card-lifecycle.md#4-fixes)). Only the StateKeeper calls a Check ([Boundary](boundary.md#the-rules) rule 13). One module per Check (such as `no_conflicts.ex`). Each Check exposes one pure function: it takes the Facts from the StateKeeper, and gives one of the results of [Card Lifecycle](card-lifecycle.md#3-transitions-and-checks). Each Check module follows the Check template (`lifecycle/check_template.ex`): its pure `check/1`, the Facts it reads (`facts/0`), its fix Command (`fix/0`), and whether it waits on outside work (`outside_work?/0`). The walk runs the Checks that only read Facts before the Checks that wait on outside work, and keeps the order inside each group.
     1. **A Check that only reads Facts:** Evaluates Facts that Sensors bring in (such as CI status). The StateKeeper reuses a saved result while its fingerprint stays the same ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)). Because `Clock` ticks are Facts, no Check polls.
     2. **A Check that waits on outside work:** Handles a check that needs outside work first, such as the code review or the merge. The `Check` module itself does not run the external work.
        - **While waiting for the result:** If the StateKeeper holds no Fact from that work yet, the `Check` does not pass. The CommandPicker selects the Command that runs the work. Conductor does not record a `Fail`.
        - **How the result returns:** `ObanUniqueJob` runs that Command once. The Command posts the result on the Card or its pull request. The `GitHost` Sensor reads that post as a Fact and sends it to the StateKeeper. The `Check` then evaluates that Fact.
        - **Reviews:** A review Check waits on outside work. It returns `Pass`, `Fail`, a `Score`, or both. Its module states which output it returns and states its `Threshold` when one applies. The prompts live in `priv/prompts/` ([section 9](#9-conductorprompts-libconductorpromptsex-files-in-privprompts)).
   - **The post of each Check:** After each walk of a Card with a pull request, the PostChecks Command posts the result of each Check that the walk ran on the newest commit, as one commit status `conductor/<Check>` ([Card Lifecycle](card-lifecycle.md#3-transitions-and-checks)).
2. **CommandPicker (`core/command_picker.ex`):** On each Event from the EventBus, picks the next Commands. Events are its only input. Its only output is Commands that the EventBus sends to `ObanUniqueJob` (`runtime/oban_unique_job.ex`), which drops a repeat ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)).
   - **Engineer feedback:** The CommandPicker is the only picker of Commands. On each Event, the CommandPicker picks one feedback Command (type a line, ask, or start the Transition). A Command types the line, `Clock` ticks measure the 5-minute wait, and the Engineer's reply returns as a Fact:
     1. **Immediate updates:** When a Check on the Engineer's next Transition changes result, Conductor types one line into the Engineer's session. Conductor sends only changed results and groups simultaneous lines into one message.
     2. **Read access:** The Engineer can send a query through the API at any time to read every Check on its next Transition.
     3. **All green:** When every Check passes and the Engineer finishes its turn, Conductor types: `"All checks of BuildToReview pass. If you are not done, say not yet. Otherwise I start the transition."` Conductor waits up to 5 minutes for the reply turn to end. If the Engineer replies `"not yet"`, Conductor keeps the Card in its Stage and records the reason. For any other reply or no reply, Conductor starts the Transition.
     4. **Not green:** When the Engineer finishes its turn with a Check still failing, the StateKeeper records a Delay.
     5. **No mid-turn prompts:** Conductor never sends a prompt during an active turn, so it never interrupts running work.
     6. **Inputs:** When the Card text of a Card in Build changes, or the Owner or the TechLead comments on the Card or its pull request, the CommandPicker picks NotifyEngineer once for that Input. NotifyEngineer types one short notice into the Engineer's session when the Engineer is between turns, by the `tell` of its AI Coding Tool.
3. **Facts (`core/facts/`):** One module per kind of [Fact](../ubiquitous-language.md#messages).
4. **Events (`core/events/`):** One module per kind of Event that the StateKeeper publishes ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)).
5. **Fingerprinter (`core/fingerprinter.ex`):** Computes a SHA-256 hash (`v1:<hex>`) from the inputs that a Check evaluates. It changes Windows line endings (`CRLF`) to `LF` and removes trailing spaces, writes the named Facts as a canonical JSON array, and hashes the bytes with SHA-256. Identical inputs always produce the same fingerprint. The StateKeeper decides when fingerprints are compared; `Conductor.Core` decides how one is made. It also computes the fingerprint of each fix Command from the name of the Command and its input params. Each fix Command declares these input params, so the key holds every input of the fix. A param of context, such as the Card text, never enters the key ([conductor#574](https://git.dendral.net/dendral/conductor/issues/574)).
6. **CodeReview (`core/code_review.ex`, `core/code_review/`):** Judges each code review of a pull request: the closed checklist, the citation check of each Fail row, the blocking set that can only shrink, the budget of fix tries, and the comment with its marker ([Validation and Review](validation-and-review.md#5-code-review)).
7. **Roadmap (`core/roadmap.ex`):** Calculates the roadmap graph of the open Cards from their dependencies: its layers, its cycles and its longest chain, and the text of `ROADMAP-GRAPH.md`:
   - The roadmap graph draws only the open Cards of the Feature parity milestone; a Card outside it that one of them waits on gets no node, and the list under the graph names it (kept by `test/features/conductor_302_test.exs`).
   - The roadmap graph lists each Card outside the milestone with each Card that waits on it (kept by `test/conductor/core/roadmap_test.exs`).

   It works on a plain map of edges, not `:digraph`, whose graph lives in ETS tables. Until the `/progress` page draws the graph, the file on the `roadmap-graph` branch stands in for it ([UI and Operations](ui-and-operations.md#2-displays-and-the-progress-page)).
8. **PunchList and Measures (`core/punch_list.ex`, `core/measures.ex`):** The [Punch list](../ubiquitous-language.md#stops) of the Stops, and the [Performance measures](../ubiquitous-language.md#performance-measures) of any period, and of each hour of today, as pure functions. `Conductor.Core.Stops.merge_budget/1` gives the merge budget from the newest merges that Gitea holds.
9. **Capacity (`core/capacity.ex`):** Compares each capacity signal with its budget, and gives the state of the signal. Its `Crossings` tell what each read changes on the TechLead's to-do list ([UI and Operations](ui-and-operations.md#6-capacity-budgets)). `CiCatalog` (`core/ci_catalog.ex`) calculates the run time, the queue wait and the budget of each CI job, and gives them to it as capacity signals ([UI and Operations](ui-and-operations.md#the-ci-budgets)). `CapacityCharts` (`core/capacity_charts.ex`) calculates the hours of the section Capacity ([UI and Operations](ui-and-operations.md#the-section-capacity)).
10. **`core/helpers/`:** Pure shared functions for Eastern time, Unix seconds, secret redaction and the scan for secrets and session paths, the split of a text into prose and code, Card URLs, shortcut IDs, Sensor names, and CI log tail searches.

---

### 6. `Conductor.Runtime` (`lib/conductor/runtime/`)

Processes that run `Conductor.Core` and manage system state:

1. **StateKeeper (`runtime/state_keeper/`):** Records every Fact, answers every query, and runs the Stage walk. Only the StateKeeper calls `Repo`, except Oban for its own jobs table (Boundary rule 11).
   - **The TimeBudgetSetter and the Performance measures (`runtime/state_keeper/performance_recorder.ex`):** The StateKeeper's helper gives the green time of each Card from its `PullRequest` Fact. It gives the merge budget from the merges of the today `MeasureInputs` Fact. Both are Gitea's times, not a copy ([conductor#537](https://git.dendral.net/dendral/conductor/issues/537)). Before the first today Fact after a restart, the merge budget is unknown. The helper also serves the Punch list. It computes today's Performance measures at each read, and saves those of each due day and week (the `measures` table). `StateKeeper.MeasureReads` puts their inputs together. From the saved days, the helper gives the Cards merged on each full day of the last month ([conductor#733](https://git.dendral.net/dendral/conductor/issues/733)). It also records each failed Deploy in the `failed_deploys` table, for the change failure rate ([conductor#671](https://git.dendral.net/dendral/conductor/issues/671)). The Measures Sensor (`inputs/sensors/measures.ex`) reads what only the outside world knows. From the Git host, it reads the pull requests that Gitea merged in each period, and master's statuses on each merge commit, with the result of each CI job. With today it also reads the merges of the last 7 days and the time of each green CI, for the merge budget. From the AI Session Adapter, it reads the prompts of the TechLead chat log. It keeps the prompts that `Conductor.Core.EngineerState.from/2` names as the Owner's ([conductor#581](https://git.dendral.net/dendral/conductor/issues/581)). It also reads the Card bodies and comments of the sessions from the Git host, and the TechLead's replies from the chat log. `Conductor.Core.ReplyScan.legibility/1` counts the sentences and the rule breaks of each one, and the Sensor sends only the counts ([conductor#596](https://git.dendral.net/dendral/conductor/issues/596)) (kept by `test/conductor/inputs/sensors/measures_test.exs`).
   - **The Progress page's view (`runtime/state_keeper/progress_view.ex`, `lane_parts.ex`, `roadmap_recorder.ex`):** The StateKeeper's helpers that give the lanes and the roadmap graph to the Progress page.
   - Each query of the API takes the scope of its caller first (kept by `credo/checks/scope_first.ex`).
2. **EventBus (`runtime/event_bus.ex`):** Delivers each Event from the StateKeeper to the CommandPicker. It also delivers each Event that a page shows to the Displays that subscribe. The `EpicMet`, `TechLeadMissing` and `EngineerEnded` Events go to the CommandPicker only. The StateKeeper publishes `EngineerEnded` again at each Poller pass, so no page reloads for it (kept by `test/features/conductor_202_test.exs`). Of the `DependenciesChanged` Events, only the first one since the start goes to the Displays, so the milestones show with no reload (kept by `test/features/conductor_745_test.exs` and `test/conductor/runtime/progress_view_test.exs`). It sends each Command that the CommandPicker picks to ObanUniqueJob.
3. **The storage (`runtime/storage/`, migrations in `priv/repo/migrations/`):** Holds SQLite, `Repo`, table schemas (Card records, Waits, Delays, read durations, model call logs, Command drafts), and state files. The module that owns each store declares its size limit and remover beside the store (see [Capacity](capacity.md)).
4. **Deploy (`runtime/deploy.ex`, `runtime/deploy/`):** Manages the `Blue` and `Green` copies, the lock, the smoke test, and the hand-over ([UI and Operations](ui-and-operations.md#4-blue-and-green-deploys-and-rollback)). Deploy reads the newest master commit itself. It is a boundary of its own, so Runtime itself calls no Adapter.
5. **ObanUniqueJob (`runtime/oban_unique_job.ex`):** Runs each Command once. It keeps each Command as an Oban job, unique by Card, Command and fingerprint, so it drops a repeat.
6. **Poller (`runtime/poller.ex`):** Runs one job again and again at an interval, and skips a tick while the last run still goes (the `Periodic` library). It can run a failed job again sooner than the interval. Every poll loop runs on it ([Signal Loop and State](loop-and-state.md#6-timers)). It also holds the shared wait. The Conductor uses it to read the Board: once when the Conductor starts, and then at an interval. Only the production copy of the Conductor reads the Board, so no other copy acts on a Card.
7. **LoginWatch (`runtime/login_watch.ex`):** Watches the Claude login file of Conductor's user through inotify. At each change of the file, it copies the login to each running Engineer, with no timer. It runs only where the Pollers run ([conductor#564](https://git.dendral.net/dendral/conductor/issues/564)) (kept by `test/conductor/runtime/login_watch_test.exs`).

---

### 7. `Conductor.Adapters` (`lib/conductor/adapters/`)

The only modules that communicate with external tools. Sensors read through Adapters, and Commands act through Adapters ([Boundary](boundary.md#the-rules) rules 4 and 5). Each Adapter owns its tool-specific files under `priv/adapters/<adapter>/`, and no other module reads them. Adapters never call each other, with one exception: the AISession Adapter reads the skills of dendral/guides through the GitHost Adapter.

1. **GitHost (`adapters/git_host/`):** Connects to the Git host. Each Git host is one module here; Gitea is the first. A merge names the commit that CI checked, so the Git host refuses the merge when the pull request has a newer commit (kept by `test/conductor/adapters/git_host/gitea_test.exs`). It posts the result of each Check as a commit status `conductor/<Check>`, and its CI result leaves those statuses out. Every Gitea link that Conductor writes names the public host of Gitea, `GITEA_PUBLIC_URL`, so the Owner opens it from any device ([conductor#505](https://git.dendral.net/dendral/conductor/issues/505)) (kept by `test/conductor/adapters/git_host/gitea_test.exs`). Conductor still calls Gitea at `GITEA_URL`. Each call names the public host in `Host` and `X-Forwarded-Proto`, so Gitea writes its own links with that host too. Its `MarkerSignature` signs each marker comment that becomes a Fact, and checks the signature when Conductor reads the comment back (kept by `test/conductor/inputs/sensors/git_host/marker_reader_test.exs`).
2. **AISession (`adapters/ai_session.ex`, `adapters/ai_session/`):** Starts, tells, restarts and lists the AI sessions, each an AI session of the AI Coding Tool ([ubiquitous language](../ubiquitous-language.md)). It starts the Engineer of a Card, gives it a Fresh Start (it clears the Engineer's session and gives it its first prompt again), and tells it that CI ended red on a commit. Each AI Coding Tool is one module here, and the config names the one in use. Each module builds its commands in its own code, so no shell script or command string lives outside the repo. The AI Session Adapter fills the first prompt and passes its text to the module of the tool, because the prompt belongs to no tool. The Commands name no tool, so a new tool needs only a new module. The TechLead is one more session of this Adapter: each tool starts, tells and restarts it as it does a Card's Engineer, so a tool in the config starts the TechLead too. Conductor starts the TechLead when no session of it runs, and restarts it from the hand-off that the TechLead names (conductor#291) (checked by review: the header option is built in `ClaudeCode` code).
   - **ClaudeCode (`ai_session/claude_code.ex`, files in `priv/adapters/claude_code/`):** Starts Claude Code in the Card's own clone, as the Card's own Linux user `card-<repo>-<n>` (conductor#107). Before each start, it makes that user with the root helper, and fills the user's home: the clone, the token, the Claude login, and Claude Code's settings with its one-time dialogs answered for the clone, so no Engineer waits on a dialog that nobody answers. At each change of the Claude login file of Conductor's user, `LoginWatch` copies the login to each running Engineer. For a Fresh Start, it types Escape, `/clear` and the first prompt into the Card's `tmux` session. For a red CI, it types only the prompt that names the red commit, so the Engineer keeps its session. Later Cards add its hook files, model CLI commands and login renewal. The TechLead runs as the Linux user of Conductor, in its own folder and the `tmux` session `tech-lead`, with Remote Control under that name. Its session gets the `conductor` MCP server, the API's `/api/mcp`, so the TechLead calls Conductor's Commands and queries as tools and its prompt names no route. Claude Code sends the TechLead token with its own header option, which the module builds in its code, so the model never sees the token (conductor#311). Each Engineer's session gets the same server, which sends the Engineer token of its Card, so an Engineer reads why its CI failed with the tool `ci_log` (conductor#341).
3. **Shell (`adapters/shell.ex`, scripts in `priv/adapters/shell/`):** Connects to the operating system (`tmux` panes, processes, local Git, and the Card user helper). Deploy is its first user. Callers do not know whether a function runs Elixir code or a shell script, so Engineers can rewrite scripts in Elixir without changing callers.
4. **Reviewer (`adapters/reviewer.ex`, `adapters/reviewer/`):** Runs the code review of a Card's pull request with an AI Coding Tool: one turn, no tools, and a time limit ([Validation and Review](validation-and-review.md#5-code-review)). It fills the reviewer prompt with the Card spec, the checklist and the diff, and the config names the module of the tool. **ClaudeCode (`reviewer/claude_code.ex`)** runs `claude` in print mode in an empty folder.
5. **Activepieces (`adapters/activepieces.ex`):** Sends one message to the Owner through an Activepieces flow: a webhook post of a subject and a text. The flow sends the email, and the Owner names the address in the flow, not in Conductor. The ReportDelay Command sends a message only for an act that only the Owner can do ([UI and Operations](ui-and-operations.md#each-email-names-one-act-of-the-owner)).
6. **MetricsStore (`adapters/metrics_store.ex`):** Reads the last 24 hours of a metric from VictoriaMetrics, the store of the machine metrics on this machine. It only reads.

---

### 8. `Conductor.Authorizer` (`lib/conductor/authorizer.ex`)

The Authorizer decides whether a scope may run an action. It holds the permissions as a LetMe policy. Any module may call it.

1. **The scope comes first.** Each Command and query takes the scope of the acting account as its first argument. It asks the Authorizer with that scope. The scope holds the account and its role. The CommandPicker acts with the system scope. The system scope has the role `system` and no account.
2. **Deny by default.** The Authorizer allows an action only when a rule of its policy allows it for the role. The Owner may run every action that the policy names.

---

### 9. `Conductor.Prompts` (`lib/conductor/prompts.ex`, files in `priv/prompts/`)

The Owner edits every prompt that Conductor sends in one folder, `priv/prompts/`.

1. **One file for each prompt.** The path of the file tells the reader who gets the prompt and when. For example, Conductor sends `engineer/first.md` to an Engineer when the Engineer starts a Card. When two Cards change two different prompts, the two Engineers edit two different files, so their pull requests do not conflict.
2. **Slots.** A prompt file is plain Markdown. It can contain slots, such as `{{card}}`. `Conductor.Prompts` replaces each slot with a value that the calling module gives. `Conductor.Prompts` knows a fixed list of slots, and refuses to fill a slot that is not on the list. A test fills each prompt file, and fails when a prompt file contains a slot that is not on the list.
3. **No prompt text in `lib/`.** A module gets a prompt from `Conductor.Prompts` by the name of the prompt. The module holds no prompt text of its own. A test fails, and names the module, when a module in `lib/` holds text from a prompt file, or sends its own sentence to `claude` or `tmux send-keys`.
4. **Prompts point to AGENTS.md.** A prompt tells the Engineer to read AGENTS.md for how to work and how to write. The prompt does not copy those rules.

Any module in Conductor may call `Conductor.Prompts`. `Conductor.Prompts` calls no other module in Conductor.

---

### 10. Where the Rest Lives

1. **`config/`:** Application configuration and runtime settings; the only path through which settings enter `lib/`. Only the start-up code reads or writes the OS env: the start command, which hands the env to the release; the application, which tells a release from mix; the token hand-off, which reads the token that the start command hands over; and the boot of a copy, which loads Conductor's own `.env`. Every other module reads its settings from `config/`. No identity (the Git host URL, its organization, its project, the Engineer repo base or the Owner) has a value in `config/config.exs`, `config/runtime.exs` or `lib/`: `.env` gives each one, and `config/test.exs` gives the tests their stand-ins. Two tests in `test/architecture/` fail the build on each break of these rules.
2. **`priv/`:** Shared data files, including the retired words (`priv/retired_words.txt`, which the word check reads) and database migrations. Adapter files live in `priv/adapters/`, and every prompt lives in `priv/prompts/`.
3. **`lib/mix/tasks/`:** CLI clients (`mix harness.call`) and Owner tools. All CLI tasks reach Conductor through the API (checked by review: no check reads what a Mix task calls).
4. **`credo/checks/`:** Build-time code-shape rules enforced by Credo.
5. **`test/architecture/`:** Fitness functions that check state leaks, marker posts, fingerprint lists, rule and term parity, timers, and public functions in `lib/` that only tests call.
6. **`test/` and `test/features/`:** Unit tests, and the Gherkin scenarios of each Card.
7. **`guides/`:** Source documentation files that build `/docs`.
