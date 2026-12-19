# Claims of the audits of Fri 2026-12-18

This file holds the index of every claim of the audits that the TechLead ran for the Owner on Fri 2026-12-18 (UTC), and the root causes found in the night to Sat 2026-12-19. Each claim names its Card and the Card's state on Sat 2026-12-19 07:10 UTC. Each claim lives in one place: its Scenario in the feature file of its group, tagged with its claim ID and its Cards. On Fri 2026-12-25 the TechLead re-runs the same lenses (section "Audit prompts") and checks each claim:

- the claim's Scenario passes in its Card's feature test, and the Card is closed: fixed;
- the Card is closed, and the claim's Scenario fails or no test runs it: the Card missed it;
- the Scenario has no Card tag: a gap;
- a `# Code/technical:` claim: its suggested architecture test passes: fixed.

The code evidence is from conductor master `bcfea85b` (the live deploy on 2026-12-18), unless a row says otherwise. Paths are relative to the repo that the row names (conductor, unless the row says guides or Dendral-Platform). Line numbers are as the audit reported them. Master has moved since then.

## How the claims are grouped

**Axis: the part of the system that must change to end the claim.** Each claim sits in exactly one group. When a claim touches two parts, it goes to the part whose code or text the fix changes.

| Group | Part that changes | Ends with |
| :--- | :--- | :--- |
| S | StateKeeper's own records: saved tables and memory copies of Gitea data | a read of Gitea or the job queue |
| T | Stops and the to-do list: Stop Rules, StopView, StopRecorder timers | one Stop rule per wait |
| C | CommandPicker, Commands, fingerprints, the job queue | one path per job |
| E | Sensors, Engineers and sessions | one rule per input |
| I | CI workflows and the CI runner | CI files or runner settings |
| D | Displays and measures: pages, Progress, Performance measures | read through the API |
| X | Dead code and data | deletion |
| G | Guides and code review | true guide text and review marks |
| P | Dendral-Platform infrastructure (Terragrunt and the rebuild) | Dendral-Platform Cards, milestone 10 |

The TechLead added claims T19-T21, E12 and G25 on Sat 2026-12-19 from audit O. They take the next free IDs, because [coverage.md](coverage.md) already uses T17, T18, E9-E11 and G19-G24.

The last section, "Decided or not needed", holds every claim that the Owner or the TechLead settled with no Card. Those claims are not in groups S to P.

**Card states:** Done = closed. Build = open with the Building label. Build queue = open, granted, and waiting for an Engineer slot. Draft = open and not granted.

## The audits

| Code | Audit | Time (UTC) | Output |
| :--- | :--- | :--- | :--- |
| SP | Stop-pattern audit: 3 patterns in the history of the `stops` table | 2026-12-18 01:54-01:57 | hand-off lines; card conductor#516 |
| SM | State-move audit: 686 moves of 76 kinds, 4 agents (ci-running; no-reason/error/engineer-waiting; owner-decision/guard/blocked/spec; ci-failed/merge/session/open) | 12:42-12:51 | page "Conductor State-Move Audit" |
| GS | Guide-section audit: 161 sections sorted, 3 agents | 13:08-13:11 | sections-conductor-a/b, sections-shared |
| AC | Accretion audit: core, runtime, inputs, 3 agents | 13:11-13:15 | page "Conductor Accretion Audit", FINDINGS (F2-F14) |
| RU | Reuse check for 3 planned Cards (A, B, C) | 13:11-13:14 | hand-off line 13:14Z |
| RS | Restart check: what an empty start breaks (R1-R5) | 14:05-14:09 | RESTART |
| TG | Terragrunt module audit | 13:11-13:15 | hand-off line 13:15Z |
| RB | Rebuild-from-backups audit | 14:20-14:22 | hand-off line 14:22Z |
| CI | CI and merge measurements | 15:00-16:15 | hand-off lines 15:00Z-16:15Z |
| N | Night root causes: logged-out Engineer, missed owner-decision Stops, to-do reads, measures, silent stall of conductor#557 | 2026-12-18 17:50 EST to 2026-12-19 01:30 EST | hand-off 2026-12-18-1205 |
| O | Overnight claims: false Stops at the merge, the Read-back edit, a restart's budgets, the Stop hook | 2026-12-19 02:00-08:30 EST | hand-off 2026-12-19-0830 |

## The claims, by group

Each group is one feature file. A Scenario states the right behavior, so it fails while the claim is true. A claim that names only the shape of the code sits in the `# Code/technical:` block at the end of its file, with a suggested architecture test. The fresh-scan claims of [coverage.md](coverage.md) (S18-S23, T17, T18, C9-C13, E9-E11, D7, G19-G24) are in the files too.

