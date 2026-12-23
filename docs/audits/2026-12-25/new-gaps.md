# New gaps of the week

This file holds the read of the pull requests that merged from 2026-12-18 to 2026-12-23: 103 in conductor and 27 in Dendral-Platform. It follows the steps of the skill [User-Centered Audit](https://git.dendral.net/dendral/guides/src/branch/master/skills/user-centered-audit/SKILL.md). The [summary](summary.md) gives the decision. Each proof links to conductor `21572f59` or Dendral-Platform `55e2781a`.

**How sure is this list?** The auditor read the code and ran none of it, because CI needs the CPU. Three Subagents read the merges, and the auditor then read the cited lines of each gap again. N21 is the one gap whose cause the auditor did not trace again. A second pass on 2026-12-23 read [ten merges that the first pass left out](#the-ten-merges-of-the-second-pass). [What nobody read](#what-nobody-read) names the rest.

## Intent

The Owner wants to release v0.2.1 on Fri 2026-12-25 with no serious fault that we could have found.

## The gaps, by their cost to the user

A gap is **serious** when it loses work, shows a false state, or breaks the start of Conductor. N4 and N12 are serious for another reason: each one skips an approval. [Each serious gap gets a bug Card](#the-bug-cards) before the release.

| Gap | Actor | Stage | What the Actor meets | Class | Since |
| :--- | :--- | :--- | :--- | :--- | :--- |
| [N1](#n1) | Owner, TechLead | Daily use | One CI log that Gitea cannot give stops the read of the Board for every Card. | serious | [conductor#674](https://git.dendral.net/dendral/conductor/issues/674) |
| [N2](#n2) | New user, Owner | Start | `conductor start` says "Conductor does not work" after a good start. | serious | [conductor#622](https://git.dendral.net/dendral/conductor/issues/622) |
| [N3](#n3) | Owner | Stop, after a Deploy | `conductor stop` says that Conductor stopped, but the old copy works on. | serious | [conductor#622](https://git.dendral.net/dendral/conductor/issues/622) |
| [N4](#n4) | Owner | Daily use, after a restart | An old approval of an Irreversible merge counts again. | serious | [conductor#545](https://git.dendral.net/dendral/conductor/issues/545), [conductor#652](https://git.dendral.net/dendral/conductor/issues/652) |
| [N5](#n5) | TechLead | Daily use | A Card that someone closed in Build gets a new Engineer, and nothing stops it. | serious | [conductor#654](https://git.dendral.net/dendral/conductor/issues/654) |
| [N6](#n6) | Engineer, Owner | Daily use | An Owner step hides a real red test of the same commit. | serious | [conductor#674](https://git.dendral.net/dendral/conductor/issues/674) |
| [N7](#n7) | TechLead | Daily use | An Engineer whose turn ended on an API error shows "Working", with no Stop. | serious | before this week |
| [N8](#n8) | Owner | Daily use | The Performance tray counts one CI round as two or more. | serious | claims T10 and T11 |
| [N9](#n9) | Owner | Deploy | The Progress page says "No open milestone." before its first read. | serious, short | [conductor#603](https://git.dendral.net/dendral/conductor/issues/603) |
| [N10](#n10) | Owner | Recovery, platform | A restore that fails half way looks finished on the next run. | serious | [Dendral-Platform#908](https://git.dendral.net/dendral/Dendral-Platform/issues/908) |
| [N11](#n11) | Owner | Deploy, platform | `dendral infra apply` logs `verify=pass` for a service that does not work. | serious | [Dendral-Platform#907](https://git.dendral.net/dendral/Dendral-Platform/issues/907) |
| [N12](#n12) | Owner | Daily use, platform | The write review accepts a PASS from any author. | serious | before this week |
| [N13](#n13) | Owner | Recovery, platform | No file says where three passwords live off the laptop. | serious | claim P7 |
| [N14](#n14) | Owner | Recovery, platform | No drill has proved the rebuild of the services. | serious | claim P9 |
| [N15](#n15) | Owner | Daily use | A commit waits a median of 24 minutes for CI. | minor | claim I1 |
| [N16](#n16) | Owner | After a restart | The first read of all milestones can pass its 60-second limit. | minor today | [conductor#499](https://git.dendral.net/dendral/conductor/issues/499) |
| [N17](#n17) | Owner | Status | `conductor status` prints values from command lines that are not for a screen. | minor | [conductor#622](https://git.dendral.net/dendral/conductor/issues/622) |
| [N18](#n18) | Owner | Crash | Nothing starts Conductor again when its only copy crashes. | minor | before this week |
| [N19](#n19) | TechLead | Daily use | The Build queue can start one Engineer past the limit. | minor | before [conductor#654](https://git.dendral.net/dendral/conductor/issues/654) |
| [N20](#n20) | TechLead | Daily use | A Card marked WIP can hold the merge turn of its repo. | minor | [conductor#548](https://git.dendral.net/dendral/conductor/issues/548) |
| [N21](#n21) | Engineer | After a restart | An answered request to run a Check again can run once more. | minor | [conductor#545](https://git.dendral.net/dendral/conductor/issues/545) |
| [N22](#n22) | Owner | Recovery, platform | `restore-test` says OK for an old backup. | minor | [Dendral-Platform#908](https://git.dendral.net/dendral/Dendral-Platform/issues/908) |
| [N23](#n23) | Owner | Drill, platform | A drill server can stay and cost money, and nobody hears of it. | minor | [Dendral-Platform#679](https://git.dendral.net/dendral/Dendral-Platform/issues/679) |
| [N24](#n24) | Owner | Recovery, platform | The rebuild stops at step 4 when the server gets a new IPv4. | minor | [Dendral-Platform#832](https://git.dendral.net/dendral/Dendral-Platform/issues/832) |
| [N25](#n25) | New user | Before the setup | The landing page promises live code, but Conductor deploys only itself. | minor | [conductor#708](https://git.dendral.net/dendral/conductor/issues/708) |

[card conductor#728: Conductor drops a merge of a commit that is no longer the newest of its branch, instead of trying it again, raising a Conductor error and restarting CI](https://git.dendral.net/dendral/conductor/issues/728) holds one more known fault. Its Engineer works on it, so this list leaves it out.

## The bug Cards

The TechLead files these 12 bug Cards before the release: one for each serious gap, or for two gaps with one fix. The first five hold the release.

| Bug Card | Gaps | Repo | Holds v0.2.1 |
| :--- | :--- | :--- | :--- |
| Conductor reads the Board and every failed job when one CI log is missing or an Owner step came first | [N1](#n1), [N6](#n6) | conductor | yes |
| `conductor start` waits for the copy that works, and exits with an error when none comes | [N2](#n2) | conductor | yes |
| `conductor stop` ends both copies in the 5 minutes after a Deploy | [N3](#n3) | conductor | yes |
| A withdrawn approval of an Irreversible merge stays withdrawn after a restart | [N4](#n4) | conductor | yes |
| Conductor starts no Engineer for a closed Card | [N5](#n5) | conductor | yes |
| An Engineer whose turn ended on an API error shows a Stop | [N7](#n7) | conductor | no |
| The Performance tray counts each CI round once | [N8](#n8) | conductor | no |
| The Progress page says that it loads until its first read of the milestones | [N9](#n9) | conductor | no |
| A restore that failed half way runs again, and never says "data present" | [N10](#n10) | Dendral-Platform | no |
| `dendral infra apply` fails when the verify script of a service prints a failure | [N11](#n11) | Dendral-Platform | no |
| The write review accepts only a verdict that its own review wrote | [N12](#n12) | Dendral-Platform | no |
| The Owner writes where three passwords live, and runs the first drill | [N13](#n13), [N14](#n14) | Dendral-Platform | no |

- **Milestone:** the conductor Cards go into [v0.2.1 Refinements](https://git.dendral.net/dendral/conductor/milestone/27). A Gitea milestone belongs to one repo, so the TechLead makes one with the same name in Dendral-Platform.
- **Why seven Cards do not hold the release:** see [Options](#options). The Owner decides.

## Each gap

### N1

**One unreadable CI log stops the read of the Board.** Proof: [`lib/conductor/inputs/sensors/git_host/pull_request_reader.ex:103`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/inputs/sensors/git_host/pull_request_reader.ex#L103).

- When CI is red, the GitHost Sensor reads the log of each failed job. When Gitea answers with an error, the read crashes.
- The Board Sensor reads the Cards one after another, so the crash ends its whole pass. Each pass of 10 seconds then stops at the same Card.
- Later Cards get no read. After a restart no Engineer starts, because the Engineers Sensor waits for the first good Board read ([`lib/conductor/inputs/sensors/engineers.ex:32`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/inputs/sensors/engineers.ex#L32)).
- The Owner's list then names the Board Sensor as unreachable, but not the Card or the log.
- **Not known:** how often Gitea fails to give a log. The auditor saw no real case.

```gherkin
Scenario: Gitea cannot give the log of a failed job
  Given Card A has a red CI, and Gitea answers 404 for the log of its failed job
  When the Board Sensor reads the Board
  Then the StateKeeper gets the Facts of every other Card
  And Card A waits on its Engineer with the Cause ci-failed
```

### N2

**`conductor start` ends a good start with a false line.** Proof: [`scripts/conductor:71`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/scripts/conductor#L71).

- `conductor start` reads the Lock right after systemd starts the `tmux` session. The new copy still boots, so it holds no Lock yet.
- The command then prints "no copy holds the Lock: Conductor does not work." and exits with 0.
- A copy that crashes at boot gives the same line and the same exit code. So the user cannot tell the two apart.
- v0.2.1 is the public launch, and this command is step 5 of [the start guide](../../../guides/start.md).
- **Not known:** the time to the Lock. The auditor did not start Conductor.

```gherkin
Scenario: A new user starts Conductor
  Given no copy of Conductor runs
  When the user types "conductor start"
  Then the command waits until a copy holds the Lock, for at most 2 minutes
  And it prints the copy that works, or exits with an error and the last lines of the server log
```

### N3

**`conductor stop` does not stop Conductor in the 5 minutes after a Deploy.** Proof: [`scripts/conductor:89`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/scripts/conductor#L89).

- After a Deploy, the old copy watches the new copy for 5 minutes. It takes the Lock back when the Lock is free ([`lib/conductor/runtime/deploy/roll_back.ex:47`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/runtime/deploy/roll_back.ex#L47)).
- `conductor stop` ends only the copy that holds the Lock. The old copy sees a free Lock, takes it, and works on the old commit.
- The old copy also records the new, good commit as failed. So no Deploy tries that commit again, and the TechLead reads a false `deploy-failed`.

```gherkin
Scenario: The Owner stops Conductor right after a Deploy
  Given the new copy took the Lock 2 minutes ago, and the old copy watches it
  When the Owner types "conductor stop"
  Then no copy of Conductor runs
  And the file deploy-failed names no commit
```

### N4

**A withdrawn approval of an Irreversible merge can count again.** Proof: [`lib/conductor/core/approval.ex:112`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/approval.ex#L112).

- A move back to Draft withdraws the Owner's approval, as the decision record promises ([`docs/decisions/20261221064136-the-owner-approves-an-irreversible-merge-by-grant.md:25`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/docs/decisions/20261221064136-the-owner-approves-an-irreversible-merge-by-grant.md#L25)).
- Only the memory of the StateKeeper holds the withdrawal. After a restart, the Board Sensor reads no Card in Draft that has no Engineer and no open Stop.
- The next move into Build then finds the old marker on the Card. The marker still holds the grant of the merge, so Conductor can merge with no new grant.
- It needs four steps in this order: a grant, a move to Draft, a restart, and a move into Build. That is rare, but the merge cannot be undone.

```gherkin
Scenario: A restart keeps a withdrawn approval withdrawn
  Given the Owner granted the merge of the Irreversible Card A, and then moved it back to Draft
  And its Engineer ended, and Conductor restarted
  When the Owner moves Card A into Build again
  Then Card A waits for a new grant of its merge
```

### N5

**A Card that someone closed in Build gets a new Engineer.** Proof: [`lib/conductor/runtime/state_keeper/engineer_queue.ex:190`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/runtime/state_keeper/engineer_queue.ex#L190).

- Conductor stops the Engineer of a closed Card. The Card stays in the Build column, and its Stage stays Build.
- The Build queue does not ask whether the work is over. It sees a Card in Build with an ended Engineer, and starts a new one.
- Conductor picks the stop again. The job queue drops it, because its key is the same as before ([`lib/conductor/core/command_picker.ex:374`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/command_picker.ex#L374)).
- The new Engineer works on a closed Card and takes a place of the Engineer limit. No Stop names it.
- **Until the fix:** move the Card to Done before you close it.

```gherkin
Scenario: The TechLead closes a Card in Build
  Given the Engineer of Card A runs, and Card A is in Build
  When the TechLead closes the issue of Card A
  Then Conductor stops the Engineer
  And Conductor starts no new Engineer for Card A at any later pass
```

### N6

**An Owner step hides a real red test.** Proof: [`lib/conductor/inputs/sensors/git_host/pull_request_reader.ex:99`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/inputs/sensors/git_host/pull_request_reader.ex#L99).

- Conductor reads the failed jobs of a commit once, at the first red job. Other jobs of that commit still run ([`lib/conductor/adapters/git_host/gitea.ex:1271`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/adapters/git_host/gitea.ex#L1271)).
- When the first red job names an `OWNER STEP`, the Card waits on the Owner. A test that fails later in the same run never reaches the Engineer.
- The Owner does the step, and the Stop stays. A new commit or a restart ends it.

```gherkin
Scenario: A test fails after the job with the Owner step
  Given a job of the newest commit failed with an "OWNER STEP:" line
  When a test job of the same commit fails later
  Then Conductor tells the Engineer of the failed test
```

### N7

**A turn that ends on an API error leaves no Stop.** Proof: [`lib/conductor/core/engineer_state.ex:30`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/engineer_state.ex#L30).

- Claude Code ends a turn with `StopFailure` when its API fails, such as at a rate limit. Conductor acts only when the error is a lost login.
- For each other error, the Engineer stays "Working". A working Engineer has no Stop, so nobody hears of it. Each notice to the Engineer waits for the end of the turn, and that end never comes.
- **Not known:** what a real rate limit sends. The auditor saw no such hook.

```gherkin
Scenario: The turn of an Engineer ends on a rate limit
  Given the Engineer of Card A works
  When its turn ends with the error rate_limit
  Then the TechLead's to-do list names Card A and the error
```

### N8

**One CI round counts as two or more.** Proof: [`lib/conductor/core/measures.ex:290`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/measures.ex#L290).

- The Performance tray counts one `ci-running` Stop as one CI round.
- A Comment on the Card starts a turn of the Engineer. That turn ends the Stop ([`lib/conductor/core/stops.ex:778`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/stops.ex#L778)), and a second Stop starts after the turn. So the tray shows too many rounds, and each one too short.
- The time budget of a stuck CI starts again too, so its Delay comes late.
- These are the claims T10 and T11. The TechLead folded [card conductor#584](https://git.dendral.net/dendral/conductor/issues/584) into [card conductor#536](https://git.dendral.net/dendral/conductor/issues/536) and [card conductor#600](https://git.dendral.net/dendral/conductor/issues/600). [Card 536](https://git.dendral.net/dendral/conductor/issues/536) gives this part to [card 600](https://git.dendral.net/dendral/conductor/issues/600), and [card 600](https://git.dendral.net/dendral/conductor/issues/600) gives it back to [card 584](https://git.dendral.net/dendral/conductor/issues/584). So nobody did it.

```gherkin
Scenario: A Comment comes while CI runs
  Given Card A has an open ci-running Stop
  When the TechLead writes a Comment, and the Engineer answers it with no push
  Then Card A keeps one ci-running Stop from its first start
  And the Performance tray counts one CI round
```

### N9

**After each Deploy, the Progress page shows an empty project.** Proof: [`lib/conductor/runtime/state_keeper/roadmap_recorder.ex:32`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/runtime/state_keeper/roadmap_recorder.ex#L32).

- Before the first read of the milestones, the page shows "No open milestone." and "No shipped milestone." It must say that it loads.
- It lasts until the first good read, and longer when Gitea does not answer. [card conductor#685](https://git.dendral.net/dendral/conductor/issues/685) fixed the same fault for the Performance tray only.

```gherkin
Scenario: The Owner opens the Progress page right after a Deploy
  Given Conductor started, and it has not read the milestones yet
  When the Owner opens the Progress page
  Then the Milestones panel says that it loads
  And it does not say "No open milestone."
```

### N10

**A restore that fails half way looks finished.** Proof: [`scripts/restore-guard.sh:256`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/restore-guard.sh#L256).

- The guard empties a new volume, and unpacks the backup into it. When the disk fills, part of the files stay.
- The Owner applies again. The guard finds files, and says `skipped (data present)`. Step 6 of the runbook takes that line as the proof ([`terraform/README.md:205`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/README.md#L205)).
- The live server is safe: the guard writes only into empty data of a new service.
- [card Dendral-Platform#961](https://git.dendral.net/dendral/Dendral-Platform/issues/961) fixed it for Vaultwarden only.

```gherkin
Scenario: The disk fills while the guard restores a volume
  Given the restore of a new service stopped after a part of its files
  When the Owner applies the service again
  Then the guard restores the whole backup, or stops with an error
  And it does not say "skipped (data present)"
```

### N11

**A broken service gets `verify=pass`.** Proof: [`scripts/dendral-infra.sh:250`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/dendral-infra.sh#L250).

- The verify scripts of Gitea, Hermes, Postiz and Activepieces always end with exit code 0 ([`terraform/gitea/verify-gitea.sh:257`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/gitea/verify-gitea.sh#L257)). They print a cross for a failure, and `dendral infra` does not read it.
- The README says that a failed verify stops the run ([`terraform/README.md:37`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/README.md#L37)). For these four services it does not.
- On the live server, the check after an apply still finds a line that passed before and fails now. On a rebuild no such line exists.

```gherkin
Scenario: A service does not work after its apply
  Given the verify script of Gitea prints a line with a cross
  When the Owner runs "dendral infra apply gitea"
  Then the run logs verify=fail and ends with an error
```

### N12

**The write review accepts a PASS from any author.** Proof: [`scripts/card-lib.sh:124`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/card-lib.sh#L124).

- The PR rules job looks for the verdict in the comments of the pull request. It does not check who wrote the comment.
- The job also runs the scripts of the pull request itself, so a pull request can change its own judge ([`.gitea/workflows/pr-rules.yml:32`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/.gitea/workflows/pr-rules.yml#L32)).
- The auditor found no case of misuse. The Engineers and the TechLead write with one Gitea account, so a check of the author alone does not close it.

```gherkin
Scenario: A pull request comment claims a PASS
  Given a pull request that writes to production, with no write review
  When someone writes a comment with the text of a PASS verdict
  Then the PR rules job fails
```

### N13

**The way to three passwords is not written down.** Proof: [`terraform/vaultwarden/README.md:83`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/vaultwarden/README.md#L83).

- With the laptop and the server both lost, the Owner needs three passwords to open the vault's copy in Google Drive. The line that says where they live is still empty.
- The fix is one line that only the Owner can write.

### N14

**No drill has proved the rebuild.** Proof: [`terraform/README.md:87`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/README.md#L87).

- The runbook, `dendral drill` and the restore of each service exist, with tests on stand-ins.
- The first `dendral drill` that ends with `drill PASS` is the first real proof. Only the Owner can run it. Close N10 and N11 first.

### N15

**A commit waits a median of 24 minutes for CI.** Proof: [the run list](https://git.dendral.net/dendral/conductor/actions) of 2026-12-23, from 03:00 to 18:18 UTC.

- 28 commits of pull requests ended with no failed and no cancelled run. The slowest run of each took a median of 24 minutes and a 90th percentile of 35 minutes, with its wait for a free runner.
- The goal is 7 minutes for a round ([`lib/conductor/core/measures.ex:115`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/measures.ex#L115)). The fastest commits took 10 to 12 minutes.
- So the wait for a free runner costs the most. On 2026-12-18 a run took a median of 9 minutes, by another count.

### N16

**The first read of all milestones grows with each closed milestone.** Proof: [`lib/conductor/inputs/sensors/git_host/dependency_reader.ex:155`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/inputs/sensors/git_host/dependency_reader.ex#L155).

- After a restart, the Sensor makes one call to Gitea for each Card of each milestone, one after another. The read has a limit of 60 seconds. A read past the limit keeps nothing, so the next one starts from zero.
- Then N9 stays on the page, and the roadmap gets no update.
- **Not known:** the time of this read today. The server log after a Deploy shows it.

### N17

**`conductor status` prints values from command lines.** Proof: [`scripts/conductor:123`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/scripts/conductor#L123).

- The command lists each process of the unit with its whole command line. The auditor ran it from a Card user on 2026-12-23. The output held the Erlang cookie of the release and the first prompt of the TechLead.
- The cookie opens nothing today, because the release runs with no Erlang distribution ([`rel/env.sh.eex:6`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/rel/env.sh.eex#L6)).
- The hook script gives the token of a session to `curl` on the command line ([`priv/adapters/claude_code/api_hook.sh:40`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/priv/adapters/claude_code/api_hook.sh#L40)). The API also checks the Linux user of the caller, and that limits the harm.
- The fix is to print the state of the unit without its processes, and to give `curl` the header on its input.

### N18

**Nothing starts Conductor again after a crash of its only copy.** Proof: [`priv/systemd/conductor.service:27`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/priv/systemd/conductor.service#L27).

- systemd watches the start command, not the server. When the server ends by itself, the unit stays "active".
- Conductor itself sends every alert, so the Owner gets none. `conductor status` shows the free Lock to a person who looks.
- In the first 5 minutes after a Deploy, the old copy takes over.

### N19

**The Build queue can start one Engineer past the limit.** Proof: [`lib/conductor/runtime/state_keeper/engineer_queue.ex:220`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/runtime/state_keeper/engineer_queue.ex#L220).

- A start that still runs at one read of the Engineers counts as seen. When it ends before the next read, it counts neither as a start nor as a running Engineer for up to 10 seconds.

### N20

**A Card marked WIP can hold the merge turn of its repo.** Proof: [`lib/conductor/core/events/build_queue.ex:260`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/events/build_queue.ex#L260).

- After its branch update, a Card holds the turn until it merges or fails. The rule knows three Checks that wait on a person or on the Engineer. `NotDraft` is not one of them.
- The other Cards then show `merge-waiting`, which has no time budget.

### N21

**An answered request to run a Check again can run once more.** Proof: [`lib/conductor/runtime/state_keeper/card_table.ex:34`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/runtime/state_keeper/card_table.ex#L34).

- After a restart, the StateKeeper builds each request again from the stored jobs. A request that has its answer comes back too, so a later commit can get one more review.

### N22

**`restore-test` says OK for an old backup.** Proof: [`scripts/service-restore.sh:76`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/service-restore.sh#L76).

- The test takes the newest backup and does not check its age. A backup that stopped weeks ago still gives `restore OK`.

### N23

**A drill server can stay after the laptop goes off.** Proof: [`scripts/dendral-drill.sh:123`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/dendral-drill.sh#L123).

- The timer that deletes the server runs only on the Owner's machine. The script says that [card Dendral-Platform#960](https://git.dendral.net/dendral/Dendral-Platform/issues/960) moves it to a server. That Card is closed, and it did not move the timer.

### N24

**A new IPv4 stops the rebuild at step 4.** Proof: [`scripts/setup-session-user.sh:117`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/setup-session-user.sh#L117).

- The setup writes the address of the server into the ssh alias `dendral-git`. The runbook changes the address in the repo only, so the alias still names the lost server.
- **Not known:** the ssh settings of the Owner's own account.

### N25

**The landing page promises live code, and Conductor stops at the merge.** Proof: [`lib/conductor_web/controllers/page_html/home.html.heex:84`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor_web/controllers/page_html/home.html.heex#L84).

- The page says: "It takes each task all the way to live code." The hero, the start page and the README say "Come back to live code."
- Conductor deploys only its own commits ([`lib/conductor/runtime/deploy.ex:3`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/runtime/deploy.ex#L3)). For another repo, the user must bring the deploy.
- After a merge, the Check `Shipped` reads the smoke tests of the user. When one fails, Conductor writes a warning on the Card, and the Card stays done ([`guides/architecture/card-lifecycle.md:62`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/guides/architecture/card-lifecycle.md#L62)).
- The README also says that Conductor walks a Card "to a merged pull request" ([`README.md:22`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/README.md#L22)). That line is exact.
- **The Owner decides:** these are the Owner's own words. The smallest fix is a line in [`guides/start.md`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/guides/start.md) that says who deploys the user's app.

## The journeys of each Actor

The Owner and the TechLead work on the Owner's workstation. A new user works on their own Linux machine. An Engineer works in its session, as the Linux user of its Card.

| Stage | Owner | New user | TechLead | Engineer |
| :--- | :--- | :--- | :--- | :--- |
| 1. Setup | [`sudo scripts/setup-session-helper.sh on <conductor user>`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/scripts/setup-session-helper.sh), as the account with sudo. Works: [`test/features/conductor_622_test.exs:299`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/features/conductor_622_test.exs#L299). | The five steps of [start.md](../../../guides/start.md). Step 5 gives a false line: N2. | Nothing to type: Conductor starts the session ([`lib/conductor/core/events/tech_lead_missing.ex:1`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/events/tech_lead_missing.ex#L1)). | Nothing to type: Conductor makes the Linux user and the clone. |
| 2. Start, stop, status | `conductor start`, `conductor stop`, `conductor status`, from any account. Fails: N2, N3, N17. | The same: N2. | `conductor attach tech-lead` opens it. Works: [`test/features/conductor_676_test.exs:86`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/features/conductor_676_test.exs#L86). | Conductor starts and ends it. Fails: N5. |
| 3. Daily use | Moves a Card on the Board, or writes a grant line in the TechLead's chat. Fails: N4, N8. | As the Owner. | The tools `to_do`, `card`, `put_in_draft` and `restart_engineer`. Fails: N1, N7. | `make precommit`, `git push` and a pull request. Fails: N6, N15. |
| 4. Deploy | Nothing to type: Conductor deploys each commit of master. The page is empty for a short time: N9. | The same. | Reads `deploy-failed` on its list. Fails in one case: N3. | Its session goes on. Works: [`test/features/conductor_649_test.exs:84`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/features/conductor_649_test.exs#L84). |
| 5. Crash and reboot | Nothing to type at a reboot: systemd starts Conductor. After a crash, `conductor start`: N18. | The same. On WSL, Windows must start WSL first. | Conductor starts its session again with its hand-off. | Conductor starts it again. Works: [`test/features/conductor_654_test.exs:34`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/features/conductor_654_test.exs#L34). |
| 6. New model or tool | Asks the TechLead. | Sets `AI_TOOL_PROGRAM` in the settings of [start.md](../../../guides/start.md). | `restart_engineer` with a model. Works: [`test/features/conductor_212_test.exs:37`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/features/conductor_212_test.exs#L37). | Gets the new model at its restart. |
| 7. Removal | [`sudo scripts/setup-session-helper.sh off`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/scripts/setup-session-helper.sh). It keeps the stored metrics ([`scripts/setup-session-helper.sh:289`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/scripts/setup-session-helper.sh#L289)). | The same. | Ends with Conductor's user. | Conductor deletes its Linux user at the end of the Card. Works: [`test/laws/every_work_end_deletes_the_user_test.exs:9`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/laws/every_work_end_deletes_the_user_test.exs#L9). |

For the platform, only the Owner acts, on the laptop with the keys of the vault: `dendral infra apply` (N11), `dendral backup restore-test <service>` (N22), `dendral drill` (N14, N23) and the rebuild runbook [`terraform/README.md:74`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/README.md#L74) (N10, N13, N24).

## Guides

These guides govern the stages: [start.md](../../../guides/start.md) for 1 and 2, [card-lifecycle.md](../../../guides/architecture/card-lifecycle.md) for 3, [ui-and-operations.md](../../../guides/architecture/ui-and-operations.md) for 4 and 5, and [security-and-policy.md](../../../guides/architecture/security-and-policy.md) for the accounts. The code differs from a text in these places:

- [`guides/architecture/ui-and-operations.md:132`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/guides/architecture/ui-and-operations.md#L132) promises a test that does not exist (claim G16).
- [`guides/architecture/loop-and-state.md:121`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/guides/architecture/loop-and-state.md#L121) calls `CommandResults.done?/1` the one reader of a done result. That function is private, and more places read the result (claim T8).
- [`lib/conductor/core/lifecycle/checks/code_review_passed.ex:14`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/lifecycle/checks/code_review_passed.ex#L14) names the Owner. Since [card conductor#650](https://git.dendral.net/dendral/conductor/issues/650), the TechLead decides.
- [`config/config.exs:57`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/config/config.exs#L57) gives a reason that ended with [card conductor#581](https://git.dendral.net/dendral/conductor/issues/581).

## Dependencies

| Dependency | Its one owner | What the Actor sees when it is missing |
| :--- | :--- | :--- |
| Gitea | Dendral-Platform, [`terraform/gitea`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/gitea) | The Owner's list names each Sensor as unreachable. One missing log does more harm: N1. |
| The CI runner | Dendral-Platform, [`scripts/setup-ci-runner.sh`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/scripts/setup-ci-runner.sh) | The Card shows "waiting on CI", and becomes a Delay after 30 minutes. |
| Claude Code and its login | The Conductor user | The Card shows "Logged out". For another API error the Card shows nothing: N7. |
| Nix | The Owner, at the setup | The start names it and stops. |
| The email service of the Delays | Dendral-Platform, [`terraform/activepieces`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/activepieces) | The Command that sends the email fails, and the job queue tries it again. |

## Capacity

- **Each store of Conductor states its bound and its remover** ([`test/architecture/stores_declare_bounds_test.exs:61`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/architecture/stores_declare_bounds_test.exs#L61)). Three tables have no remover yet: `grants`, `grant_uses` and `session_ends`. After 1,000 Cards they hold under 20 MB, by their own bounds.
- **The job queue** holds about 900 jobs after 1,000 Cards. The Pruner removes a job after 30 days.
- **The machine metrics** keep 30 days. They have no limit in bytes.
- **Disk and memory:** on 2026-12-23 at 18:54 UTC, `df` showed 16% of the disk in use. `free` showed 33 of 39 GB of memory available. By `systemctl status`, the unit once used 38 GB.
- **CPU:** the CI runner is the narrow place: N15.
- **Tokens:** nobody measured the tokens of one Card in this audit.

## Monitoring

| Stage | How the Owner learns of a failure | How soon |
| :--- | :--- | :--- |
| Setup and start | The command and `journalctl -u conductor`. N2 gives a false line. | At once |
| Daily use | The to-do lists, and an email for a Delay that only the Owner ends. N7 and N8 are blind places. | 15 to 30 minutes |
| Deploy | `deploy-failed` on the TechLead's list. | At the next check, about 1 minute |
| Crash | Nothing: N18. | Unknown |
| Model change | The Card shows "Engineer did not start". | 5 minutes |
| Removal | The command prints each part that it removed. | At once |
| Platform backups | A person must run `restore-test`. It does not check the age: N22. | Unknown |

## Security and safety

1. **Which steps run as root?** The one-time setup, the root step before each start, and the helper that makes a Card's user. [Security and Policy](../../../guides/architecture/security-and-policy.md#3-engineer-isolation-and-tokens) gives the guard of each one.
2. **Where do the secrets live?** In two files of the Conductor user, and in one token file in the home of each Card's user. N17 shows two places where a value reaches a command line.
3. **Who may run each command?** The policy names it, and it denies by default ([`test/conductor/authorizer/policy_test.exs:47`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/conductor/authorizer/policy_test.exs#L47)). N4 and N12 are two ways around an approval.
4. **Does a step write production data?** In conductor, only the migration of a Deploy. In the platform, a restore writes, and only into empty data of a new service.
5. **Can each change be reversed?** A Deploy rolls back in its first 5 minutes. The rows of the dropped tables cannot come back. An Irreversible merge needs the Owner's grant: see N4.

## Options

| Field | A. Fix six gaps, then release (the pick) | B. Release now | C. Fix every serious gap first |
| :--- | :--- | :--- | :--- |
| Work before the release | N1 to N6, in five Cards: N1 and N6 share one file. The TechLead also files the other seven bug Cards | None | N1 to N14, in 12 Cards |
| What the Owner types | Moves five Cards into Build, then releases | Releases | Moves 12 Cards, writes N13, and runs a drill |
| Who runs as whom | One Engineer for each Card, as its own Linux user | Nobody | The same as A, and the Owner on the laptop |
| Reuse | Question 3, yes: each fix changes a function that exists | Question 1 | Question 3, yes |
| Lines of change | An estimate: under 50 for each Card, and its test | 0 | Not estimated |
| Capacity bound | No new store and no new loop | None | None known |
| Monitoring | The scenario of each gap runs in CI | The TechLead finds each fault by hand | The same as A |
| Risk | One fix comes late, and the release moves by a day | A new user meets N2 first | The release misses 2026-12-25 |

**The pick is A.** The Owner wants no serious fault in the release. N1 to N6 stop work, start the wrong work, skip an approval or mislead at the first command. N7, N8 and N9 come next: they mislead, and lose no finished work. N10 to N14 are in the platform, and the release of Conductor does not change them.

## The ten merges of the second pass

The auditor read the code of each merge. The auditor did not open the baseline pictures.

| Pull request | What it changes | What the auditor found |
| :--- | :--- | :--- |
| [conductor#706](https://git.dendral.net/dendral/conductor/pulls/706), [card 656](https://git.dendral.net/dendral/conductor/issues/656) | The landing page makes one promise in three parts | No gap. "Its login expired", then "Conductor starts it again", is true for one restart ([`lib/conductor/core/stops/known.ex:207`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/stops/known.ex#L207)). |
| [conductor#711](https://git.dendral.net/dendral/conductor/pulls/711), [card 708](https://git.dendral.net/dendral/conductor/issues/708) | The landing page uses the Owner's words | [N25](#n25) |
| [conductor#723](https://git.dendral.net/dendral/conductor/pulls/723), [card 716](https://git.dendral.net/dendral/conductor/issues/716) | The title of the intro spans the page | No gap. Only the layout changes. |
| [conductor#725](https://git.dendral.net/dendral/conductor/pulls/725), [card 721](https://git.dendral.net/dendral/conductor/issues/721) | The light theme draws darker lines | No gap. A test keeps the contrast ([`test/conductor_web/components/line_contrast_test.exs`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/conductor_web/components/line_contrast_test.exs)). |
| [conductor#666](https://git.dendral.net/dendral/conductor/pulls/666), [card 662](https://git.dendral.net/dendral/conductor/issues/662) | Each milestone bar takes the full width | No gap. The count beside the bar still gives the number as text. |
| [conductor#678](https://git.dendral.net/dendral/conductor/pulls/678), [card 667](https://git.dendral.net/dendral/conductor/issues/667) | A shipped milestone gets a muted bar | No gap. A test keeps the contrast ([`test/conductor_web/components/milestone_bar_contrast_test.exs`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/test/conductor_web/components/milestone_bar_contrast_test.exs)). |
| [conductor#700](https://git.dendral.net/dendral/conductor/pulls/700), [card 698](https://git.dendral.net/dendral/conductor/issues/698) | The browser keeps the side menu open or closed | No gap. When the browser refuses the storage, the menu loads open ([`assets/js/side_menu.js:14`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/assets/js/side_menu.js#L14)). |
| [Dendral-Platform#930](https://git.dendral.net/dendral/Dendral-Platform/pulls/930) | An ssh warning no longer changes a verify result | No new gap. The FAIL line is now true, but the script still ends with exit code 0: [N11](#n11). |
| [Dendral-Platform#940](https://git.dendral.net/dendral/Dendral-Platform/pulls/940) | The plan of Postiz stops when Coolify holds two storage records of one name | No gap. The stop names both records, and the Owner deletes the old one ([`terraform/postiz/storages/outputs.tf:6`](https://git.dendral.net/dendral/Dendral-Platform/src/commit/55e2781a56dda5b88b7f66bb3d415ccf83ddf3c8/terraform/postiz/storages/outputs.tf#L6)). |
| [Dendral-Platform#963](https://git.dendral.net/dendral/Dendral-Platform/pulls/963) | Each file says "private subdomain" | No gap. No old name is left, except in the feature file of its own Card. |

The auditor also read [`.gitea/workflows/pr-qa.yml`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/.gitea/workflows/pr-qa.yml), [`lib/conductor/core/roadmap.ex`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/roadmap.ex) and [`lib/conductor/core/epic.ex`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/lib/conductor/core/epic.ex) in full, and found no gap.

## What nobody read

- **Most merges got no line-by-line read of the whole diff.** The readers took the changed files as they are now, and traced the journeys.
- **A short look only:** fourteen pull requests of Dendral-Platform.
- **Not read:** the sample pages in [`storybook/`](https://git.dendral.net/dendral/conductor/src/commit/21572f59684dcfa6ef12d9f89baad10ccf339dd4/storybook) and the baseline pictures. No user of Conductor sees them.
- **Not run:** a start of Conductor, its tests, `dendral` and OpenTofu.
