Read these four files first, in every session:

1. [`.claude/skills/writing-style-guide/SKILL.md`](.claude/skills/writing-style-guide/SKILL.md): how the Owner expects every agent to write, in chat, Cards and documentation.
2. [`.claude/skills/card-writing-guide/SKILL.md`](.claude/skills/card-writing-guide/SKILL.md): how to write a Card body.
3. [`docs/decisions/README.md`](docs/decisions/README.md): the decision log. Search it before a design choice; add a record after one.
4. [`guides/architecture/changing-code.md`](guides/architecture/changing-code.md): how to change code (expand and contract). Read it before a change that crosses a deploy or an outside caller.

## Where each thing lives

Conductor keeps its work in four places. Each place answers one question.
Read a place before you answer its question. Write the answer in that place only.

1. [ROADMAP.md](ROADMAP.md) tells you which Card comes next.
   - The TechLead reads it to pick the next Card.
   - The TechLead adds or moves a step when a decision changes the order.
   - The Engineer deletes the step of its Card in the Card's pull request.
2. [The Cards](http://127.0.0.1:3000/dendral/conductor/issues) tell you what one step builds, and if it is done.
   - The TechLead writes a Card for each step.
   - The Engineer reads its Card before it builds, and records its work on the Card.
   - The Owner moves the Card on the Board.
3. [The guides](guides/architecture/) tell you what Conductor becomes, the Target design.
   - The TechLead and the Engineer read the guides before they design a step.
   - The TechLead changes a guide when a decision changes the Target design.
4. [The decision log](docs/decisions/) tells you why we chose a design.
   - The TechLead and the Engineer search the decision log before they make a design choice.
   - The TechLead or the Engineer adds a decision record after a design choice.

# conductor

Rules for every session in this repo. The platform rules (Terraform, Coolify,
secrets, card workflow) live in `dendral/Dendral-Platform`: `AGENTS.md` there and
`~/.claude/CLAUDE.md`. Read them; this file does not repeat them.

Before you build, read [engineering-guidelines.md](engineering-guidelines.md): how we work, the test levels,
domain-driven design, and the known problems with their standard fixes. Every app holds the same copy as
`dendral/app-template`; never edit it here. A change goes to the app template, then to every app.

[ARCHITECTURE.md](ARCHITECTURE.md) holds the app's table of terms, and links the messaging rules of the harness.

## Cards

- One card = one session = one PR. Work in the card's worktree on branch
  `<type>/<card#>-<slug>`. Never commit to `master`.
- The PR body's first line is `Closes dendral/conductor#<card>`.
- Open the PR only when the work is done and checks pass locally (`make precommit`).
  CI and the preview run on open or reopen, not on every push. To re-run, use
  `make rerun-pr REPO=conductor PR=<n>` from `dendral-platform`.
- A green, revertible PR merges without waiting. An irreversible change waits for Franco.
- Production data is read-only to every script and session. Only the running app writes there.

## Start

- `make start` starts or restarts Conductor in the `tmux` session `conductor`, with the Poller on
  ([ADR 0009](docs/decisions/0009-start-command.md)). It stops no Engineer session and not the harness.
- Run it only on the workstation, the machine that runs the Poller
  ([ADR 0012](docs/decisions/0012-workstation-home-with-nix.md)). Run `tmux ls` first: a second machine with the
  Poller on starts a second Engineer on each Card.
- `make start` needs Nix. It builds and runs Conductor in the devShell of `flake.nix`, so `flake.lock` picks Elixir,
  Erlang and tmux. With no `nix` on `PATH`, it warns once and uses the `mix` and `tmux` of `PATH`.
- Change the start of Conductor in `Conductor.Start` (Elixir), not in `scripts/start.sh`, which keeps only the
  bootstrap ([ADR 0018](docs/decisions/0018-start-logic-in-a-mix-task.md)).

## Secrets

- Never print, log or commit a secret. Read it from the environment.
- Settings and secrets for the running app are Terraform resources in
  `dendral-platform/terraform/conductor/`, never set by hand in Coolify.
  An infra change is a dependency card in `dendral/Dendral-Platform`.
- List every production setting name in `config/prod-env.names`, one per line, names only.
  Mark a name `# compose` when the compose file reads it, not the app, and `# coolify` when
  Coolify or the image sets it, not Terraform. `test/prod_settings_test.exs` loads
  `config/runtime.exs` for `:prod` with a placeholder for each listed name and fails, with
  the name, on a setting the list lacks or a listed name no file in `config/` or `lib/` reads.
  `dendral-platform/scripts/check-prod-env-names.sh` compares the list with Terraform.

## Testing

Run `make test` for the suite.

Each Definition of Done line of a card may end `Test: <level>` (several levels
comma-separated). The card review fails the PR when the diff has no test of each
level named. Pick the level from the kind of change (the testing pyramid: many unit
tests, few end-to-end tests):

| Change | Test level | What the test proves |
|---|---|---|
| A card's scenarios | scenario | Each scenario of the card, Given to Then, runs as an ExUnit test in `mix test`. |
| Pure logic: a function, a parser, a rule | unit | The code gives the right answer for each input, with no network, database or browser. |
| A network call to a service the app does not own | contract | The app reads a recorded real answer of that service correctly; CI replays it with no network. |
| A page or a component | integration | The page renders and acts right with its real database, inside the test suite. |
| A deploy, start or config change | smoke | The PR preview starts and answers its main URL. |
| A real user flow | end-to-end | A browser does the user's steps on the PR preview and gets the result. |

Tools in Elixir, one per level:
- scenario: Cabbage (`test/features/`), as below.
- unit: ExUnit (`test/`, `async: true`).
- contract: ExUnit with `req_cassette`, as below.
- integration: `Phoenix.LiveViewTest` (or `Phoenix.ConnTest`) on the test database
  (`scripts/app-test-db.sh run mix test` in `dendral-platform`).
- end-to-end: Playwright against the PR preview, as in `dendral/dendral-dashboard` `e2e/`.

Scenarios: copy the card's scenarios as written into `test/features/<repo>-<card>.feature`, then write
their steps in `test/features/<repo>_<card>_test.exs` with
`use Cabbage.Feature, async: true, file: "<repo>-<card>.feature"`. Each step runs the real code; each Then
asserts. A missing step fails at compile. See each scenario fail before you write the code.
- End a step pattern with `\z`, never a dollar sign: Gitea's fill of a new app changes every dollar sign in
  the files `.gitea/template` lists, and it lists `test/**`.
- `test/features/every_feature_runs_test.exs` fails, and names the file, when a feature file has no Cabbage
  module that runs each of its scenarios (`test/support/features.ex`).
- The template's own example is `app-template-11.feature`, named for the template card on purpose. A new
  app deletes it and `app_template_11_test.exs` when its first card adds its own feature file.

Record and replay: `req_cassette` (already in `mix.exs`, `only: :test`; it plugs into Req, so
tests stay `async: true`). Do not use ExVCR: it mocks through `meck`, which is global.
- Cassettes: `test/cassettes/`.
- Wrap the call in `ReqCassette.with_cassette/3` with `cassette_dir: "test/cassettes"`,
  `filter_request_headers: ["authorization", "x-api-key", "cookie"]`,
  `filter_response_headers: ["set-cookie"]`, and
  `filter_sensitive_data: [{~r/token=[\w-]+/, "token=<REDACTED>"}]`.
- Example: `test/support/gitea_cassette.ex`, which `test/conductor/adapters/git_host/gitea_test.exs` uses. The test
  stubs the cassette plug with `Req.Test`, so the test stays `async: true`.

Gitea twin: every other test that calls the Gitea Adapter reaches the Gitea twin over HTTP, with no setup
(`test/support/gitea_twin.ex`, [ADR 0022](docs/decisions/0022-gitea-twin.md)). Each test makes its own test
repository with `GiteaTwin.new_repo/0`. A new Gitea call of the Adapter adds its cassette and its twin route in the
same pull request; scenario 3 of `test/features/conductor-63.feature` fails when the twin answers differently.

Code that reads an outside API or service (Gitea, Coolify, Stripe, any HTTP response
we parse) is tested against a recorded real response, never sample data written from
docs. That is the contract level: use the record-and-replay library named above.

Procedure:
1. Record once from the live service with a read-only call.
2. Check the filters removed `Authorization` headers, tokens and personal data.
3. Commit the cassette.
4. CI replays it with no network.

If no live recording is possible before the PR, say so in the PR and keep the card
open until a real cassette passes. A review request for a PR that calls an outside
service names the cassette its test replays.

The end-to-end CI job and screenshot checks come from `dendral/Dendral-Platform#124`
and `dendral/dendral-dashboard#105` (`.gitea/workflows/screenshots.yml` and `e2e/`).

## Previews

A PR preview never touches production data or fires real side effects
(`dendral-platform/AGENTS.md`, hard rule 13).
- A preview has its own database. Production's `DATABASE_URL` never reaches it.
- Background jobs, cron, outbound email and webhooks run only when production sets
  an explicit `*_ENABLED=true`. In previews the value is `false` and outbound
  secrets are empty.
- A job that cannot do its work fails and retries. A skipped send is an error,
  never "completed".
- The app ships a seed script (`scripts/seed.sh`) so CI and end-to-end checks pass
  on an empty or scrubbed database.

## Design

For any web UI, style as PHOENIX.md says: Tailwind classes on each element, or a Phoenix function component that
holds them. Never `@apply`. The old `@apply` presets in `assets/css/presets.css` move into function components
when a card next touches them, and the file goes when it is empty.

Rules:
- One function component per repeated part (a stat row, a label, a value, a meter), so a page never repeats classes.
- Only the Tailwind scale; no arbitrary pixel values.
- Visual hierarchy: group, label, main number, detail. The gap between groups is
  larger than the gap inside a group. Nothing touches.

## Shortcuts

Tag a deliberate corner cut inline: `shortcut: <the ceiling>, <the upgrade path>`.

## Phoenix guidelines

This is a Phoenix app. Every session loads the guidelines below at start and follows them: the Elixir, Phoenix,
Ecto and LiveView guidelines that `mix phx.new` (Phoenix 1.8.16) writes, kept as written in PHOENIX.md. Never edit
PHOENIX.md.

@PHOENIX.md