| Group | Part that changes | Feature file |
| :--- | :--- | :--- |
| S | StateKeeper's own records | [features/S.feature](features/S.feature) |
| T | Stops and the to-do list | [features/T.feature](features/T.feature) |
| C | CommandPicker, Commands and the job queue | [features/C.feature](features/C.feature) |
| E | Sensors, Engineers and sessions | [features/E.feature](features/E.feature) |
| I | CI workflows and the CI runner | [features/I.feature](features/I.feature) |
| D | Displays and measures | [features/D.feature](features/D.feature) |
| X | Dead code and data | [features/X.feature](features/X.feature) |
| G | Guides and code review | [features/G.feature](features/G.feature) |
| P | Dendral-Platform infrastructure | [features/P.feature](features/P.feature) |

Group P belongs to Dendral-Platform milestone 10 "Rebuild the server from backups", not to milestone 12.

## Audit prompts

The re-run on Fri 2026-12-25 uses these prompts unchanged. Paths in the prompts pointed at the workstation copy of conductor master; the re-run points them at the new master.

The fresh scan read conductor commit `5cdb0c65`. Its lens text is in [fresh-scan.md](fresh-scan.md).

### SM: State-move audit, shared brief (verbatim)

```text
# State-move audit: shared brief

Goal: explain every kind of move between stopped states of Cards in Conductor, and find the moves that are bugs.
A "stop" is a row of the `stops` table: a Card in a stopped state with a cause. A "move" is two consecutive stops of
one Card: (from_cause, ended_by of the first stop) -> to_cause of the next.

Inputs (all read-only):
- Dataset: moves.json in this folder. One entry per move kind, with count, median duration, count shorter than
  60 s, and up to 4 examples (card, stop ids, texts, times). Data is from 2026-12-15 00:00Z to 2026-12-18 08:00Z.
- Database: conductor.db. Open ONLY read-only (sqlite3 URI with mode=ro).
  Tables: stops(id, card, engineer, cause, text, last_hook, began_at, ended_at, ended_by, delayed_at);
  actions(id, card, command, reason, result, at) = every Command Conductor ran on a Card; merge_times; settings;
  oban_jobs; session_states.
- Code: conductor master (commit bcfea85b, live deploy). Read only. Do not
  build, run mix, or write there. Key files: lib/conductor/core/stops.ex (the Stops Rules, ended_by/3 at ~752),
  lib/conductor/runtime/state_keeper/stop_recorder.ex and stop_table.ex, lib/conductor/core/lifecycle/**,
  lib/conductor/core/known*.ex, test/laws/support/stops_laws.ex, test/laws/stops_laws_test.exs,
  test/laws/support/lean/StopsLemmas.lean, guides/architecture/card-lifecycle.md.
- Recent merges that changed this code (UTC): conductor#496 at about 22:42Z Dec 17 (waiters after move/start/update),
  conductor#512 about 23:15Z Dec 17 (guard-refused from Engineer hooks), conductor#514 Dec 18 early (Shipped check),
  conductor#516 about 05:40Z Dec 18 (merge budget floor, Known.began/ender, ci-running past wait on to-do,
  RequiredChecksReported passes when behind). Earlier: #491 and #492 on Dec 16-17. Check the actions table or
  merge_times for exact times if you need them. Old-code moves may already be gone: say so, with the merge that ended them.

Rules:
- Open only the database, the dataset and the code folder named above. Never open any secret, env or key file, and
  never print a secret.
- Change nothing anywhere. No pushes, no Gitea writes, no Conductor tool calls that change state.
- Cite code as <path relative to green>:<line> "<short exact quote>". Quotes must be exact text at that line.

For each move kind in your scope, report:
1. Which code path makes it (Rule, function, line), and what real event triggers it (Gitea status, hook, Command...).
2. Verdict: EXPECTED (a true change of who the Card waits on), NOISE (the same wait split into two rows, or a
   flicker shorter than a minute with no person acting), or BUG (a false state, a wrong ender, or a state no one can end).
3. Still possible on current master? (yes / no, ended by conductor#NNN / unsure)
4. Law coverage: which law in stops_laws.ex / StopsLemmas.lean (name, line) forbids it, or "none".
5. Evidence: card and stop ids.

End with: the top 3 BUG or NOISE findings in your scope, each with the smallest change that removes it, preferring a
stricter existing law over any new concept (the Owner does not want accretive development). Keep the report under
900 words. Plain short sentences.
```

Scopes of the four agents: (1) ci-running; (2) no-reason, conductor-error, engineer-waiting; (3) owner-decision, guard-refused, blocked, spec-invalid; (4) ci-failed, merge-not-run, session and open Stops.

### SM: the Owner's lens, sent to all four agents at 12:45Z (verbatim, one of the four copies)

```text
Add one lens from the Owner to your audit: Conductor must rebuild its state on restart only by reading the Cards
from the GitHost (Gitea). Any record of Command results kept elsewhere (for example StopRecorder's in-memory `done`
with :merged and :ending, `acted`, and the first-Clock-Fact time, from conductor#491 and #496, see
lib/conductor/runtime/state_keeper/stop_recorder.ex:44-51 and stop_view.ex keep_done/still_done; and the
known_from floor of conductor#516) is a second source of truth and a likely cause of false states, the
merge-not-run alerts most of all. For each move in your scope, say whether it depends on such a record, and
whether it would vanish if the Stops read only Sensor Facts. Keep the rest of the brief.
```

