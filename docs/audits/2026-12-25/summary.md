# Is v0.2.1 ready?

**Wait.** Fix six new faults first, then release v0.2.1. The work is five small Cards, so Fri 2026-12-25 is still possible.

**Why:** the old faults are almost all gone, but the changes of this week brought new ones. Six of them stop work, start the wrong work, skip your approval, or give a new user a false line at the first command.

## The top three risks

1. **One missing CI log stops every Card.** When Gitea cannot give the log of a failed job, Conductor stops reading the Board. It starts no new work until that commit changes ([N1](new-gaps.md#n1)).
2. **Start and stop tell the user something false.** `conductor start` ends with "Conductor does not work" after a good start ([N2](new-gaps.md#n2)). `conductor stop` right after a Deploy says "stopped", and the old copy works on ([N3](new-gaps.md#n3)).
3. **An old approval can merge an Irreversible Card.** You take the approval back with a move to Draft. A restart forgets that ([N4](new-gaps.md#n4)). It is rare, but nobody can undo such a merge.

The other two faults to fix first: Conductor starts a new Engineer on a Card that someone closed in Build ([N5](new-gaps.md#n5)), and an Owner step can hide a real red test ([N6](new-gaps.md#n6)).

## The claims of 2026-12-18

| Verdict | Claims | What it means |
| :--- | ---: | :--- |
| Fixed | 100 | The fault is gone. |
| Missed | 11 | The Card is closed, but the fault, or a part of it, is left or has no proof. |
| Gap | 10 | The fault is left, and no closed Card had the job to end it. |
| **All** | **121** | [Each claim has one verdict and one proof](verdicts.md). |

- **No missed claim is a reason to wait.** The one that you can see is the count of CI rounds on the Performance tray. It is too high ([N8](new-gaps.md#n8)).
- **CI is slower than the goal.** A commit waited a median of 24 minutes on 2026-12-23. The goal is 7 ([N15](new-gaps.md#n15)).
- **The 10 gaps can wait.** Five of them are second copies of data or claims that wait on another Card.

## The platform

The platform is no reason to hold Conductor. But do not trust a rebuild of the server yet:

- A restore that fails half way looks finished ([N10](new-gaps.md#n10)), and four services pass their check when they do not work ([N11](new-gaps.md#n11)).
- No drill has proved the rebuild ([N14](new-gaps.md#n14)).
- One line is yours to write: where three passwords live off the laptop ([N13](new-gaps.md#n13)).

## What happens next

1. The TechLead files a bug Card for each serious gap, N1 to N14, before the release. [The list](new-gaps.md#the-bug-cards) holds 12 Cards.
2. You move the first five Cards into Build: N1 with N6, N2, N3, N4 and N5. Only these five hold the release. The other seven can ship later, if you agree.
3. Three more Cards of this release are in Build already:
   - [card 728: Conductor drops a merge of a commit that is no longer the newest of its branch, instead of trying it again, raising a Conductor error and restarting CI](https://git.dendral.net/dendral/conductor/issues/728)
   - [card 729: Conductor calls itself 0.2.1 in its Docs and its MCP server, and CI fails a release tag that differs from the version, instead of 0.1.0 since the first release](https://git.dendral.net/dendral/conductor/issues/729)
   - [card 730: The work budget test of the Progress page counts the same work in each run, instead of failing CI at random with a count over its budget](https://git.dendral.net/dendral/conductor/issues/730)
4. You decide on one promise: the landing page says "live code", but Conductor deploys only itself ([N25](new-gaps.md#n25)).
5. On Friday the TechLead reads what merged after this audit, and adds one line here.

## How sure is this?

- The auditor read conductor at `21572f59`, Dendral-Platform at `55e2781a` and the guides at `8db85c27`, on Wed 2026-12-23.
- The new faults come from the code. Nobody made one happen, because the tests need the CPU of CI. So each bug Card starts with a test that fails.
- The readers opened each merge, but did not read each one line by line. [The list](new-gaps.md#what-nobody-read) names what they left out.
