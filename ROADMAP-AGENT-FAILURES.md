# Where Agents Fail to Follow Conductor's Design, Pass 2

Fable wrote this file for [card 136: The Owner sees where agents fail to follow Conductor's design, and how the design can make it easier to follow](https://git.dendral.net/dendral/conductor/issues/136), on Fri 2026-12-04, at `origin/master` a7171c6. Each proposal is for the Owner, not a decision.

**What Fable read.** All 170 lines of the corrections index (`feedback/index.md` of dendral/memory, the plain copy), the overnight note of Thu 2026-12-03, the body of each card on the Known breaks list of [card 138](https://git.dendral.net/dendral/conductor/issues/138), every other open card of dendral/conductor, the 43 "Stop:" comments on the cards of conductor, Concept-Garden, harness and alton-atland-site, the read-only database copy (`stops`, `card_states`), pass 1's `ROADMAP-DESIGN-REVIEW.md`, and the guides on `origin/master`.

**How to read the ladder.** Each failure group names its step on the enforcement ladder of card 136: (1) a written rule, (2) a checklist or a template, (3) an automated check, (4) an enforced policy. A step that removes text beats a check on top of text. A correction is cited as its index date and time, for example "12-02 4:13 PM"; a Stop as its comment link.

## Summary

- **32 failure groups:** 14 from the Stops (S1 to S14) and 18 from the corrections index (C1 to C18). Every line of the index and every Stop is in one group.
- **25 groups are known gaps:** a card on the Known breaks list, or another open card, would prevent them. Four of those name an open card that is not on the Known breaks list yet: [card 49](https://git.dendral.net/dendral/conductor/issues/49), [card 78](https://git.dendral.net/dendral/conductor/issues/78), [card 81](https://git.dendral.net/dendral/conductor/issues/81) and [card 153](https://git.dendral.net/dendral/conductor/issues/153). Four groups are fixed by cards that merged on Fri 2026-12-04 (160, 58, 188, 106) and need no card.
- **7 groups need new work:** S4, S9, S11, C4, C9, C15, C17. Five of the seven are removals or one-line settings. The proposed cards are in each group.
- **The top 5 by cost:**
  1. S7, finished Engineers still running: 22 open Stops, 14,295 minutes to now, about 100k to 196k tokens of context each.
  2. S1, a pull request behind master or in conflict after another Card's merge: 18 Stops, about 630 minutes stated, the longest 8 h 44 min. Known: [card 197](https://git.dendral.net/dendral/conductor/issues/197).
  3. S2, the "Closes" line of a pull request in a form Conductor did not link: 12 Stops, about 610 minutes, five times in one day. Fixed by [card 160](https://git.dendral.net/dendral/conductor/issues/160) at 3:55 PM EST. The one clear ladder lesson: the rule in the prompt (step 1) failed five times; the removal of the rule (Conductor accepts what Gitea accepts) ended it.
  4. S5, the harness holds Cards on the Conductor Board: 4 Stops, about 430 minutes. Known: [card 153](https://git.dendral.net/dendral/conductor/issues/153), a removal.
  5. C1, long replies and the answer not asked for: about 30 corrections, "at least the 13th time" by 2026-11-04. Known: [card 78](https://git.dendral.net/dendral/conductor/issues/78), with a cheaper mechanism proposed below.
- **The one pattern across the groups:** 25 of 32 groups sit on step 1 of the ladder today, a written rule. The groups that moved to step 3 or 4 stopped repeating: `ci-failed` (TellEngineer, 0.1 minutes a Stop), the "Closes" line (card 160), the Stop Command (card 58), the two approvals (card 84).

---

## Part 1: The evidence, each Cause of Stops ranked by the time it lost

The database copy holds 122 Stops on 37 Cards, from 10:17 AM EST to 6:12 PM EST, Fri 2026-12-04 (queries 1 and 7). The copy starts at 10:17 AM EST, when the Conductor that records Stops went live ([card 53](https://git.dendral.net/dendral/conductor/issues/53) merged at 9:14 PM EST on Thu 2026-12-03, the overnight note line 90). The Stops of the night before 10:17 AM live only in the overnight note and the Stop comments; Part 2 counts them by hand.

An open Stop counts to now, 9:20 PM EST, Fri 2026-12-04 (query 3). All times in the table are minutes.

| Rank | Cause | Stops | Open now | Minutes lost | Average | Longest | Who ended them |
|---|---|---|---|---|---|---|---|
| 1 | `session-not-ended` | 37 | 22 | 14,295 | 386 | 664 | `session-ended` 15, open 22 |
| 2 | `conductor-error` | 9 | 0 | 376 | 42 | 137 | `engineer` 6, `card-changed` 2, `card-closed` 1 |
| 3 | `no-reason` | 32 | 0 | 322 | 10 | 210 | `owner` 14, `engineer` 8, `card-changed`, `card-closed`, `conductor` |
| 4 | `ci-running` | 33 | 0 | 144 | 4 | 12 | `conductor` |
| 5 | `ci-failed` | 11 | 0 | 1 | 0.1 | 0 | `conductor` |

What each rank means:

1. **`session-not-ended` is a token cost, not a Card cost.** All 22 open Stops began at 10:17 AM EST, the minute the new Conductor started, on Cards that were Done already: conductor#40, 53, 55, 72, 77, 79, 84, 96, 97, 98, 99, 103, 108, 109, 110, 119, app-template#28, guides#2 and guides#4 (query 4). The overnight note, line 104, names the same sessions: "Finished Engineers still running (conductor#58) ... Each idle session holds 100k to 196k tokens of context." [Card 58](https://git.dendral.net/dendral/conductor/issues/58) built the Stop Command at 12:22 PM EST; it ended 15 sessions (`ended_by = session-ended`, query 5). The 22 Stops that stay open are the sessions of Cards that reached Done before the Stop Command existed, or sessions whose end no Sensor reported. The copy cannot tell which. The design gives this Cause no Time budget, "so it is never a Delay" (`guides/ubiquitous-language.md:144`), so no Role is told. See group S7.
2. **`conductor-error` is the costliest Cause for Card time.** Nine Stops, 376 minutes. The two longest came from the harness, not from Conductor: Concept-Garden#39, 137 minutes, where Conductor's merge got "Gitea answered 405: Not all required status checks successful" because the harness posts a `hold` status (the overnight note, line 135); and harness#691, 135 minutes, where a push after a red check reruns no harness CI (line 124). The next four came from one cause: a pull request behind master after another Card's merge (conductor#141 at 35 and 16 minutes, conductor#157 at 14 and 11 minutes; query 6). See groups S1 and S5.
3. **`no-reason` is the Engineer's turn ending while it waits.** Of 32 Stops, 16 lasted under one minute and 5 over ten (pass 1, Part 9). The texts of the long ones show the Engineer waiting on its own background work: "Both background jobs are still running ... I'll wait for them" (conductor#140, 7 minutes), "`mix precommit` is running in the background. I'll wait for it." (conductor#140, 1 minute), "The 50-run loop ... is" (conductor#134, 6 minutes; query 6). The design names this state `Waiting` (`guides/ubiquitous-language.md:137`) and gives it to the EngineerState Sensor, which is not built ([card 121](https://git.dendral.net/dendral/conductor/issues/121)). The one long `no-reason` Stop, Concept-Garden#37 at 210 minutes, is a guard that refused an approved deliverable (the overnight note line 120). See groups S4 and S14.
4. **`ci-running` is healthy.** 33 Stops, 4 minutes on average, all ended by Conductor. This is the design working.
5. **`ci-failed` is the fix that works best.** 11 Stops, 0.1 minutes on average: TellEngineer tells the Engineer at once (`guides/architecture/card-lifecycle.md`, "Red CI"). The ladder's lesson: the one Cause with a built fix Command costs nothing.

Two Causes that the design names never occurred: `owner-decision` and `merge-not-run` (`guides/ubiquitous-language.md:140`; query 2 lists five Causes). Either Conductor never detects them, or the Cause list in the guide is a plan. Pass 1 proposed to write the Cause list as the code has it.

Who ends a Stop (query 5): `conductor` 35, the Owner 18, `card-changed` 16, `session-ended` 15, the Engineer 11, `card-closed` 5, and 22 still open. Conductor ends fewer than a third of the Stops. The Owner ends 18, which is the number the design wants near zero: "Each Delay means that the Owner must act, or that Conductor has a bug" (`guides/ubiquitous-language.md:143`).

---

## Part 2: The failures, grouped by their general case

The Stop groups come first, by the minutes they lost. The correction groups follow, by how often they repeated. For each group: the evidence, known or new, the ladder step today and the lowest step that would enforce it, a proposed card for a new group, and the check against the design intent (what: the card; why: the goals; how: the guides).

### The Stops

#### S1. A pull request behind master, or in conflict, after another Card's merge

- **Evidence:** 18 Stops. Eight "behind master" comments: [card 108, 46194](https://git.dendral.net/dendral/conductor/issues/108#issuecomment-46194) (8 h 44 min, "nothing tells an Engineer that master moved past its pull request"), [card 110, 46221](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46221), [card 109, 46220](https://git.dendral.net/dendral/conductor/issues/109#issuecomment-46220), [card 110, 46283](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46283), [card 109, 46282](https://git.dendral.net/dendral/conductor/issues/109#issuecomment-46282), [card 106, 46281](https://git.dendral.net/dendral/conductor/issues/106#issuecomment-46281), [card 110, 46392](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46392), [card 141, 46663](https://git.dendral.net/dendral/conductor/issues/141#issuecomment-46663) ("Nobody updates a green PR that goes behind"). Six conflict comments of Thu 2026-12-03: [card 97, 45877](https://git.dendral.net/dendral/conductor/issues/97#issuecomment-45877) ("Conductor never reads a PR's mergeable state"), [card 55, 45876](https://git.dendral.net/dendral/conductor/issues/55#issuecomment-45876), [card 53, 45875](https://git.dendral.net/dendral/conductor/issues/53#issuecomment-45875), [card 103, 45926](https://git.dendral.net/dendral/conductor/issues/103#issuecomment-45926), [card 98, 45927](https://git.dendral.net/dendral/conductor/issues/98#issuecomment-45927), [card 53, 45925](https://git.dendral.net/dendral/conductor/issues/53#issuecomment-45925). Four `conductor-error` Stops in the database on cards 141 and 157 (query 6). The overnight note line 123: card 157 "did not know master had moved".
- **Known gap:** [card 197: Conductor updates a pull request that is behind master while its Card is in Build, so no Card stops when another Card merges](https://git.dendral.net/dendral/conductor/issues/197). Also [card 49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make](https://git.dendral.net/dendral/conductor/issues/49), which plans the same `update` call. See Overlaps.
- **Ladder:** today step 3 in part, the `pr-current` CI check, which "runs only on pull_request events" (comment 46194). Card 339 made that check a no-op (card 775 removed it): `MasterCurrent` alone keeps the rule. Lowest step: 4, a fix Command. Conductor updates the branch itself through the GitHost Adapter (card 197). A conflict goes to the Engineer as TellEngineer does for red CI. This replaces the hand step the TechLead typed into 18 panes.
- **Design intent:** what: card 197. Why: Speed (each Stop idled an Engineer) and Reliability. How: `card-lifecycle.md` has `MasterCurrent` only in `ReviewToDone` and not built (pass 1, Part 1). Pass 1 proposed to move it to `BuildToReview`; card 197 does that. No conflict.

#### S2. The "Closes" line of a pull request in a form Conductor did not link

- **Evidence:** 12 Stops, about 610 minutes. One incident held four Cards for 2 h 16 min: [card 118, 46190](https://git.dendral.net/dendral/conductor/issues/118#issuecomment-46190) (the TechLead "missed it on three watch passes"), [card 110, 46193](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46193), [card 109, 46192](https://git.dendral.net/dendral/conductor/issues/109#issuecomment-46192), [card 106, 46191](https://git.dendral.net/dendral/conductor/issues/106#issuecomment-46191). Then [alton-atland-site#6, 46350](https://git.dendral.net/dendral/alton-atland-site/issues/6#issuecomment-46350), [card 141, 46588](https://git.dendral.net/dendral/conductor/issues/141#issuecomment-46588), [card 58, 46599](https://git.dendral.net/dendral/conductor/issues/58#issuecomment-46599), [card 157, 46664](https://git.dendral.net/dendral/conductor/issues/157#issuecomment-46664), [card 160, 46887](https://git.dendral.net/dendral/conductor/issues/160#issuecomment-46887), [card 83, 46888](https://git.dendral.net/dendral/conductor/issues/83#issuecomment-46888) (a marker line before the Closes line), [Concept-Garden#39, 46889](https://git.dendral.net/dendral/Concept-Garden/issues/39#issuecomment-46889). The reverse case, [card 99, 46222](https://git.dendral.net/dendral/conductor/issues/99#issuecomment-46222): Conductor linked `Closes conductor#99`, Gitea did not close on it.
- **Known gap:** fixed. [Card 160: Conductor links a pull request to its Card by the same rule Gitea uses to close the Card](https://git.dendral.net/dendral/conductor/issues/160) merged at 3:55 PM EST. No open card needed.
- **Ladder:** step 1 failed five times in one day: the rule "Closes dendral/conductor#<n>" lived in the Engineer's prompt and `AGENTS.md:44` (comment 46190). Card 160 moved it to step 4 by removing the rule: Conductor accepts every form Gitea accepts. This is the model for the other groups.
- **Design intent:** what: card 160. Why: Speed. How: the boundary guide, "only a Sensor reads the OutsideWorld": the Sensor now reads what Gitea reads. No conflict.

#### S3. An Engineer's question reached no one who could answer it

- **Evidence:** 6 Stops, about 265 minutes: [card 55, 45582](https://git.dendral.net/dendral/conductor/issues/55#issuecomment-45582) (3 h 22 min; "the questions reached no one who answered them"; two answers were already on record), [card 97, 45583](https://git.dendral.net/dendral/conductor/issues/97#issuecomment-45583) (45 min), [card 72, 45983](https://git.dendral.net/dendral/conductor/issues/72#issuecomment-45983), [card 119, 46132](https://git.dendral.net/dendral/conductor/issues/119#issuecomment-46132) (the answer was already in the card), [card 106, 46226](https://git.dendral.net/dendral/conductor/issues/106#issuecomment-46226) and [card 108, 46227](https://git.dendral.net/dendral/conductor/issues/108#issuecomment-46227) ("No Card owns master's dependencies"). The comments name conductor#80 as the cause; card 80 is not on the open list, so no open card holds the route by that number.
- **Known gap:** [card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)](https://git.dendral.net/dendral/conductor/issues/121) gives Conductor the "asking" state. [Card 207: The Owner gets each Delay alert as a message outside Gitea, sent through the Activepieces Adapter](https://git.dendral.net/dendral/conductor/issues/207) sends it to a person. [Card 57: The Engineer always works from the latest Card state, without a reminder or a prompt](https://git.dendral.net/dendral/conductor/issues/57) sends an answer on the Card back to the Engineer; two of the six Stops had the answer on the card already.
- **Ladder:** today step 1, the overnight duty "every 20 minutes, check each ... Engineer pane" (the overnight note line 5). Lowest step: 3, a Sensor Fact (`asking`) that becomes a Wait on the TechLead's to-do list and a Delay alert after its Time budget. The 20-minute hand pass goes away.
- **Design intent:** what: cards 121, 207, 57. Why: Speed. How: `card-lifecycle.md` says only the Owner's two decisions wait for a person. **Conflict to name:** the Engineer's design questions "for the Owner" waited on the sleeping Owner by the Card's own text (comment 45583, "the Card said 'waits for the Owner's answer'"), while the Owner's rule is "If a card needs something, then you help them along" (12-03 2:20 AM). The guides do not say which questions are the Owner's and which the TechLead answers. The file does not resolve it.

#### S4. A standing guard refused a deliverable the Card names

- **Evidence:** 2 Stops, about 221 minutes. [Concept-Garden#37, 46665](https://git.dendral.net/dendral/Concept-Garden/issues/37#issuecomment-46665): the Engineer's settings deny `Edit(**/AGENTS.md)` and "This card's only deliverable is a change to AGENTS.md ... Nothing checks for this before a card goes to Build" (210 minutes in the database, query 6). [Card 188, 46914](https://git.dendral.net/dendral/conductor/issues/188#issuecomment-46914): the Claude Code auto mode classifier refused `mix deps.get` for a package the Card names, "[Undermining Oversight]".
- **New in part.** [Card 173](https://git.dendral.net/dendral/conductor/issues/173) (merged) lets an Engineer change `AGENTS.md` when its Card names it. The classifier case has no card. [Card 199: Conductor validates a Card's spec before its Engineer starts ... (SpecValid)](https://git.dendral.net/dendral/conductor/issues/199) is the place for the check, but its rules are syntactic only.
- **Ladder:** today step 4 in the wrong direction: a deny rule that stops the Card. Lowest step: 4 in the right direction, by card 49's rule: a guard that refuses a file or a command the Card names sends the refusal to the TechLead as a Wait, with the Card's line that approves it. **Proposed card:** "An Engineer's guard never refuses a file or a command that its Card names, and a refusal it cannot lift becomes a Wait for the TechLead." Purpose: an approved deliverable never stops a Card.
- **Design intent:** what: card 49. Why: Speed. How: the tool policy guide, "a refusal names its tool, and the Owner lifts one with a grant" (`tool-policy.md:8`). **Conflict to name:** the classifier is Claude Code's, not Conductor's policy; no Adapter setting lifts it. The file does not resolve it.

#### S5. The harness holds Cards on the Conductor Board

- **Evidence:** 4 Stops, about 430 minutes. app-template#28 from 12:16 to 2:54 PM EST Thu 2026-12-03, "the harness posts `hold: failure` and the app-template rule requires `hold`" (the overnight note line 87). [Concept-Garden#39, 46901](https://git.dendral.net/dendral/Concept-Garden/issues/39#issuecomment-46901): the merge got 405 twice (137 minutes, query 6). [harness#691, 46707](https://git.dendral.net/dendral/harness/issues/691#issuecomment-46707): harness CI "run[s] only when a PR is opened or reopened, not on a push" (135 minutes). [alton-atland-site#6, 46340](https://git.dendral.net/dendral/alton-atland-site/issues/6#issuecomment-46340): "the harness does not read this repo". The overnight note lines 129 to 131 list three more harness bugs with no card.
- **Known gap:** [card 153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step](https://git.dendral.net/dendral/conductor/issues/153), with [card 150](https://git.dendral.net/dendral/conductor/issues/150) before it. A removal: it drops the harness gate checks from the branch rule.
- **Ladder:** today step 4 twice, two policies on one Card. Lowest step: one policy. Card 153 removes the second.
- **Design intent:** what: card 153. Why: Reliability. How: the Owner's rule "no cards; conductor#153 moves this work to Conductor" (the overnight note line 128). No conflict.

#### S6. A Deploy failed on a migration, and nobody was told

- **Evidence:** [card 83, 46902](https://git.dendral.net/dendral/conductor/issues/83#issuecomment-46902): "the smoke test runs before the migration"; card 165 failed the same way; no merge went live from 4:14 PM to the fix at 5:47 PM EST (the overnight note lines 134 to 142). The TechLead found it by reading `deploy-failed` by hand. Correction 12-04 4:40 PM: "The architecture itself is the problem, because it makes this bug possible."
- **Known gap:** fixed by [card 188](https://git.dendral.net/dendral/conductor/issues/188) (a prod release, migrate before the smoke test). The detection is [card 213: The TechLead gets one message when a Deploy of Conductor fails, with the commit and the failed step](https://git.dendral.net/dendral/conductor/issues/213); the recovery is [card 211 (RollBack)](https://git.dendral.net/dendral/conductor/issues/211). The process cause, a design not compared with the platform standard, is [card 200: The TechLead gets a design review of a Card before Build](https://git.dendral.net/dendral/conductor/issues/200) plus the "Platform Standard" section the card template already has (card 138's body). [Card 199](https://git.dendral.net/dendral/conductor/issues/199) can require that section.
- **Ladder:** the bug: step 1 (ADR 0007 "for now"). Fixed at step 3 (the release build test of card 188, diff coverage 100 percent). The detection: step 1 (a file nobody reads) to step 3 (a Fact and a to-do item, card 213). The design check: step 2 today (the template section) to step 3 (SpecValid requires it).
- **Design intent:** what: cards 188, 213, 200. Why: Reliability. How: pass 1, Part 9, "the Phoenix standard". No conflict.

#### S7. Finished Engineers still running

- **Evidence:** 22 open Stops of Cause `session-not-ended`, 14,295 minutes to now, all begun at 10:17 AM EST on Cards already Done (Part 1, query 4). The overnight note line 104. Correction 10-20 "kill-invisible-sessions": "They could be sucking up our token budget with no way to know."
- **Known gap:** [card 58](https://git.dendral.net/dendral/conductor/issues/58) (merged) ends an Engineer when its Card's work ends. The 22 are Cards whose work ended before card 58 went live, or whose exit no Sensor reported. [Card 117: When an Engineer session ends, Conductor records its exit and its token counts, even after a crash](https://git.dendral.net/dendral/conductor/issues/117) closes the second case. [Card 202](https://git.dendral.net/dendral/conductor/issues/202) shows the Owner the first.
- **Ladder:** today step 3 for a new Done, step 1 for an old one (the TechLead's "Not killed", line 104). Lowest step: 3, a Poller pass that runs the Stop Command for every Engineer whose Card is closed, not only on the Event. One line in card 117 or card 58's family. The Time budget "none" for this Cause (`ubiquitous-language.md:144`) hides the cost; the Owner decides whether a token bound is a Delay.
- **Design intent:** what: cards 58, 117. Why: the four goals exist "for revenue" (10-26 11:45 AM); idle tokens are cost with no goal. How: `capacity.md`, every store has a bound; running sessions have none. **Conflict to name:** the design says `session-not-ended` "is never a Delay". The file does not resolve it.

#### S8. No red-CI message reached the Engineer because the running copy was old

- **Evidence:** [card 110, 46130](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46130): the running Conductor was "two days behind master" (5 minutes). The overnight note line 75: "Merges after that ... do not run until someone restarts Conductor on new code." Line 94: "restart waits for the Owner's go".
- **Known gap:** fixed by [card 40](https://git.dendral.net/dendral/conductor/issues/40) (each merge goes live). The rest: [card 215: Conductor starts by itself when the workstation boots](https://git.dendral.net/dendral/conductor/issues/215) and [card 214: A newer master commit stops a Deploy that is still running](https://git.dendral.net/dendral/conductor/issues/214).
- **Ladder:** step 1 (a note "restart waits for the Owner") to step 4 (the Deploy). Done.

#### S9. Claude Code's own dialogs and prompt suggestions in an Engineer's input box

- **Evidence:** [card 53, 45890](https://git.dendral.net/dendral/conductor/issues/53#issuecomment-45890): the "Teach auto mode" dialog; [card 96, 45619](https://git.dendral.net/dendral/conductor/issues/96#issuecomment-45619): an Enter lost in a paste (17 minutes). The overnight note line 99: a suggested prompt "imitates the TechLead: card 110's box showed 'from=tech-lead: PR 125 merged; merge origin/master ...' (PR 125 is not merged)"; line 92: a suggested "squash-merge it" that "A stray Enter would have merged"; line 123: "Merge PR 164". The TechLead "clears each box with C-u on every pass".
- **New.** [Card 96](https://git.dendral.net/dendral/conductor/issues/96) (merged) declines the auto mode dialog in the settings Conductor writes; no card turns the prompt suggestion off.
- **Ladder:** today step 1 (clear the box by hand). Lowest step: 4, one setting in the Engineer settings the Engineer Adapter writes (ADR 0034). A removal. **Proposed card:** "An Engineer's input box never holds a suggested prompt, so a stray Enter never sends a false TechLead message or a merge." Purpose: Reliability; one setting, no new rule.
- **Design intent:** what: card 96's family. Why: Reliability. How: the tool policy guide, "the Adapter writes the session's settings". No conflict.

#### S10. A Card written with a line no one can meet, or a line that runs after Done

- **Evidence:** [alton-atland-site#6, 46391](https://git.dendral.net/dendral/alton-atland-site/issues/6#issuecomment-46391): "a PR-preview smoke line for an app that has no PR previews" (19 minutes); [alton-atland-site#6, 46489](https://git.dendral.net/dendral/alton-atland-site/issues/6#issuecomment-46489): "A Definition of Done line that runs after the deploy has no step that starts it" (38 minutes). Correction 10-27 2:55 AM "which-machine-before-a-step" and 10-29 "file-every-ask-as-a-card" are the same class: a text that names a thing the world does not have.
- **Known gap:** [card 199 (SpecValid)](https://git.dendral.net/dendral/conductor/issues/199) for the Card's form; [card 208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live](https://git.dendral.net/dendral/conductor/issues/208) for the step after Done.
- **Ladder:** step 1 to step 3 (a CheckStep). SpecValid as planned checks sections, not whether the repo has previews; card 199's "later semantic Runner" would.

#### S11. Master's dependencies belong to no Card

- **Evidence:** [card 106, 46226](https://git.dendral.net/dendral/conductor/issues/106#issuecomment-46226) and [card 108, 46227](https://git.dendral.net/dendral/conductor/issues/108#issuecomment-46227): a Hex advisory made Code Scan red on every pull request; "each Engineer meets the advisory alone"; three pull requests each added the same `mix.lock` line. "Master's Code Scan stays red until PR 112 or 125 merges" (the overnight note line 107).
- **New.** No card owns a red master. [Card 213](https://git.dendral.net/dendral/conductor/issues/213) covers a failed Deploy only.
- **Ladder:** step 1 (the TechLead answers each Engineer) to step 3: a Sensor Fact "master is red" that opens one Draft Card and tells each Engineer in Build once. **Proposed card:** "A red check on master gets one Card, and every Engineer in Build hears of it once, so no Engineer fixes master alone." Purpose: Speed. Or fold it into card 213 as "one message when master or a Deploy is red".
- **Design intent:** what: new. Why: Speed. How: TellEngineer's pattern, "once for each red commit". No conflict.

#### S12. The hand watch missed Stops and wrote wrong times

- **Evidence:** the overnight note line 102: "the TechLead reported 'nothing changed' on three passes (2:14 to 2:54 AM) and missed this Stop"; line 100: "the TechLead wrote 'about 1:30 AM EST' into three review comments posted at 1:18 AM". Line 5 sets a 20-minute hand pass over every pane.
- **Known gap:** [card 94: The TechLead reads the Punch list of Stops through the API](https://git.dendral.net/dendral/conductor/issues/94), [card 182: The Owner sees each Card's state, its time and the Delays on the Progress page](https://git.dendral.net/dendral/conductor/issues/182), [card 207](https://git.dendral.net/dendral/conductor/issues/207). Card 53 (merged) already records each Stop with Conductor's time, which makes the hand-written time a copy (see C3).
- **Ladder:** step 1 (a duty in a note) to step 3 (the Stops table, built) and a Query (card 94).

#### S13. Parallel Cards collide on one file or one number

- **Evidence:** six pull requests each added ADR 0024 (the overnight note line 77); cards 109 and 110 both took ADR 0036 (line 96); every Card's pull request edits `ROADMAP.md` and conflicts ([card 110, 46374](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46374), pass 1 Part 10); five redraw pull requests in 50 minutes put every open pull request behind master (lines 117, 121); each new Command needs a Credo exception (pass 1, summary 7).
- **Known gap:** fixed by [card 106](https://git.dendral.net/dendral/conductor/issues/106) (timestamp decision names) and [card 161](https://git.dendral.net/dendral/conductor/issues/161) (the redraw on its own branch). Open: [card 218: A new Command needs no Credo exception](https://git.dendral.net/dendral/conductor/issues/218), and pass 1's proposal that only a step with no Card lives in `ROADMAP.md` ([card 217](https://git.dendral.net/dendral/conductor/issues/217) is the nearest card).
- **Ladder:** step 1 ("next free number on master") to step 3 (a timestamp, a check). Done for numbers; open for `ROADMAP.md`.

#### S14. The Engineer's turn ends while it waits on its own shell

- **Evidence:** the `no-reason` Stops of cards 140, 134 and 58 (query 6): "I'll wait for them", "`mix precommit` is running in the background". 16 of 32 `no-reason` Stops under one minute (pass 1, Part 9).
- **Known gap:** [card 121](https://git.dendral.net/dendral/conductor/issues/121): the `Waiting` status, "a shell command run through the wrapper" (`ubiquitous-language.md:137`).
- **Ladder:** step 3 today records a Stop of no reason; card 121 gives it a reason, so a Wait on a shell never alerts anyone.

### The corrections

#### C1. Long replies, status reports and the answer not asked for

- **Evidence:** about 30 lines, "at least the 12th time" (11-04 9:15 AM) and "the 13th" (11-04 11:15 AM). 12-04 3:25 PM ("you literally printed out a book into the chat"); 12-03 10:35 AM; 12-02 11:15 PM, 11:05 PM, 4:10 PM, 12:50 PM; 12-01 12:45 PM, 11:58 AM; 11-08 10:40 PM; 11-04 11:15 AM, 9:15 AM; 11-03 2:05 PM, 8:00 AM; 10-31 3:50 PM, 12:20 PM; 10-27 3:45 AM; 10-26 2:30 PM; 10-25 9:50 PM; 10-22 6:45 PM; 10-21 11:50 PM, 10-21 (planner 17), 10-21 (one-reply-per-turn), 10-21 (one-step-at-a-time, twice), 10-21 (results-not-reasons), 10-21 (late-night drift); 10-20 (spend-my-context), 10-20 (say-why-when-handing-back); 10-19; 10-18.
- **Known gap:** [card 78: Communication in Conductor follows the communication style guide](https://git.dendral.net/dendral/conductor/issues/78) and [card 81: Each AI session ... gets its context](https://git.dendral.net/dendral/conductor/issues/81). Neither is on the Known breaks list.
- **Ladder:** today step 1 (the guide, `global-CLAUDE.md`, the index) plus one step-4 hook that judges by a model (the "reply gate" of the TechLead's hooks, the overnight note line 33), which still let 12-04's reply through. Lowest step: 4 with a deterministic measure: a Stop hook that refuses a reply over a line count unless the Owner asked for a document, and sends longer text to a doc or a card (the rule of 11-04 11:35 AM, "stories go in a doc"). **Conflict to name:** the Owner refused a number once: "I didn't say 3 line or fewer" (12-01 12:47 PM). A deterministic hook needs a number. The file does not resolve it; the Owner picks the number or keeps the model's judgment.
- **Design intent:** what: card 78. Why: Legibility, and "Franco's context costs more than the session's" (10-20). How: the communication style guide. The conflict is the one above.

#### C2. Made-up words, bare card numbers and no ubiquitous language

- **Evidence:** about 17 lines. 12-02 12:20 PM (bare numbers, "third time today"), 12-02 2:55 PM (three tries before the terms), 12-02 9:00 AM; 12-01 10:30 AM (Claude-speak in a guide), 12-01 9:40 AM; 11-29 11:05 AM (shorthand pidgin); 11-09 1:45 PM, 11-07 5:30 PM (names by what they do); 11-07 4:30 PM (harness-is-the-word), 11-07 1:00 PM, 10:20 AM; 11-03 4:40 PM; 10-31 3:50 PM, 12:20 PM; 10-24 10:50 AM (canonical terms); 10-21 (naked numbers); 10-20 (name cards once).
- **Known gap:** [card 195: An agent reads a ubiquitous language of about 50 terms](https://git.dendral.net/dendral/conductor/issues/195), [card 209: The build fails on each break of a rule that the guides say a check keeps: term parity ...](https://git.dendral.net/dendral/conductor/issues/209), [card 54](https://git.dendral.net/dendral/conductor/issues/54) (retired words out of the code), [card 217](https://git.dendral.net/dendral/conductor/issues/217) (one card name form).
- **Ladder:** today step 1 for chat and step 3 for titles (the harness title checker, which itself forced a wrong word: 11-07 4:30 PM). Lowest step for the bare number: 4, a Stop hook with one regex: a reply that holds `#<digits>` or `card <digits>` with no title is refused and names the fix. For the guides: card 209's term parity test (step 3). The removal first: card 195 cuts about 65 terms, so there are fewer words to get wrong.
- **Design intent:** what: cards 195, 209. Why: Legibility. How: the shared ubiquitous language guide. No conflict.

#### C3. A time or a status written from memory, not from a read

- **Evidence:** about 12 lines. 12-04 3:03 PM (13 texts corrected), 12-03 2:37 AM (five texts), 12-02 3:29 PM, 12-02 11:05 PM ("up to 50 min ahead"); the overnight note line 100. Status: 12-01 2:40 PM ("Did you guess or did you look"), 11-09 2:50 PM, 10-27 3:30 AM (read-before-counting), 10-26 3:05 PM (measure-before-ranking), 10-21 (check-before-denying), 10-21 (check-step-already-ran), 10-20 (ci-ran-before-saying-so).
- **Known gap:** [card 126: ... the time from the StateKeeper](https://git.dendral.net/dendral/conductor/issues/126), [card 182](https://git.dendral.net/dendral/conductor/issues/182), [card 94](https://git.dendral.net/dendral/conductor/issues/94). Card 53 (merged) records each Stop's time; Gitea stamps each comment.
- **Ladder:** today step 1 ("run `date` before each text"), repeated four times and still failing. Lowest step: removal. No agent writes a clock time into a comment or a card; Gitea's stamp and the Stops table are the time. The overnight duty "time in EST" (line 5) goes. For a status: the Progress page and the Punch list are the read; a hook cannot check a guess, but a page that shows the fact makes the guess needless.
- **Design intent:** what: card 126. Why: Reliability. How: the boundary guide, only the Clock Sensor reads the time. The same rule, applied to agents, is the removal above. No conflict.

#### C4. A long command in the foreground, so the Owner gets no answer

- **Evidence:** 12-04 6:17 PM (`make start` in the foreground, "we have to figure out why you forgot"); 11-30 4:20 PM; 11-29 3:12 PM ("stay responsive to my commands"); 11-28 11:25 PM (slow research in the chat).
- **New.** The index names the candidate: "a PreToolUse hook that refuses foreground `make start`, `mix release`, `mix test` and similar for the tech lead session" (12-04 6:17 PM). No card holds it.
- **Ladder:** step 1 (the rule, read once at start) to step 4 (the hook). **Proposed card:** "The TechLead's tool policy sends a command that can run longer than 30 seconds to the background, so the Owner always gets an answer." Purpose: the rule's intent, "stay responsive" (11-29), enforced where the command starts.
- **Design intent:** what: new, in the tool policy's family (ADR 0034). Why: Speed for the Owner. How: `tool-policy.md`, which refuses by Scope and tool. **Conflict to name:** the tool policy guide has no rule on time; a timing rule is a new kind. The file does not resolve it.

#### C5. Context lost at a clear or a compaction, and how-tos that live only in old transcripts

- **Evidence:** about 10 lines. 11-30 4:20 PM (loss of context), 12-01 11:30 AM (subagent work lost), 12-01 11:50 AM (the hand-off chain loaded only the newest note), 12-02 1:05 PM ("forgot" the Board call, "the step lives only in old transcripts"), 12-02 3:45 PM (a note hardened into a rule), 12-02 9:00 AM, 12-01 10:10 AM (localhost links after each reset), 10-21 (after compaction), 10-19, 10-18 (log-every-correction).
- **Known gap:** [card 81](https://git.dendral.net/dendral/conductor/issues/81) (context at every SessionStart matcher), [card 68: The TechLead session restarts when its context fills](https://git.dendral.net/dendral/conductor/issues/68), [card 204: ... each TechLead session knows the Command](https://git.dendral.net/dendral/conductor/issues/204). None is on the Known breaks list. See Overlaps.
- **Ladder:** step 1 ("read every hand-off of the day", a promise the script never kept, 12-01 11:50 AM) to step 4 (the SessionStart hook loads the context; a how-to is a Command, card 204, not a transcript).

#### C6. A rule or a design written without its purpose, its standard or its guides

- **Evidence:** about 27 lines. 12-04 4:40 PM (the architecture made the bug possible), 12-02 8:00 PM ("You have no idea what it's FOR"), 12-02 10:10 PM (what, why, how), 12-02 11:55 AM ("never ... give me a recommendation before reading the guides"), 12-01 4:00 PM (noise in guides), 12-01 2:15 PM, 12-01 4:30 PM (stopgap), 12-01 12:47 PM, 11-29 3:12 PM, 11-29 11:40 AM (overspecified), 11-12 8:30 PM (invented rule), 11-08 7:05 PM (no promises, only mechanisms), 11-07 1:30 PM (canonical first), 11-03 2:19 PM, 2:14 PM, 2:08 PM (checks test the goal, rules at the right contour, rules match reality), 10-29 (goal guards), 10-27 2:45 AM, 10-26 9:25 AM, 10-22 (design-through-four-goals, reuse-existing-api-first), 10-21 (design-through-four-goals, outcomes-not-mechanism, smallest-fix-first), 10-20 (no-scope-creep, harness-owns-cross-repo-logic), 10-19 (check-repo-before-recommending).
- **Known gap:** [card 200: The TechLead gets a design review of a Card before Build, with each finding tagged blocking or advice and by its origin](https://git.dendral.net/dendral/conductor/issues/200), [card 219: An agent reads each guide's Owner rule and current rule in the guide itself](https://git.dendral.net/dendral/conductor/issues/219), [card 199](https://git.dendral.net/dendral/conductor/issues/199) (the "Platform Standard" and "Why It Matters" sections required), [card 217](https://git.dendral.net/dendral/conductor/issues/217) (unbuilt text out of the guides, so an agent cannot copy a plan as a rule).
- **Ladder:** step 1 today. Step 2 exists in part (the card template's "Platform Standard", "Why It Matters", "Audit"). Lowest step: 3, SpecValid requires the sections (card 199) and the design review reads them (card 200). The removal first: card 217 and pass 1's cuts remove about 40 unbuilt paragraphs, which are the text an agent "overspecifies" from.
- **Design intent:** what: cards 199, 200, 219. Why: all four goals (10-21 "design it through each of the Four Goals"). How: how-we-work, "Know the Why First". No conflict.

#### C7. A block where the rule says fix

- **Evidence:** 12-02 5:10 PM ("intervene to try to fix it on our behalf, not to block the card"), 12-03 2:20 AM ("Don't just sit there and record the bug"), 11-04 6:40 AM (blocked on a question overnight), 11-03 4:50 PM (no-cost-move-forward), 10-23 1:30 AM (limit-the-bots-not-the-system), 10-29 (hold-without-alerting-franco), 10-22 7:50 PM (run-now-for-every-schedule), 10-22 8:40 PM (fix-findings-in-the-card).
- **Known gap:** [card 49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make](https://git.dendral.net/dendral/conductor/issues/49). Not on the Known breaks list; it is the rule behind S1, S4 and [card 194](https://git.dendral.net/dendral/conductor/issues/194).
- **Ladder:** step 1 (the Owner's rule on card 49) to step 3: each CheckStep has a fix Command, and a CheckStep with none is a listed exception. Card 49 writes the decision record.

#### C8. An approval asked for twice, or a step handed back that the agent could do

- **Evidence:** 12-02 4:13 PM (three asks for a grant already given), 12-02 9:10 AM (handed back `relogin`), 12-01 11:30 AM (asked how to do the work), 11-28 11:50 AM (blamed the permission check), 11-12 8:41 PM (nomination is approval), 10-20 (cleanup-is-the-scripts-job, kill-invisible-sessions), 10-21 (check-step-already-ran), 10-20 (say-why-when-handing-back).
- **Known gap:** [card 84](https://git.dendral.net/dendral/conductor/issues/84) (merged, two approvals only). The grant table of the tool policy holds 0 rows and `grant_uses` 0 (pass 1, Part 8), so the step-4 mechanism exists and never ran: the TechLead asks instead of acting. [Card 126](https://git.dendral.net/dendral/conductor/issues/126) (live grants at a session start) and [card 153](https://git.dendral.net/dendral/conductor/issues/153) (the harness's 30-minute grant goes with the harness).
- **Ladder:** step 4 built, step 1 still in the agent's head. Removal: the harness grant text (12-02 4:13 PM, "the harness's 30-minute grant is the bug on conductor#84") leaves with card 153.

#### C9. A command the Owner ran by mistake, a wrong path, or a secret in the chat

- **Evidence:** 12-02 1:45 PM (a secret pasted; the wrong user and host), 12-02 1:10 PM (commands-run-as-pasted), 12-01 1:15 AM (a secret in a subagent's output), 10-27 (append-starts-with-newline, a token printed), 10-27 2:55 AM (which machine), 10-22 8:55 AM, 10-20 (twice), 10-21 (warn-before-planner-restart), 10-19, 10-18 (commands-in-code-blocks).
- **New in part.** [Card 127](https://git.dendral.net/dendral/conductor/issues/127) filters cassettes, [card 124](https://git.dendral.net/dendral/conductor/issues/124) scans the repo, [card 107](https://git.dendral.net/dendral/conductor/issues/107) stops token forging. No card scans a reply or a tool output before the Owner sees it.
- **Ladder:** step 1 to step 4. **Proposed card:** "A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent." Purpose: one deterministic scan (the secret patterns of card 124's scanner, plus `/home/dendral-session`) in a Stop hook and a PostToolUse hook.
- **Design intent:** what: cards 124, 127. Why: Reliability, and the Owner's rotations cost him time. How: the security guide. No conflict.

#### C10. A loop, a schedule or an alert with no bound

- **Evidence:** 10-27 3:15 PM ("What happens if this runs for a while? What contains the output?", 60 emails, 45 comments, a full disk), 12-01 11:50 AM (a hand-off chain that grows), 10-26 1:15 PM (page-not-email), 10-22 7:50 PM (run-now), 10-22 (sweep-runs-whenever-a-card-is-live), 10-20 (jobs-run-while-franco-sleeps). The redraw pull requests, five in 50 minutes (S13).
- **Known gap:** [card 196: Oban's jobs table has a stated bound and a remover](https://git.dendral.net/dendral/conductor/issues/196). The rest is built: `capacity.md` (step 3, a test for each store) and the card template's "Runs Repeatedly" section (step 2). The Delay alert is "one alert" by decision.
- **Ladder:** step 2 and 3 today. The one open store is Oban's table (card 196).

#### C11. A test that checks the wrong thing

- **Evidence:** 11-09 2:00 PM (no deterministic tests of AI), 11-07 3:00 PM (test the shipped app), 11-03 8:10 PM (tests test the story), 11-03 7:55 PM (bracket every data state), 11-03 7:50 PM (visual stories need visual tests), 11-03 2:19 PM (checks test the goal).
- **Known gap:** [card 135](https://git.dendral.net/dendral/conductor/issues/135) (property tests per law), [card 137](https://git.dendral.net/dendral/conductor/issues/137) (each law with its cheapest check), [card 188](https://git.dendral.net/dendral/conductor/issues/188) (merged: the release build is tested). The code review of [card 165](https://git.dendral.net/dendral/conductor/issues/165) (merged) reads each pull request against its Card.
- **Ladder:** step 3 today for the build; the "wrong thing" is a judgment, so the review (a model) holds it. No lower step exists for a judgment.

#### C12. The Card, the doc and the graph as the system of record, not the chat

- **Evidence:** about 22 lines. 10-29 (file-every-ask-as-a-card), 11-04 11:35 AM and 10-26 8:45 AM (stories-go-in-a-doc), 10-21 (editable-drafts), 11-08 8:30 PM (cards-change-the-graph), 11-07 10:30 AM (cards-show-their-place), 11-09 3:15 PM (epic-doc-shows-next-card), 10-26 9:10 AM (so-that-above-i-want), 10-26 1:45 PM (one-concern-per-doc), 10-26 10:30 AM (show-all-remaining-work), 10-19 (backlog-weekly-review, fold-fixes-into-existing-cards, clear-merged-cards), 10-20 (needs-design-tell-franco, tell-the-session, sessions-must-be-visible, check-overlap-before-spawn), 10-22 (check-message-landed), 10-27 6:05 AM (ask-on-the-card), 10-26 12:40 PM (who-does-what), 10-18 (priorities, check-overlap).
- **Known gap:** built: [card 73](https://git.dendral.net/dendral/conductor/issues/73) (the graph drawn by Conductor), [card 171](https://git.dendral.net/dendral/conductor/issues/171) (Done on merge), [card 58](https://git.dendral.net/dendral/conductor/issues/58). Open: [card 57](https://git.dendral.net/dendral/conductor/issues/57) (a Card change reaches the Engineer), [card 199](https://git.dendral.net/dendral/conductor/issues/199) (the Story's form), [card 59: Conductor writes each action that it takes, with its reason, into a log](https://git.dendral.net/dendral/conductor/issues/59), [card 70](https://git.dendral.net/dendral/conductor/issues/70) (ranking).
- **Ladder:** most of this group moved from step 1 to step 3 when Conductor took the Board, the graph and the Stops. What stays at step 1 is "tell the session" (card 57).

#### C13. Agreeing without a check, dropping a requirement, or calling work done without evidence

- **Evidence:** 12-01 12:22 PM (sycophancy), 12-01 3:55 PM (dropped requirements, "a review finding that points at a dropped requirement is a stop"), 12-01 12:08 PM (called the copy done), 11-08 10:20 PM (own-my-decisions), 10-20 (report-regressions-at-once), 11-09 2:50 PM (verify-handoff-claims-live), 12-02 4:35 PM (bug method not applied), 10-26 8:15 AM (root-cause-before-new-fix), 10-31 1:30 AM (name-the-stopped-step-from-code), 10-20 (ask-if-it-exists-before-drafting).
- **Known gap:** [card 200](https://git.dendral.net/dendral/conductor/issues/200) (a finding tagged by its origin, so a dropped requirement is blocking), [card 138](https://git.dendral.net/dendral/conductor/issues/138) (a pending test per unbuilt rule is the evidence before "done"), [card 94](https://git.dendral.net/dendral/conductor/issues/94) (the root cause from the Stops, not from memory). Card 53 (merged) records the bug without the TechLead's memory.
- **Ladder:** step 1 to step 3: the card 136 rule, "a claim of done names its evidence", is CI's diff coverage (card 188) and the pending tests (card 138).

#### C14. Nothing shipped and nobody saw the idle Cards

- **Evidence:** 11-04 11:15 AM (find-the-idle-gaps), 10-27 2:15 AM (check-the-queue-moves, 419 passes with no start), 10-22 (sweep-runs-whenever-a-card-is-live), 11-03 2:08 PM (a session idle since 9:07 AM on an unanswered question).
- **Known gap:** [card 182](https://git.dendral.net/dendral/conductor/issues/182), [card 94](https://git.dendral.net/dendral/conductor/issues/94), [card 202](https://git.dendral.net/dendral/conductor/issues/202), [card 203](https://git.dendral.net/dendral/conductor/issues/203).
- **Ladder:** step 1 to step 3: a Delay is a Fact with a time; the Owner's list shows it (card 182).

#### C15. A mockup or a label that breaks design basics

- **Evidence:** 11-09 4:45 PM (labels-never-look-like-buttons), 11-04 12:40 PM (baselines), 11-03 12:15 PM (phone width), 12-01 2:15 PM (bigger labels hurt the hierarchy), 10-30 (illustrative images).
- **New, out of Conductor's design.** No Conductor guide covers a page's visual rules. [Card 182](https://git.dendral.net/dendral/conductor/issues/182) builds Conductor's first page and will meet them.
- **Ladder:** step 1. A visual regression test (11-03 7:50 PM) is step 3 and belongs to the page's Card. No card proposed here; the Owner decides where the visual rules live (dendral/guides, not Conductor).

#### C16. Time shown in the wrong zone

- **Evidence:** 10-29 (eastern-time-without-tzdata), 10-20 (eastern-only-display).
- **Known gap:** [card 182](https://git.dendral.net/dendral/conductor/issues/182) renders each time; [card 126](https://git.dendral.net/dendral/conductor/issues/126) takes it from the StateKeeper. With C3's removal, no agent writes a time at all.

#### C17. A shell script where a Phoenix app was asked for

- **Evidence:** 11-08 7:25 PM ("We already have 100 shell scripts. They are unmaintainable."). Pass 1, Part 9: `rotate-log.sh` departs from it, and the Erlang logger handler needs no script. Card 215's plan names "a systemd user unit or wsl.conf boot hook".
- **New.** No check fails a new shell script.
- **Ladder:** step 1 to step 3. **Proposed card:** "The build fails on a new shell script in Conductor, so each new step is Elixir unless the Owner lists the script." Purpose: a removal in time; the one list replaces the rule. It applies to card 215 before it builds.
- **Design intent:** what: new. Why: Reproducibility. How: `PHOENIX.md` and the Owner's rule. **Conflict to name:** card 215 may need one unit file to start Conductor at boot; a list of allowed files resolves it, but the Owner picks the list.

#### C18. Who decides what: nomination, ownership and the order of work

- **Evidence:** 11-12 8:41 PM (nomination is approval), 10-26 12:40 PM (who-does-what-in-the-harness), 10-20 (harness-owns-cross-repo-logic), 10-18 (priorities), 10-19 (franco-owned-cards), 10-26 11:45 AM (platform-exists-for-revenue), 11-03 8:00 AM (talk-capabilities-to-the-executive).
- **Known gap:** built: [card 84](https://git.dendral.net/dendral/conductor/issues/84) (the Owner's move into Build is the approval). Open: [card 153](https://git.dendral.net/dendral/conductor/issues/153) (one system decides), [card 70](https://git.dendral.net/dendral/conductor/issues/70) (the Owner sees the Ready Cards ranked by payback, which is the revenue rule as a number).
- **Ladder:** step 1 to step 4 for the approval (done); step 3 for the order (card 70).

### Overlaps

Where a Known breaks card and another open card share scope, so the Owner can fold one into the other:

- [Card 197](https://git.dendral.net/dendral/conductor/issues/197) and [card 49](https://git.dendral.net/dendral/conductor/issues/49): both plan the Gitea `update` call for a branch behind master. Card 49 also holds the rule (fix, do not stop) behind cards [194](https://git.dendral.net/dendral/conductor/issues/194) and S4. Card 49 is not on the Known breaks list.
- [Card 122](https://git.dendral.net/dendral/conductor/issues/122) and cards [193](https://git.dendral.net/dendral/conductor/issues/193), [197](https://git.dendral.net/dendral/conductor/issues/197), [198](https://git.dendral.net/dendral/conductor/issues/198), [199](https://git.dendral.net/dendral/conductor/issues/199), [201](https://git.dendral.net/dendral/conductor/issues/201): card 122 builds "every CheckStep of card-lifecycle.md"; the five each build one of them.
- [Card 81](https://git.dendral.net/dendral/conductor/issues/81), [card 68](https://git.dendral.net/dendral/conductor/issues/68) and [card 204](https://git.dendral.net/dendral/conductor/issues/204): the TechLead's context at a start, a restart and a clear; card 204's "each TechLead session knows the Command" is card 81's context load. Cards 81 and 68 are not on the Known breaks list.
- [Card 121](https://git.dendral.net/dendral/conductor/issues/121), [card 117](https://git.dendral.net/dendral/conductor/issues/117), [card 202](https://git.dendral.net/dendral/conductor/issues/202) and [card 57](https://git.dendral.net/dendral/conductor/issues/57): one Engineer-state family. Card 121's hooks give cards 117 and 202 their Facts.
- [Card 182](https://git.dendral.net/dendral/conductor/issues/182) and cards [202](https://git.dendral.net/dendral/conductor/issues/202), [203](https://git.dendral.net/dendral/conductor/issues/203), [94](https://git.dendral.net/dendral/conductor/issues/94): the Progress page shows what cards 202 and 94 compute; card 203's Controls page is the same LiveView.
- [Card 207](https://git.dendral.net/dendral/conductor/issues/207) and [card 213](https://git.dendral.net/dendral/conductor/issues/213): one message outside Gitea, for a Delay or a failed Deploy. S11 proposes a third message of the same kind.
- [Card 126](https://git.dendral.net/dendral/conductor/issues/126) and [card 216](https://git.dendral.net/dendral/conductor/issues/216): "labels by id" and "each label by its scope name" are one change to how Conductor reads a label.
- [Card 217](https://git.dendral.net/dendral/conductor/issues/217), [card 195](https://git.dendral.net/dendral/conductor/issues/195), [card 219](https://git.dendral.net/dendral/conductor/issues/219), [card 206](https://git.dendral.net/dendral/conductor/issues/206) and [card 209](https://git.dendral.net/dendral/conductor/issues/209): one guides-match-the-code family; 206 and 209 both add a check that the guides and the code agree.
- [Card 153](https://git.dendral.net/dendral/conductor/issues/153) and [card 150](https://git.dendral.net/dendral/conductor/issues/150): the survey and the move. Neither is on the Known breaks list; S5 and C8 depend on card 153.
- [Card 78](https://git.dendral.net/dendral/conductor/issues/78) and [card 81](https://git.dendral.net/dendral/conductor/issues/81): the style guide as context is card 81's first item. Neither is on the Known breaks list; C1, C2 and C5 depend on them.

---

## Part 3: The queries, for card 94

Each query ran as `sqlite3 -readonly ../conductor-copy.db "<query>"`. The copy holds Stops from 10:17 AM to 6:12 PM EST, Fri 2026-12-04.

1. `select count(*), min(began_at), max(began_at) from stops;` Answers: how many Stops and over what window. Result: 122, 2026-12-04T15:17:23Z to 23:12:16Z. Useful.
2. `select cause, count(*), sum(ended_at is null) from stops group by cause order by 2 desc;` Answers: which Causes occur and how many stay open. Result: five Causes; 22 open, all `session-not-ended`. Useful; it showed that two designed Causes never occur.
3. `select cause, round(sum((julianday(ifnull(ended_at, 'now')) - julianday(began_at))*1440)) as minutes, round(avg(...),1), round(max(...)) from stops group by cause order by minutes desc;` Answers: the Punch list of card 94, Causes ranked by total time, an open Stop counted to now. Result: the table of Part 1. The most useful query; it is the Punch list.
4. `select card, substr(began_at,12,5), substr(ifnull(last_hook,''),1,30) from stops where ended_at is null order by began_at;` Answers: which Cards hold an open Stop and since when. Result: 19 Cards at 15:17Z, all Done; 3 later. Useful; it found S7.
5. `select ended_by, count(*) from stops group by ended_by order by 2 desc;` Answers: who ends Stops. Result: conductor 35, open 22, owner 18, card-changed 16, session-ended 15, engineer 11, card-closed 5. Useful; it measures how far Conductor is from "the Owner acts only on a Delay".
6. `select id, card, cause, substr(replace(ifnull(text,''), char(10), ' '),1,80), substr(began_at,12,5), substr(ifnull(ended_at,'open'),12,5), ended_by, round(minutes) from stops where cause in ('conductor-error','no-reason') order by 8 desc limit 24;` Answers: what the long Stops of the two unexplained Causes were. Result: the harness holds and the behind-master Stops for `conductor-error`; the Engineer's own waits for `no-reason`. Useful; the `text` column holds the Engineer's last words, which name the cause better than the Cause does.
7. `select count(distinct card) from stops;` Answers: how many Cards stopped. Result: 37. Useful for an average per Card.
8. `select max(updated_at) from card_states;` Answers: the copy's time. Result: 2026-12-04T20:21:06Z, earlier than the last Stop, so not the copy's time. Not useful.
9. `.tables` and `.schema stops`. Result: `card_states`, `grant_uses`, `grants`, `oban_jobs`, `schema_migrations`, `stops`; the `stops` columns are `card`, `engineer`, `cause`, `text`, `last_hook`, `began_at`, `ended_at`, `ended_by`, `delayed_at`. Useful once, to write the others.
10. From pass 1, reused here: `select count(*) from grants;` and `select count(*) from grant_uses;` Result: 0 and 0. Useful for C8.

A query that card 94 should add: the open Stops by Cause with their age in minutes, so a `session-not-ended` Stop of 600 minutes shows at the top of a list even when its Time budget is "none".