The owner-decision agent's copy also named "any saved prompt or refusal state".

### SM: the Owner's hypothesis, sent to the merge agent at 12:46Z (verbatim)

```text
The Owner's hypothesis, top priority for your report: "There is probably a missing fingerprint." Background: each
Check's saved result is keyed by a fingerprint of the Facts it names (lib/conductor/core/fingerprinter.ex), and each
Command is an Oban job unique by card, command and fingerprint (lib/conductor/runtime/oban_unique_job.ex:50), kept
in SQLite, so it survives a restart. Yet the Stops keep their own in-memory record of a done merge (stop_recorder.ex
`done`). Find: (1) the exact cause of the false merge-not-run alert at 22:44:00Z Dec 17 after the merge at
22:42:56Z (which card; trace oban_jobs, actions, stops rows). (2) Whether a Check or Stop Rule reads a Fact field
that its fingerprint does not cover (compare each Check's facts/0 with every field its check/1 and the Stops Rules
read), so a saved result goes stale; PullRequestMerged reads pull_request.merged, check its saved result after
restart. (3) Whether the persisted Oban job of :merge_pull_request, by its fingerprint, already holds what the
in-memory `done` holds, so `done` can go. Give exact file:line evidence. If you already finished, answer this as a
short follow-up.
```

### AC: Accretive code path audit, shared brief (verbatim)

```text
# Accretive code path audit: shared brief

Goal: find every accretive code path in Conductor, so the Owner's code stays clean and matches the guides. The Owner
found the last one himself: StopRecorder keeps Command results in memory (`done`, `acted`, the first Clock Fact time;
lib/conductor/runtime/state_keeper/stop_recorder.ex:44-51, stop_view.ex keep_done/still_done), added by conductor#491
and #496, then patched again by conductor#516's `known_from` floor. That record breaks the guide principle
guides/architecture/loop-and-state.md:12-13: "One Actor, the StateKeeper, records all state, so no two parts
disagree" and "The StateKeeper calculates every Stage from recorded Facts, so a restart rebuilds the same state".
That case is already known: report it only if you find more of it.

An accretive code path is any of these:
1. SECOND SOURCE: state kept outside the Facts that the Sensors read, or a second copy of Gitea data that can
   disagree with Gitea (in-memory maps, saved tables, caches, timers that a restart resets).
2. DUPLICATE: two code paths that compute the same answer (two ways to tell who a Card waits on, two readers of the
   same Gitea field, two definitions of "work is over", etc.).
3. PATCH: a special case or floor added for one bug, where a general rule already exists or should exist (look for
   comments that name one card number as the reason for a clause, `later/2` floors, extra clauses that only one test uses).
4. OFF-GUIDE: a code path that no guide describes, or that contradicts a guide rule or principle.
5. DEAD: a path, field, setting or table that nothing reads any more (e.g. the `refusals` table, session_states.prompted_at).

Inputs (read only): code at conductor master (current master, live deploy). Guides at
guides/ (read guides/architecture/loop-and-state.md and modules.md first: they hold the principles). Decision
records at docs/decisions. Use `git log -S` / `git log -L` to see which card added a path.

Rules: change nothing. No Gitea writes. No Conductor tool calls that change state. Never open any secret, env or key
file. Cite each finding as <path>:<line> "<exact short quote>". Plain short sentences, Actor does action on Thing.

Report (under 900 words): each finding with its class (1-5), the code (path:line quote), the guide rule it breaks
(path:line quote) or "no guide covers it", the card that added it, what breaks or can disagree, and the smallest
REMOVAL that makes the code match the guide (prefer deleting code and reusing an existing path; never propose a new
concept). Rank by harm. End with a count per class.
```

Scopes of the three agents: core (lib/conductor/core), runtime (lib/conductor/runtime and storage), inputs (lib/conductor/inputs, commands, adapters, web). The scope split is RECONSTRUCTED from the hand-off; the brief is verbatim.

### GS: Guide-section audit, shared brief (verbatim)

