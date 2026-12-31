# Decision Log

This folder holds the decision log of Conductor. Each file records one decision.

To find, write or replace a record, read [dendral/guides `decision-log.md`](https://git.dendral.net/dendral/guides/src/branch/master/decision-log.md).
Search this folder before you make a design choice. The rules below replace parts of that guide for Conductor
([the decision](20261205142109-guides-state-the-rule-and-link-the-log-once.md)).

## When to Write a Record

Write a record only when the Owner decided, or when the choice rejected an alternative. Write it in the same pull
request as the change. An Engineer's build choice with no alternative weighed goes in the moduledoc of the module that
makes the choice, not in a record.

## How to Name and Write a Record

Name a new record by its UTC time and a slug, the way Ecto names a migration: `YYYYMMDDHHMMSS-<slug>.md`.
Take the time with `date -u +%Y%m%d%H%M%S`. Do not give a new record a number. This rule replaces the numbering rule
of the decision-log guide ([the decision](20261204143036-timestamp-decision-names.md)). The old numbered records keep
their names.

Write the four parts of
[the shared guide](https://git.dendral.net/dendral/guides/src/branch/master/decision-log.md#how-to-add-a-record):
Date, Context, Decision and Consequences. The Date line holds the day of the decision, in the form
`**Date:** Wed 2026-12-23`. The UTC time stays in the file name.

An old record stays as written. A record that replaces another record, or a part of it, names that record. A new
record that changes a rule becomes the current record of its topic below, and the old record moves to the earlier
records of that row. Add each new record to one row.

## The Current Record of Each Topic

Each row names the one record that holds the current rule of its topic. An earlier record holds the history: a newer
record replaced it, or replaced the part of it that the topic names. A guide states the current rule in its own text;
read a record for the why.

| Topic | Current record | Earlier records |
|---|---|---|
| How the log keeps records | [A guide links the log once](20261205142109-guides-state-the-rule-and-link-the-log-once.md) | [Timestamp names](20261204143036-timestamp-decision-names.md), [0001](0001-record-decisions.md) |
| The date of a record | [A Date line, as the shared guide asks](20261223165312-a-new-record-has-a-date-line.md) | [Timestamp names](20261204143036-timestamp-decision-names.md), its "Date:" rule |
| The universal guides | [0030](0030-shared-guides-repo.md) |  |
| AGENTS.md | [The locked-files rule is the one rule](20261204200451-agents-md-locked-files-only.md) |  |
| Scopes and the Authorizer policy | [0002](0002-scopes-and-authorizer.md) |  |
| The API and the Authenticator | [0029](0029-api-and-authenticator.md) |  |
| The key that signs the tokens | [The Endpoint's key](20261207164419-tokens-signed-with-the-endpoint-key.md) | [0029](0029-api-and-authenticator.md) |
| The first build of the loop | [0003](0003-walking-skeleton-loop.md) |  |
| Where Conductor keeps state | [Gitea, then the job queue](20261220230244-state-from-gitea-and-the-job-queue.md) | [0011](0011-facts-in-sqlite.md), [0003](0003-walking-skeleton-loop.md), [A Fact of the Card](20261205192255-run-a-check-again-is-a-fact.md) |
| The counts of the refusals | [One count for each day, hook, rule and Role](20261225200520-each-refusal-adds-one-to-a-daily-count.md) |  |
| The home of each table | [Each table names its home](20261221001814-each-table-names-its-home.md) |  |
| The Fingerprinter | [A fix is keyed by its Command's params](20261219075802-a-fix-is-keyed-by-its-command-params.md) | [0021](0021-fingerprinter.md), [0003](0003-walking-skeleton-loop.md) |
| One word for one test: Check | [Check and the Check template](20261205071115-check-and-check-template.md) |  |
| The results of a Check: Pass, Fail and Wait | [A Check that waits gives Wait](20261215214509-a-check-that-waits-gives-wait.md) | [Check and the Check template](20261205071115-check-and-check-template.md) |
| A dependency bump that fixes a red `master` check | [phoenix_live_view 1.2.17 in a feature pull request](20261215224356-phoenix-live-view-1-2-17-in-a-feature-pull-request.md) |  |
| The laws of the CommandPicker | [The merge gate has proofs](20261209231423-merge-gate-proofs-lean-and-streamdata.md) | [0023](0023-commandpicker-laws-with-lynx.md), [0024](0024-two-owner-approvals.md) |
| A change of the decision core comes with its law | [A core change comes with its law](20261215232249-a-core-change-comes-with-its-law.md) |  |
| The old-form moves at a Deploy | [0027](0027-cancel-old-form-moves-at-deploy.md) | [0023](0023-commandpicker-laws-with-lynx.md) |
| The Poller's library | [The Poller library](20261205051903-poller-library.md) |  |
| The component gallery | [Phoenix Storybook](20261205213842-component-gallery-phoenix-storybook.md) |  |
| The loops of the Sensors | [Each Sensor on its own Poller](20261205211930-each-sensor-on-its-own-poller.md) | [0026](0026-record-stops-before-checks.md) |
| The timer scan | [A test, not a Credo check](20261205165627-the-timer-scan-is-a-test.md) |  |
| A label is an input | [Labels by scoped name](20261205061452-labels-are-inputs-by-scoped-name.md) |  |
| Which Cards the GitHost Adapter reads | [0004](0004-gitea-adapter.md) |  |
| The Cards that the GitHost Sensor reads | [Only those that changed, and all of them once an hour](20261230213501-the-git-host-sensor-asks-gitea-which-cards-changed.md) |  |
| The kept ids of the Board | [The Gitea Adapter keeps them for 10 minutes](20261227051141-the-gitea-adapter-keeps-the-ids-of-the-board.md) |  |
| A Card's pull request | [The link from Gitea](20261204203810-pull-request-link-from-gitea.md) | [0004](0004-gitea-adapter.md) |
| The branch of a merged pull request | [Gitea deletes it by a repo setting](20261209174936-gitea-deletes-the-branch-at-merge.md) |  |
| The read of the Measures Sensor | [The merges are read in parallel, and a failed read runs again soon](20261223155245-the-measures-read-is-parallel-and-tries-again-soon.md) |  |
| The Board Sensor | [0031](0031-board-sensor-reads-cards-that-left.md) | [0024](0024-two-owner-approvals.md) |
| A bare number in the Owner's grant line | [It reads the Draft column](20261223143759-a-bare-number-reads-the-draft-column.md) |  |
| The roadmap graph | [On its own branch](20261204200926-roadmap-graph-on-its-own-branch.md) | [Through the Git host](20261204154954-roadmap-graph-through-the-git-host.md) |
| The Gitea twin of the tests | [0022](0022-gitea-twin.md) |  |
| The old test GitHost | [The Gitea twin only](20261219211001-one-gitea-stand-in.md) | [0022](0022-gitea-twin.md), item 9 |
| How the suite runs | [In partitions, one SQLite file each](20261209225301-tests-run-in-partitions.md) |  |
| What the browser tests of one job share | [Each shared result, made once](20261226165521-one-browser-job-makes-each-shared-result-once.md) |  |
| The time limit of the Gitea calls in the tests | [No suite-wide timeout](20261204161243-no-suite-wide-gitea-timeout.md) | [0022](0022-gitea-twin.md) |
| The Owner's two approvals | [The Owner approves an Irreversible merge by grant](20261221064136-the-owner-approves-an-irreversible-merge-by-grant.md) | [0024](0024-two-owner-approvals.md) |
| A Card that had the Irreversible label | [Once Irreversible, the Owner approves the merge](20261225201947-once-irreversible-the-owner-approves-the-merge.md) |  |
| The end of an approval, also over a restart | [A person's move ends it](20261223223246-a-persons-move-ends-the-approval.md) | [The Owner approves an Irreversible merge by grant](20261221064136-the-owner-approves-an-irreversible-merge-by-grant.md), point 1 |
| The marker comments that count | [Conductor signs its markers](20261225225500-conductor-signs-its-markers.md) |  |
| The locked files of each repo | [0037](0037-locked-files-per-repo.md) | [0024](0024-two-owner-approvals.md) |
| Everything that stops a Card is a bug | [0026](0026-record-stops-before-checks.md) |  |
| The Stop of a starting Engineer | [Each wait runs from a saved time](20261219174516-each-wait-runs-from-a-saved-time.md) | [A starting Engineer has no Stop](20261215224349-a-starting-engineer-has-no-stop.md) |
| When "No CI started" passes | [The newest end of a check](20261221200034-no-ci-started-runs-from-the-newest-end-of-a-check.md) | [Each wait runs from a saved time](20261219174516-each-wait-runs-from-a-saved-time.md), point 1 |
| A Command result | [A Command result is a Fact](20261216190838-a-command-result-is-a-fact.md) |  |
| An unread Fact | [A Card that no Sensor read since the start is unknown](20261221072057-a-card-unread-since-its-start-is-unknown.md) | [A Fact read before the newest write is unknown](20261219180806-a-fact-read-before-the-newest-write-is-unknown.md), [A Command result is a Fact](20261216190838-a-command-result-is-a-fact.md), item 5 |
| A Command tries to pass its failed Check | [Commands try to pass their Checks](20261205235729-commands-try-to-pass-their-checks.md) |  |
| A repeat of `put_in_draft` | [Each request runs](20261223144249-each-put-in-draft-runs.md) |  |
| The tries of a Command that fails | [3 tries, then a Delay](20261207185253-a-command-stops-after-3-tries.md) | [Commands try to pass their Checks](20261205235729-commands-try-to-pass-their-checks.md), item 3 |
| A branch update that Gitea refuses with a 5xx | [Oban tries the update again](20261220203754-oban-tries-a-failed-branch-update.md) |  |
| A merge with no second CI run, and the CI of master | [Only a shared code file needs the second run](20261227041233-a-merge-needs-a-second-ci-run-only-for-a-shared-code-file.md) |  |
| A merge refused while master moves | [The merge reads the pull request again](20261207182420-a-refused-merge-reads-the-pull-request-again.md) |  |
| A merge of a commit that is no longer the newest | [The merge stops](20261223185217-a-merge-of-an-old-commit-stops.md) |  |
| The Action log of each Card | [The Action log](20261206042638-action-log.md) |  |
| A Delay | [The Owner never ends a blocked Stop](20261222165012-the-owner-never-ends-a-blocked-stop.md) | [Each Stop names the one Actor who ends it](20261221093040-each-stop-names-the-one-actor-who-ends-it.md), [A Delay starts one alert](20261204204344-a-delay-starts-one-alert.md), [0026](0026-record-stops-before-checks.md) |
| A merged pull request | [Shipped only warns after the merge](20261218020136-shipped-only-warns.md) | [A merge ends the Card](20261204203015-a-merge-ends-the-card.md) |
| An Epic and its Epic test | [The milestone is the Epic](20261212224205-the-milestone-is-the-epic.md) | [A Card names its Epic on a line](20261205234854-a-card-names-its-epic-on-a-line.md) |
| Card validation before Build | [SpecValid runs rules only](20261205174337-spec-valid-runs-rules-only.md) |  |
| Card validation before Draft | [`put_in_draft` refuses a broken Card spec](20261227052300-put-in-draft-refuses-a-broken-card-spec.md) |  |
| The start of an Engineer | [0005](0005-engineer-start.md) |  |
| The state of an AI session: working, idle or asking | [The state comes from its hooks](20261207031820-engineer-state-from-hooks.md) |  |
| A session with no known state, and a late hook of an older session | [A tool call proves that a session works](20261225220024-a-tool-call-proves-that-a-session-works.md) | [The state comes from its hooks](20261207031820-engineer-state-from-hooks.md), a part of item 2 |
| A turn that ends on an API error | [A Stop of the TechLead](20261224130803-an-api-error-is-a-stop-of-the-tech-lead.md) |  |
| A draft pull request, or a shortcut tag that stays, of an idle Engineer | [It waits on the TechLead](20261227192401-a-draft-of-an-idle-engineer-waits-on-the-tech-lead.md) |  |
| A CI round, and what ends a wait on CI | [A `ci-running` Stop belongs to one push](20261224144746-a-ci-running-stop-belongs-to-one-push.md) |  |
| Remote Control of an Engineer | [0013](0013-engineer-remote-control.md) | [0005](0005-engineer-start.md) |
| When the CommandPicker starts an Engineer, and what CI is | [Engineers start from the Build queue](20261207234749-engineers-start-from-the-build-queue.md) | [0033](0033-engineer-from-the-build-stage.md), [0005](0005-engineer-start.md), [Tell the Engineer once](20261202000610-tell-engineer-on-red-ci.md) |
| A Card that someone closed in Build | [A closed Card leaves the Build queue](20261223222255-a-closed-card-leaves-the-build-queue.md) |  |
| A Card whose Engineer ended while its work goes on | [Conductor starts a dead Engineer again](20261221151449-conductor-starts-a-dead-engineer-again.md) | [Engineers start from the Build queue](20261207234749-engineers-start-from-the-build-queue.md), item 3 |
| Red CI | [Tell the Engineer once](20261202000610-tell-engineer-on-red-ci.md) |  |
| A red CI that waits on the Owner | [An Owner step is a generic log line](20261221214225-an-owner-step-is-a-generic-log-line.md) |  |
| When Conductor reads the logs of a red commit | [Each failed job on its own](20261223222539-each-failed-job-is-read-on-its-own.md) | [An Owner step is a generic log line](20261221214225-an-owner-step-is-a-generic-log-line.md), its log read |
| A merge waits for the Engineer's answer, and a Deploy puts its stopped jobs back | [The turn that read the comment](20261222165842-a-merge-waits-for-the-turn-that-read-the-comment.md) |  |
| An Input reaches the Engineer | [Once, between turns, by `tell`](20261205222218-inputs-reach-the-engineer.md) |  |
| A cancelled CI run | [0032](0032-cancelled-ci-run-is-no-result.md) |  |
| Claude Code's settings file and its dialogs | [0010](0010-engineer-folder-trust.md) |  |
| The trust of an Engineer's clone | [0014](0014-engineer-clone-trust.md) | [0010](0010-engineer-folder-trust.md) |
| The offer to teach auto mode | [0025](0025-decline-auto-mode-setup.md) |  |
| The Fresh Start | [0015](0015-fresh-start.md) |  |
| The code review | [A review runs once for each commit and Card text](20261223022453-a-review-runs-once-for-each-commit-and-card-text.md) | [A verdict stands for the Card text and the own change](20261221071638-a-verdict-stands-for-the-card-text-and-the-own-change.md), [A passed review carries to the same diff](20261219175435-a-passed-review-carries-to-the-same-diff.md), [Code review never loops](20261204205500-code-review-never-loops.md) |
| A guide rule that never blocks | [A rated rule never blocks](20261221030148-a-rated-rule-never-blocks.md) |  |
| When the code review runs | [After the first green CI, before the branch update](20261220223331-review-before-the-branch-update.md) | [Code review never loops](20261204205500-code-review-never-loops.md) |
| Run a Check again | [A review answers the request](20261215232004-a-review-answers-a-request-to-run-it-again.md) | [A Fact of the Card](20261205192255-run-a-check-again-is-a-fact.md), [0021](0021-fingerprinter.md) |
| The end of an Engineer | [A Card's user goes with its Card](20261216002508-a-card-user-goes-with-its-card.md) | [The Engineer ends with its work](20261204162842-engineer-ends-with-its-work.md) |
| The restart of one Engineer, and the swap of its model or its tool | [Restart one Engineer](20261205211830-restart-one-engineer.md) |  |
| A restart and the Engineer limit | [A restart keeps the Engineer limit](20261221195922-a-restart-keeps-the-engineer-limit.md) |  |
| The start and the restart of the TechLead | [The TechLead keeps one session](20261208143946-the-tech-lead-keeps-one-session.md) | [Conductor starts the TechLead](20261206060450-conductor-starts-the-tech-lead.md) |
| The TechLead's Commands and Queries as MCP tools | [The API serves MCP itself](20261207163204-the-api-serves-mcp-itself.md) |  |
| The TechLead's to-do list in its session, and its read | [Typed into its session](20261206070000-tech-lead-to-do-list-in-its-session.md) |  |
| The end of an Engineer session, its exit and its tokens | [The session wrapper](20261205174840-session-wrapper.md) |  |
| Prompts | [0008](0008-prompts-in-one-folder.md) |  |
| The tool policy | [0020](0020-tool-policy.md) |  |
| The build of the tool policy | [File rules follow git](20261206013328-file-rules-follow-git.md) | [0034](0034-tool-policy-build.md), [0020](0020-tool-policy.md) |
| The skills of each session | [Each session gets a copy of each skill](20261222045256-each-session-gets-a-copy-of-each-skill.md) |  |
| The shell shapes that the tool policy reads, and a command that hides its words | [A written grammar](20261209230237-the-tool-policy-reads-a-written-grammar.md) | [0034](0034-tool-policy-build.md) |
| A refusal by the AI Coding Tool's own guard | [A refusal holds only while the Engineer is stuck](20261217230830-a-refusal-holds-only-while-the-engineer-is-stuck.md) | [A guard refusal is a Wait](20261205191436-a-guard-refusal-is-a-wait.md) |
| The scan of each reply and tool output | [A hook scans each reply and tool output](20261206000126-scan-each-reply-and-tool-output.md) |  |
| Data that acts in a guide or a prompt | [The word check of CI finds it](20261227045315-ci-refuses-a-guide-in-which-data-acts.md) |  |
| Data that acts in a TechLead reply | [Conductor finds it with two word lists](20261227041834-conductor-finds-data-that-acts-with-two-word-lists.md) |  |
| The forms of the secret filter | [Escaped quotes](20261225182933-the-secret-filter-reads-escaped-quotes.md) | [The whole login header and the Elixir map](20261224142211-the-secret-filter-knows-the-whole-header-and-the-elixir-map.md), its item 4 |
| A long command of the TechLead | [In the background](20261205060630-long-command-in-the-background.md) |  |
| Shell scripts | [On the Owner's allowed list](20261205053910-shell-scripts-on-an-allowed-list.md) |  |
| The checks that keep the code simple | [0006](0006-code-simple-checks.md) |  |
| The limit of the copied code check | [0017](0017-copied-code-mass-20.md) | [0006](0006-code-simple-checks.md) |
| A module with too many jobs | [List modules by one pattern](20261205042011-list-modules-by-one-pattern.md) | [CommandModules](20261204204345-command-modules-lists-commands.md), [0024](0024-two-owner-approvals.md), [0006](0006-code-simple-checks.md) |
| Where the Command names and modules come from | [Found when Conductor compiles](20261205170116-commands-found-when-conductor-compiles.md) | [List modules by one pattern](20261205042011-list-modules-by-one-pattern.md), [CommandModules](20261204204345-command-modules-lists-commands.md) |
| Code that nothing calls | [0019](0019-unused-code-fails-the-build.md) | [0006](0006-code-simple-checks.md), [0016](0016-no-test-helpers-in-lib.md) |
| Test helpers | [0016](0016-no-test-helpers-in-lib.md) |  |
| The home of Conductor | [0012](0012-workstation-home-with-nix.md) | [0007](0007-temporary-tech-lead-copy-runs-the-poller.md) |
| The browser and the fonts of the visual test | [Visual baselines come from the Nix-pinned browser](20261210000937-visual-baselines-from-the-nix-pinned-browser.md) | [0012](0012-workstation-home-with-nix.md) |
| The two parts of the browser tests in CI | [The code splits them by measured time](20261226165708-ci-splits-the-browser-tests-by-measured-time.md) |  |
| Conductor's settings | [Conductor reads its own .env](20261205165805-conductor-reads-its-own-env.md) | [0009](0009-start-command.md) |
| The start command | [0009](0009-start-command.md) | [0007](0007-temporary-tech-lead-copy-runs-the-poller.md) |
| The start at boot, the command conductor, and the root step | [systemd runs Conductor and its root step](20261220194602-systemd-runs-conductor-and-its-root-step.md) | [A systemd user unit](20261205203757-start-at-boot-from-a-systemd-user-unit.md), [make boot-off and the lingering step](20261206065354-boot-start-off-and-the-root-step.md), [0009](0009-start-command.md) |
| The end of `conductor start` | [The command waits for the Lock](20261223222526-the-start-command-waits-for-the-lock.md) |  |
| The copy that the setup compares with the root copy | [The newest copy](20261225182525-the-setup-compares-with-the-newest-copy.md) |  |
| The unit conductor when the memory is full | [The unit keeps running](20261223025924-a-full-memory-stops-no-other-card.md) |  |
| The Podman of the Engineers | [The root step builds Podman from Conductor's flake](20261221081335-the-root-step-builds-podman-from-conductors-flake.md) |  |
| The machine metrics | [One VictoriaMetrics on the workstation](20261222045614-victoriametrics-on-the-workstation-keeps-the-machine-metrics.md) |  |
| The emails to the Owner | [Each email names one act of the Owner](20261226180015-each-email-names-one-act-of-the-owner.md) | [Conductor judges capacity by its own budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md), point 3 |
| The capacity budgets | [Conductor judges capacity by its own budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md) |  |
| The signal of the processors | [The busy share over 30 minutes](20261231033500-conductor-judges-processors-by-their-busy-share.md) | [Conductor judges capacity by its own budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md), point 4, and [the capacity charts judge by the capacity budgets](20261226011537-the-capacity-charts-judge-by-the-capacity-budgets.md), point 2 |
| The memory of a container | [A container is judged by its RSS](20261226173807-a-container-is-judged-by-its-rss.md) |  |
| The budget of a CI job | [Each job learns its budget, and warns at 90% of it](20261225235900-each-ci-job-learns-its-budget.md) |  |
| Which CI jobs run, and what Conductor requires of them | [Each CI job by its own name](20261226160641-conductor-reads-each-ci-job-by-its-own-name.md) |  |
| The charts of the section Capacity | [They take their colors from the capacity budgets](20261226011537-the-capacity-charts-judge-by-the-capacity-budgets.md) |  |
| The code of the start | [0018](0018-start-logic-in-a-mix-task.md) | [0009](0009-start-command.md), [0012](0012-workstation-home-with-nix.md) |
| The stop of Conductor | [The oldest copy first](20261223222855-the-stop-ends-the-oldest-copy-first.md) | [systemd runs Conductor and its root step](20261220194602-systemd-runs-conductor-and-its-root-step.md), its Decision 3 |
| Blue and Green copies, and the lock | [0028](0028-blue-green-deploy.md) | [0009](0009-start-command.md) |
| The release and its migrations | [A prod release](20261204221606-conductor-runs-as-a-prod-release.md) | [0038](0038-migrate-after-the-hand-over.md), [0028](0028-blue-green-deploy.md), [0018](0018-start-logic-in-a-mix-task.md), [0009](0009-start-command.md) |
| The server log of a copy | [Logger bounds the server log](20261205203756-logger-bounds-the-server-log.md) | [The server log rotates](20261204153048-server-log-rotates.md), [0028](0028-blue-green-deploy.md) |
| A newer commit during a Deploy | [Stops a Deploy between steps](20261205061924-a-newer-commit-stops-a-deploy-between-steps.md) |  |
| A failed Deploy | [Out of time runs again](20261226222708-a-deploy-that-ran-out-of-time-runs-again.md) | [One to-do item](20261205053641-a-failed-deploy-is-one-to-do-item.md) |
| The front door on port 4010, and the status command | [The front door follows the lock](20261207030405-the-front-door-follows-the-lock.md) | [0034](0034-tool-policy-build.md), [0028](0028-blue-green-deploy.md) |
| A new copy that crashes after the hand-over | [RollBack in the old copy](20261205201009-rollback-in-the-old-copy.md) | [0028](0028-blue-green-deploy.md) |
| The jobs of a Done Card | [Done Card jobs go](20261205042153-done-card-jobs-go.md) |  |
| The Performance measures and the merge history | [Each chart names one cause](20261222051214-each-chart-names-one-cause.md) | [The tray charts the last 24 hours](20261220152655-the-tray-charts-the-last-24-hours.md), [Today's measures on read](20261219180010-todays-measures-on-read.md), [Measures from recorded data](20261207190000-measures-from-recorded-data.md), [0026](0026-record-stops-before-checks.md) |
| The measure of legibility | [Conductor counts the breaks of two rules of the Stop hook](20261227182249-conductor-measures-legibility-with-two-rules-of-the-stop-hook.md) |  |
| The tile "Cards done per day" | [The saved measures, in the chart of the other tiles](20261224040245-the-cards-of-each-day-come-from-the-saved-measures.md) |  |
| The merge budget and the green time | [The merge budget reads Gitea](20261220044155-the-merge-budget-reads-gitea.md) | [Measures from recorded data](20261207190000-measures-from-recorded-data.md) |
| The speed checks: the work budget in CI and the page load time | [Count work in CI, time real loads](20261220063609-speed-checks-count-work-and-time-real-loads.md) |  |
| What the count of a page load holds | [One render of the ended page](20261223192151-a-page-load-count-holds-one-render.md) |  |
| The info pop-up of a Performance chart | [A native popover by its icon](20261221033559-the-info-pop-up-is-a-native-popover.md) |  |
| A finished milestone that is still open | [The page names each repo that holds it open](20261223144011-the-page-names-each-repo-that-holds-a-finished-milestone-open.md) |  |
| The milestone bar of the Progress page | [A calm bar, and a muted shipped bar](20261221192047-a-milestone-bar-is-calm-and-a-shipped-bar-is-muted.md) |  |
| The side menu at a page load | [The browser keeps it as the Owner left it](20261222180207-the-browser-keeps-the-side-menu.md) |  |
| The load of the Progress page, and when it draws a graph | [Read less, then draw the open graphs](20261222175240-the-page-draws-the-open-graphs-after-its-data.md) |  |
| The milestones before their first read | [The panels load](20261224130245-the-milestones-load-until-the-first-read.md) |  |
| The cache of the public site's assets | [An address for each content](20261223134356-the-public-site-links-its-assets-by-digest.md) |  |
| The landing page and the public site | [One shared template, changed before the launch](20261222234656-the-public-site-shows-the-landing-page-of-the-app.md) |  |
| The line color, the outline button and the hero shade | [A darker light line, and the border of the text](20261223155410-the-light-theme-draws-a-darker-line.md) |  |
| The intro of the landing page | [The title takes two lines at full size](20261223162155-the-intro-title-takes-two-lines.md) |  |
| The version of Conductor | [One number in mix.exs, and a test](20261223184757-the-version-stands-in-mix-exs.md) |  |
| A CI job with inputs that passed before | [The job skips its work](20261226160321-a-ci-job-skips-inputs-that-passed.md) |  |
