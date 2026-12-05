# Where Agents Fail to Follow Conductor's Design, Pass 2

Fable wrote this file for [card 136: The Owner sees where agents fail to follow Conductor's design, and how the design can make it easier to follow](http://127.0.0.1:3000/dendral/conductor/issues/136), on Fri 2026-12-04, at `origin/master` a7171c6. Each proposal is for the Owner, not a decision.

**What Fable read.** All 170 lines of the corrections index (`feedback/index.md` of dendral/memory, the plain copy), the overnight note of Thu 2026-12-03, the body of each card on the Known breaks list of [card 138](http://127.0.0.1:3000/dendral/conductor/issues/138), every other open card of dendral/conductor, the "Stop:" comments, the read-only database copy (`stops`, `card_states`), pass 1's `ROADMAP-DESIGN-REVIEW.md`, and the guides on `origin/master`.

**How to read the ladder.** Each failure group names its step on the enforcement ladder of card 136: (1) a written rule, (2) a checklist or a template, (3) an automated check, (4) an enforced policy. A step that removes text beats a check on top of text.

## Summary

(Fable fills the summary after Part 2.)

---

## Part 1: The evidence, each Cause of Stops ranked by the time it lost

The database copy holds 122 Stops on 37 Cards, from 10:17 AM EST to 6:12 PM EST, Fri 2026-12-04 (query 1 and 2). The copy starts at 10:17 AM EST, when the Conductor that records Stops went live ([card 53](http://127.0.0.1:3000/dendral/conductor/issues/53) merged at 9:14 PM EST on Thu 2026-12-03, the overnight note line 90). The Stops of the night before 10:17 AM live only in the overnight note and the Stop comments; Part 2 counts them by hand.

An open Stop counts to now, 9:20 PM EST, Fri 2026-12-04 (query 3). All times in the table are minutes.

| Rank | Cause | Stops | Open now | Minutes lost | Average | Longest | Who ended them |
|---|---|---|---|---|---|---|---|
| 1 | `session-not-ended` | 37 | 22 | 14,295 | 386 | 664 | `session-ended` 15, open 22 |
| 2 | `conductor-error` | 9 | 0 | 376 | 42 | 137 | `engineer` 6, `card-changed` 2, `card-closed` 1 |
| 3 | `no-reason` | 32 | 0 | 322 | 10 | 210 | `owner` 14, `engineer` 8, `card-changed`, `card-closed`, `conductor` |
| 4 | `ci-running` | 33 | 0 | 144 | 4 | 12 | `conductor` |
| 5 | `ci-failed` | 11 | 0 | 1 | 0.1 | 0 | `conductor` |

What each rank means:

1. **`session-not-ended` is a token cost, not a Card cost.** All 22 open Stops began at 10:17 AM EST, the minute the new Conductor started, on Cards that were Done already: conductor#40, 53, 55, 72, 77, 79, 84, 96, 97, 98, 99, 103, 108, 109, 110, 119, app-template#28, guides#2 and guides#4 (query 4). The overnight note, line 104, names the same sessions: "Finished Engineers still running (conductor#58) ... Each idle session holds 100k to 196k tokens of context." [Card 58](http://127.0.0.1:3000/dendral/conductor/issues/58) built the Stop Command at 12:22 PM EST; it ended 15 sessions (`ended_by = session-ended`, query 5). The 22 Stops that stay open are the sessions of Cards that reached Done before the Stop Command existed, or sessions whose end no Sensor reported. The copy cannot tell which. The design gives this Cause no Time budget, "so it is never a Delay" (`guides/ubiquitous-language.md:144`), so no Role is told. See group S9 in Part 2.
2. **`conductor-error` is the costliest Cause for Card time.** Nine Stops, 376 minutes. The two longest came from the harness, not from Conductor: Concept-Garden#39, 137 minutes, where Conductor's merge got "Gitea answered 405: Not all required status checks successful" because the harness posts a `hold` status (the overnight note, line 135); and harness#691, 135 minutes, where a push after a red check reruns no harness CI (line 124). The next four came from one cause: a pull request behind master after another Card's merge (conductor#141 at 35 and 16 minutes, conductor#157 at 14 and 11 minutes; query 6). See groups S1, S5 and S6.
3. **`no-reason` is the Engineer's turn ending while it waits.** Of 32 Stops, 16 lasted under one minute and 5 over ten (pass 1, Part 9). The texts of the long ones show the Engineer waiting on its own background work: "Both background jobs are still running ... I'll wait for them" (conductor#140, 7 minutes), "`mix precommit` is running in the background. I'll wait for it." (conductor#140, 1 minute), "The 50-run loop ... is" (conductor#134, 6 minutes; query 6). The design names this state `Waiting` (`guides/ubiquitous-language.md:137`) and gives it to the EngineerState Sensor, which is not built ([card 121](http://127.0.0.1:3000/dendral/conductor/issues/121)). The one long `no-reason` Stop, Concept-Garden#37 at 210 minutes, is a guard that refused an approved deliverable (the Engineer's deny rule on `AGENTS.md`, the overnight note line 120). See groups S4 and S14.
4. **`ci-running` is healthy.** 33 Stops, 4 minutes on average, all ended by Conductor. This is the design working.
5. **`ci-failed` is the fix that works best.** 11 Stops, 0.1 minutes on average: TellEngineer tells the Engineer at once ([card 66](http://127.0.0.1:3000/dendral/conductor/issues/66), `guides/architecture/card-lifecycle.md`, "Red CI"). The ladder's lesson: the one Cause with a built fix Command costs nothing.

Two Causes that the design names never occurred: `owner-decision` and `merge-not-run` (`guides/ubiquitous-language.md:140`; query 2 lists five Causes). Either Conductor never detects them, or the Cause list in the guide is a plan. Pass 1 proposed to write the Cause list as the code has it.

Who ends a Stop (query 5): `conductor` 35, the Owner 18, `card-changed` 16, `session-ended` 15, the Engineer 11, `card-closed` 5, and 22 still open. Conductor ends fewer than a third of the Stops. The Owner ends 18, which is the number the design wants near zero: "Each Delay means that the Owner must act, or that Conductor has a bug" (`guides/ubiquitous-language.md:143`).

---

## Part 2: The failures, grouped by their general case

(Fable writes Part 2 next.)

---

## Part 3: The queries, for card 94

(Fable writes Part 3 after Part 2.)