```text
# Guide-section audit: shared brief

Goal: before Conductor's code reviewer checks every guide section (not only the 17 marked "checked by review"), read
every section and sort it. The Owner wants each section that becomes a review row to be relevant and checkable.

Why the review has a short closed checklist today (the fence):
conductor/docs/decisions/20261204205500-code-review-never-loops.md. A review of Dendral-Platform#720 ran five rounds:
an open finding set and vague quality words made each round find new problems. The decision: a closed checklist, a
Fail blocks only with a quote of its own row's text plus a diff line that a code check verifies, the blocking set can
only shrink from round 2, and 2 fix tries.

How rows are built today: lib/conductor/core/code_review/checklist.ex (rules/1) in conductor master (read only).
The reviewer prompt: priv/prompts/reviewer/code_review.md. The guide rule:
guides/architecture/validation-and-review.md lines 63-75.

Sort each `##` or `###` section (the unit that checklist.ex calls a section) into exactly one class:
- RULE-REVIEW: states a rule a reviewer can judge from a diff alone, and no test, lint or Credo check enforces it.
- RULE-ENFORCED: states a rule that a named test, lint, Credo check or CI job already enforces (name it, path:line).
- PRINCIPLE: a goal or design principle a diff can break (example: loop-and-state.md:13 "a restart rebuilds the same
  state"). Say whether a reviewer can judge it from a diff, and give one example of a diff that breaks it.
- EXPLAIN: describes how the system works, a how-to, a list, or history; no rule a diff can break.
- VAGUE: reads like a rule but has words no reviewer can judge the same way twice (name the words).
- STALE: does not match the code on master (give path:line of the code that disagrees).

Rules:
- Read only. Change nothing. No Gitea writes, no Conductor tool calls that change state. Never open any secret, env or
  key file.
- Read the conductor guides from guides/ of conductor master. Read the shared guides of the repo
  dendral/guides at master with the Gitea MCP tool get_file_contents (owner dendral, repo guides, ref master).
- Write plain short sentences.

Output: a Markdown table, one row per section:
| guide path#anchor | class | one-line reason | enforcing check or breaking-diff example |
Then reply with: counts per class, the 10 most important RULE-REVIEW or PRINCIPLE sections, every VAGUE and STALE
section, and your estimate of how many rows the reviewer would get if only RULE-REVIEW and PRINCIPLE sections became
rows. Under 600 words.
```

Result: 161 sections = RULE-ENFORCED 54, EXPLAIN 45, PRINCIPLE 23, RULE-REVIEW 20, STALE 17, VAGUE 2.

### RU: Reuse check for three planned Cards (verbatim, abridged only where marked)

```text
# Reuse check for three planned cards

Before the TechLead writes three Conductor cards, find existing code paths each card can reuse, and any accretive path
it must not build on. Code: conductor master, read only. Guides: guides/.
Change nothing; never open secret, env or key files. Cite <path>:<line> "<exact short quote>".

Card A: "Conductor reports 'No CI started' for a CI job that waits on other jobs, instead of waiting for those jobs."
Evidence: stop_view.ex:292 and :321 treat a required job with no commit status as unreported; gitea.ex:1070-1076
reported/1; Workflows.required reads every job of master's CI files; .gitea/workflows/pr-qa.yml:445
`needs: [e2e-1, e2e-2]`. Question: does any code already parse `needs:` or job dependencies, or already know when
a workflow run started (a sibling job's status, a run id)? What is the smallest change using what exists?

Card B: "Conductor records the Owner as the sender of an Engineer's own wake-up, instead of the Engineer."
Evidence: lib/conductor/inputs/sensors/engineer_state.ex:75 `true -> "owner"` and :80. Question: what markers
exist on prompts today (from=conductor, from=owner, from=tech-lead, task notifications, timer wakes)? How does the
Owner's typed prompt reach an Engineer, and does it carry a mark? Is there one existing place that names senders?

Card C (restart): "Conductor reads each Card from Gitea after a restart, and keeps no copy of a Card in memory."
Plus: no 'waiting on the Owner' (stops.ex:622) before the GitHost Sensor reads the Engineer's new pull request.
Questions: (1) How does the StateKeeper reload card_states at start (state_keeper.ex ~386), and what marks a Fact as
read since start? Is there an existing :unknown value path (Known module, conductor#491) that can cover "saved but not
re-read"? (2) Can Rule 9 read a completed merge_pull_request Oban job by its fingerprint (oban_unique_job.ex:50,
command_picker.ex:388) through an existing read, and what else uses `done`, `acted` and `known_from`? List every
reader. (3) Does the GitHost Sensor already record when it read a Card (a time or a pass number) that the Stops can
compare with the Engineer's newest hook?

Report under 800 words: for each card, the existing paths to reuse, the accretive paths to avoid, and the smallest
plan in 3-5 steps that deletes more than it adds.
```

### RS: Restart check (RECONSTRUCTED)

The TechLead asked one agent at 14:05Z: "With the Owner's state rule (1 the Card on Gitea, 2 the job queue, 3 memory), check every Command's fingerprint and every reader of `card_states`, `done`, `acted` and `known_from`. Say what an empty start would break today, and the repair for each that keeps rule 1." Its result is R1-R5 (claims S1-S9, S15-S17).

### TG: Terragrunt module audit (verbatim, the local copy path removed)

```text
# Terragrunt module audit

Context: card 907 of Dendral-Platform moved every OpenTofu plan and apply into a Terragrunt copy: terraform/root.hcl
sets `source`, so Terragrunt copies each module to .terragrunt-cache and writes `.terragrunt-module-manifest` and
`.terragrunt-source-manifest` into each folder of the copy. Two modules then failed `dendral infra plan`:
host-readonly-ssh (main.tf:50 `fileset(local.keys_dir, "*")` saw the manifest files; card 925 handles it) and postiz
(one() got two storage records; card 926 handles it). The Owner's next apply must not hit a third failure.

Code: a Dendral-Platform copy (from 2026-12-17). First compare with master using the Gitea MCP tool list_commits
(owner dendral, repo Dendral-Platform, sha master, path terraform) and read any terraform file changed since with
get_file_contents. Read only; change nothing; never open secret, env or key files; never run tofu, terragrunt or
any plan.

Check every module under terraform/ for anything that behaves differently in a Terragrunt copy than in the module
folder: path.module / path.root / path.cwd uses, fileset/file/templatefile/filebase64 of relative paths, `..`
paths to sibling folders or repo files, local scripts run by local-exec or external data sources with relative
paths, .terraform.lock.hcl handling, symlinks, files the copy may skip (dot files, .terragrunt-* exclusions,
terragrunt `include_in_copy` / `exclude_from_copy`), backend or state keys that depend on the path, and checks or
preconditions that read the folder. Also read scripts/dendral-infra.sh and check-apply.sh for paths that assume the
module folder.

Report under 800 words: one line per risk with module, <path>:<line> "<exact quote>", why it breaks in the copy,
severity (breaks plan / breaks apply / wrong result / none), and the smallest change. Say which modules are clean.
```

### SP, RB, CI and N (RECONSTRUCTED)

- **SP (01:54Z):** "Read the history of the `stops` table. For each pattern (short conductor-error states, instant merge-not-run alerts, long No CI started waits), find the root cause in the code and the gap in the Lean laws. Prefer a stricter existing law to a new one; no accretion." Three agents, one per pattern.
- **RB (14:20Z):** "Map every service against the epic test of milestone 10 'Rebuild the server from backups'. Name what restore-test covers, what nothing creates from nothing, and each gap with no Card."
- **CI (15:00-16:15Z):** the TechLead measured CI run times and waits from the Gitea Actions runs, and the setup share of each run, with no agent prompt.
- **N (night):** one agent per root cause: "Find the verified root cause of <the stall of conductor#557 / the empty measures>, with file:line evidence, and say which open Card covers it."

## Epic test of milestone 12

[Milestone 12 "Conductor keeps one source of truth"](https://git.dendral.net/dendral/conductor/milestone/12), due 2026-12-26. Its epic test has six clauses.

| # | Clause | Claims that serve it | Cards | Claims with no Card |
| :--- | :--- | :--- | :--- | :--- |
| 1 | For one day, every stopped item on the TechLead's to-do list needs someone. | T1-T16, C1, C7, E1, E7, E8 | conductor#516, #524, #527, #531, #533, #534, #536, #542, #564, #574 | T10, T11, T12, T13 (Stop splits and wrong enders); T14, T15 only maybe in #534; C7 |
| 2 | A restart changes no stopped state and sends no alert again. | S1-S9, S13, S15-S17, T4, T16, C7 | conductor#541, #542, #543, #544, #545, #546, #533, #525 | S15, S17, C7; S16 has no fix step |
| 3 | Conductor keeps no copy of a Card outside the Card, the job queue and memory. | S3-S5, S8-S12, S14, D3-D6, X5 | conductor#534, #537, #538, #543, #544, #545, #546 | D3-D6 (the saved `measures` table and wrong measures); X5 (`grant_uses` question) |
| 4 | No code path does a job that another path does. | T1, T5-T8, C2-C5, E2, E3, X4 | conductor#524, #525, #526, #531, #533, #536, #560 | E6 (session-start reads Gitea). E5 was left out on purpose (N6). |
| 5 | The guides name only the parts that exist. | D2, G4, G8-G17 | conductor#521, #522, #532, #557, #561; guides#22, #23, #24, #25, #26 | G16 (Event publisher test) |
| 6 | The code review checks every rule and principle that a diff can break. | G1-G3, G5-G7, G18 | conductor#500, #529, #539, #540; guides#21, #26 | none |

Claims that serve no clause: the CI and runner claims (I1-I7) and the Dendral-Platform claims (P1-P10). Cards conductor#548 and #555 sit in milestone 12 but serve speed, not a clause.

## Decided or not needed

| ID | Claim | Decision | Who | Date |
| :--- | :--- | :--- | :--- | :--- |
| N1 | Card 1 of the accretion page: keep the saved copy and mark it unknown until Gitea is read, or delete it. | Delete `card_states` after four repairs (conductor#541-#546); the Owner's state rule decides it, so the restart Cards need no Owner answer. | Owner (state rule), TechLead | 2026-12-18 |
| N2 | Card conductor#523: Conductor refuses a Card with no Audit section. | Closed as a duplicate of conductor#500, which adds the Audit and the Reuse line. | TechLead | 2026-12-18 |
| N3 | The 9,000-character cap of the two printed guides blocks new marks and rules. | Not needed now: the two-step Steps of guides#21 fits (about 8,976). | TechLead | 2026-12-18 |
| N4 | Turns keeps an ETS table that a restart empties (E4). | Not filed: session_states.ex:45 refills it at start; only the doc at turns.ex:11 is stale. | TechLead | 2026-12-18 |
| N5 | ToDo keeps unreachable-Sensor counts in memory only (D7). | Not filed: no saved SensorRead Fact exists to read them from, and the harm is small. | TechLead | 2026-12-18 |
| N6 | Three readers read a Card's column (E5). | Left out of conductor#525: only the Gitea timeline gives the time of a column move. | TechLead | 2026-12-18 |
| N7 | Conductor's `no-reason` Cause is dead (F10). | Not dead: stops.ex:623 still gives it, so conductor#528 kept it; conductor#536 drops it from the list. | TechLead | 2026-12-18 |
| N8 | Engineer end: the guide says the user is always deleted, the doc says it is kept with unpushed work (C1). | The code already deletes always (claude_code.ex:175, conductor#478); only stale texts change, in conductor#522. | TechLead | 2026-12-18 |
| N9 | 36 Engineer folders from before conductor#478 (9.1 GB) and 144 per-card settings files. | Deleted by hand. | Owner approved, TechLead | 2026-12-18 |
| N10 | Gitea links: local links in the guides, or links only in chat, Cards and comments. | All repo Markdown links use https://git.dendral.net/ (conductor#557). | Owner | 2026-12-18 |
| N11 | Approval and MovedIntoBuild keep two lists of columns (C5). | Approval alone decides; MovedIntoBuild reads it (conductor#560). | Owner | 2026-12-18 |
| N12 | boundary.md:55 claims a build check that does not exist (D2). | A test fails a page that names the StateKeeper (conductor#561). | Owner | 2026-12-18 |
| N13 | A merge queue: adopt gitea-mq, or build one. | Not gitea-mq (a second merge decider); reuse the BuildQueue pattern (conductor#548). | Owner, TechLead | 2026-12-18 |
| N14 | conductor#527 nearly duplicates conductor#531. | Kept as a stop-gap; joining the two is open. | TechLead | 2026-12-19 |
| N15 | Open Question of conductor#574 (fingerprint inputs). | Closed by the TechLead from ubiquitous-language.md:74, with no Owner answer. | TechLead | 2026-12-19 |
| N16 | Open Question of conductor#534: home of the to-do reads (Action log or job queue). | Owner design: per-Wait keys in the read rows; the Card was rewritten. | Owner | 2026-12-18 |
| N17 | Short "Conductor has a bug" states after a move or branch update. | Already gone: conductor#496. | SM audit | 2026-12-18 |
| N18 | The "no reason" state; Owner decisions while the Engineer waited on its own job; 6 Delays for one dialog after restarts. | Already gone: conductor#492. | SM audit | 2026-12-18 |
| N19 | "Red checks" prompts for Conductor's own pending checks. | Already gone: conductor#470. | SM audit | 2026-12-18 |
| N20 | Merge-not-run alerts from before conductor#491 and #492 (3 of 5). | Already gone with those Cards; the rest went to conductor#516. | SP audit | 2026-12-18 |
| N21 | Terragrunt: a third plan failure. | None found; Dendral-Platform#925 already fixed on master. | TG audit | 2026-12-18 |
| N22 | CI runner capacity 3, WSL 16 threads, Engineer and Card limits. | The Owner's own settings: limits now 7 and 7; runner and WSL are Owner steps. | Owner | 2026-12-18 |
| N23 | The Measures Card keeps the saved `measures` table, and the Engineer limit follows the real change failure rate. | Waits on the Owner's six measure goals; not filed. | Owner (pending) | 2026-12-19 |

## Cards named in this file

Conductor milestone 12 ([open and closed](https://git.dendral.net/dendral/conductor/milestone/12)):

- Done: [card conductor#500: SpecValid stops a Card whose Audit has no Reuse line, and Conductor reads only the words "Enforced Rules" and "checked by review"](https://git.dendral.net/dendral/conductor/issues/500)
- Done: [card conductor#516: Each stopped state of a Card is true now and names someone who can end it, and the law of the Stops proves it](https://git.dendral.net/dendral/conductor/issues/516)
- Done: [card conductor#521: The modules guide ends its purpose section before the list of parts, so a review row holds only the principles](https://git.dendral.net/dendral/conductor/issues/521)
- Build queue: [card conductor#522: Conductor's guides name only the parts that exist, and list every Check that the code runs](https://git.dendral.net/dendral/conductor/issues/522)
- Done (duplicate): [card conductor#523: Conductor refuses a Card with no Audit section, so every Card states what it reuses before an Engineer starts](https://git.dendral.net/dendral/conductor/issues/523)
- Done: [card conductor#524: EngineerState names who sent each prompt in one rule, instead of three rules in the Sensor, the hook route and the chat-log reader](https://git.dendral.net/dendral/conductor/issues/524)
- Done: [card conductor#525: Each Command module declares whether it moves a Card, and the CommandPicker alone holds the column order, instead of second copies in StopTable and Events](https://git.dendral.net/dendral/conductor/issues/525)
- Build queue: [card conductor#526: The CommandPicker gives each Command the Card text and the Epic from the Facts, instead of each Command reading Gitea again](https://git.dendral.net/dendral/conductor/issues/526)
- Build: [card conductor#527: Conductor waits while another job of the same CI run runs, instead of saying "No CI started" for a job that waits on other jobs](https://git.dendral.net/dendral/conductor/issues/527)
- Done: [card conductor#528: Conductor stops writing two unread Stop fields, and deletes two one-time Mix tasks and the Gitea functions only they call, instead of keeping dead code](https://git.dendral.net/dendral/conductor/issues/528)
- Draft: [card conductor#529: The code review checks 17 more sections of Conductor's guides, and four marks name the build check that keeps their rule, instead of a review row](https://git.dendral.net/dendral/conductor/issues/529)
- Done: [card conductor#530: Conductor drops stops.engineer, stops.last_hook, session_states.prompted_at and the refusals table, instead of keeping data that no code reads](https://git.dendral.net/dendral/conductor/issues/530)
- Draft: [card conductor#531: Conductor gives each Stop the Cause of the Check that stops the walk, instead of working out the reason again in StopView and Stops](https://git.dendral.net/dendral/conductor/issues/531)
- Draft: [card conductor#532: Conductor's policy tests fail a permission defined outside the Authorizer and an action that the policy does not name, as the CI guide promises](https://git.dendral.net/dendral/conductor/issues/532)
- Draft: [card conductor#533: Conductor times "No CI started" from Gitea's push time and the Engineer's start from its start job, instead of from timers in memory](https://git.dendral.net/dendral/conductor/issues/533)
- Draft: [card conductor#534: The StateKeeper records each Wait that the TechLead read, by its key, instead of one fingerprint of the whole list](https://git.dendral.net/dendral/conductor/issues/534)
- Done: [card conductor#535: The Controls page reads its values through a Query of the API and listens through the EventBus, instead of calling the StateKeeper directly](https://git.dendral.net/dendral/conductor/issues/535)
- Draft: [card conductor#536: Conductor's Stops keep one home for the late timer, the Engineer's hook state and a done Command, instead of two copies of each](https://git.dendral.net/dendral/conductor/issues/536)
- Draft: [card conductor#537: Conductor copies each Card's Build, green and merge times from Gitea instead of its own clock, and marks a failed Deploy on its own merge only](https://git.dendral.net/dendral/conductor/issues/537)
- Build: [card conductor#538: Conductor removes the Building label at each pass when no Engineer runs or starts on the Card, instead of only when it saw the Engineer end](https://git.dendral.net/dendral/conductor/issues/538)
- Done: [card conductor#539: The TechLead puts the Checked line at the end of a reply, instead of the first line, so the answer comes first and the evidence stays visible](https://git.dendral.net/dendral/conductor/issues/539)
- Build: [card conductor#540: The Stop hook refuses a TechLead reply with a prose sentence of more than 25 words, instead of letting every sentence length through](https://git.dendral.net/dendral/conductor/issues/540)
- Done: [card conductor#541: Conductor ends a running Engineer only after it reads the Card from Gitea, instead of when the StateKeeper holds no Facts of the Card](https://git.dendral.net/dendral/conductor/issues/541)
- Done: [card conductor#542: Conductor keeps each open Stop until it reads the Card's Facts from Gitea, instead of ending the Stop when memory holds no Facts](https://git.dendral.net/dendral/conductor/issues/542)
- Draft: [card conductor#543: Conductor reads the approved inputs and each reported change from marker comments on the Card, instead of from the saved copy](https://git.dendral.net/dendral/conductor/issues/543)
- Draft: [card conductor#544: Conductor reads each failed commit from the pull request's commit statuses on Gitea, instead of from a list that it builds one read at a time](https://git.dendral.net/dendral/conductor/issues/544)
- Draft: [card conductor#545: Conductor reads each Card from Gitea and each done Command from the job queue after a restart, instead of from a saved copy and from memory](https://git.dendral.net/dendral/conductor/issues/545)
- Draft: [card conductor#546: A migration drops the card_states table from Conductor's database, instead of keeping a copy of the Card Facts that no code reads](https://git.dendral.net/dendral/conductor/issues/546)
- Done: [card conductor#548: Conductor updates and tests only the next green branch to merge in each repo, instead of every green branch after each merge to master](https://git.dendral.net/dendral/conductor/issues/548)
- Done: [card conductor#555: CI cancels only the runs of an old commit and Code Scan skips a docs-only push, instead of letting a re-run cancel the newest commit's run](https://git.dendral.net/dendral/conductor/issues/555)
- Done: [card conductor#557: Conductor's Markdown files link Gitea at https://git.dendral.net/, instead of at 127.0.0.1:3000, which opens only on the workstation](https://git.dendral.net/dendral/conductor/issues/557)
- Done: [card conductor#560: Approval alone decides that the Owner moved a Card out of Draft, and MovedIntoBuild passes on that approval, instead of two lists of columns](https://git.dendral.net/dendral/conductor/issues/560)
- Build: [card conductor#561: A test fails the build when a page names the StateKeeper, instead of a guide line that says the boundary compiler does it](https://git.dendral.net/dendral/conductor/issues/561)
- Done: [card conductor#564: Conductor copies the login when it changes and stops a logged-out Engineer's Card, instead of copying it every 5 minutes with no alert](https://git.dendral.net/dendral/conductor/issues/564)
- Build: [card conductor#574: The Fingerprinter computes each fix's fingerprint from every input its Command gets, instead of a hand-written clause that leaves out master's commit](https://git.dendral.net/dendral/conductor/issues/574)
- Draft: [card conductor#505: Every Gitea link that Conductor writes starts with https://git.dendral.net/, so the Owner opens it from any device](https://git.dendral.net/dendral/conductor/issues/505)

Guides milestone 21:

- Done: [card guides#21: The communication guide limits a sentence to 20 to 25 words, and puts the answer in the first sentence](https://git.dendral.net/dendral/guides/issues/21)
- Build queue: [card guides#22: The shared guides move the process steps out of the order of work, limit card naming to text people read, and give the goals a heading](https://git.dendral.net/dendral/guides/issues/22)
- Draft: [card guides#23: The shared guides name a decision record by its UTC time, and start a pull request with "Closes #<n>"](https://git.dendral.net/dendral/guides/issues/23)
- Build queue: [card guides#24: The card-writing guide says each repo's guide lists the sections its validator requires, instead of saying a validator checks the whole template](https://git.dendral.net/dendral/guides/issues/24)
- Draft: [card guides#25: The messaging rule says a session that needs a person stops and says why, instead of naming four messages and a command that no repo has](https://git.dendral.net/dendral/guides/issues/25)
- Draft: [card guides#26: The code review checks 14 more sections of the shared guides, because each section ends with a review mark, instead of 4 sections today](https://git.dendral.net/dendral/guides/issues/26)

Dendral-Platform milestone 10:

- Done: [card Dendral-Platform#932: dendral infra runs each verify script in a module folder that OpenTofu set up, next to scripts/, instead of one that OpenTofu never set up](https://git.dendral.net/dendral/Dendral-Platform/issues/932)
- Done: [card Dendral-Platform#933: The Owner sets the UUID of Coolify's backup storage once in terraform/root.hcl, instead of in seven tfvars files](https://git.dendral.net/dendral/Dendral-Platform/issues/933)
- Draft: [card Dendral-Platform#934: dendral backup restore-test proves Coolify's database restores with its old APP_KEY, instead of an untried README note](https://git.dendral.net/dendral/Dendral-Platform/issues/934)
- Draft: [card Dendral-Platform#935: The Owner reads every rebuild key on a new machine from the vault's copy in Google Drive, instead of only on the laptop](https://git.dendral.net/dendral/Dendral-Platform/issues/935)
- Draft: [card Dendral-Platform#936: Terraform creates the deploy key of altonatland and conductor-landing, instead of a hand-made Coolify key passed by UUID](https://git.dendral.net/dendral/Dendral-Platform/issues/936)
- Draft: [card Dendral-Platform#937: CI fails when a module with a backup has no dendral backup restore-test choice, instead of a hand list that drifts](https://git.dendral.net/dendral/Dendral-Platform/issues/937)
- Draft: [card Dendral-Platform#939: Terraform creates Coolify's backup storage on a new server, instead of the Owner making it by hand and copying its UUID](https://git.dendral.net/dendral/Dendral-Platform/issues/939)
- Draft: [card Dendral-Platform#832: Franco rebuilds the server from one tested runbook in terraform/README.md, instead of steps that live in people's heads](https://git.dendral.net/dendral/Dendral-Platform/issues/832)
- Draft: [card Dendral-Platform#679: A throwaway server comes up from code with Coolify and last night's backup, then is destroyed](https://git.dendral.net/dendral/Dendral-Platform/issues/679)
- Draft: [card Dendral-Platform#221: A Gitea backup is restored into a scratch volume and the repos match, proving the nightly backup works](https://git.dendral.net/dendral/Dendral-Platform/issues/221)
- Draft: [card Dendral-Platform#894: Franco runs every dendral command on the workstation, with keys from the vault](https://git.dendral.net/dendral/Dendral-Platform/issues/894)
- Draft: [card Dendral-Platform#756: Terraform holds both keys of the Conductor site: the app's own deploy key conductor-landing-deploy-key-gitea, and the GitHub key of the publish job](https://git.dendral.net/dendral/Dendral-Platform/issues/756)
