# A Merge Needs a Second CI Run Only for a Shared Code File

**Date:** Sat 2026-12-26

**Status:** accepted. The Owner decided it in chat for
[card 777: Conductor merges a green Card at once and tests master after it, instead of testing the Card a second time when master changed other files](https://git.dendral.net/dendral/conductor/issues/777).

## Context

Each merge to master left the other green branches behind master. Conductor then updated the next branch, and the whole CI
ran again, at least 13 minutes. In the 7 days before the decision Conductor made 90 such updates that git still holds. In
62 of them the branch and the new part of master shared no code file. Only one of those second runs was red, and an
unreliable test caused it.

## Decision

1. **A green, reviewed Card merges at once when it shares no code file with the new part of master.** Otherwise its branch
   gets the update and the second CI run, as before.
2. **No file is special.** `mix.exs`, `config/` or `test/support/` counts like any other code file.
3. **PR QA runs at each push to master.** It finds a break between two merges after the merge.
4. **A red master stops the shortcut.** The TechLead's to-do list names the failed jobs and the Cards that merged since the
   last green master. Conductor reverts nothing.
5. **Deploy takes only a commit of master whose CI passed.** So a break between two merges does not reach the running copy.
6. **`MERGE_WITHOUT_SECOND_CI` names the repos that merge this way.** It is a setting of the environment, because it holds a
   list of repos, and a Setting of the Controls page holds one number.
7. **MergePullRequest compares with master again right before the merge.** Gitea no longer refuses a branch behind master
   in such a repo, so Conductor keeps that rule itself.

Rejected alternatives:

- **A list of files that always need the second CI run**, such as `mix.exs`, `config/` and `test/support/`. Only 4 of the 90
  updates would then merge at once. A shorter list, with no `test/support/`, `config/` and `mix.exs`, gave 33.
- **The second CI run for each Card.** It cost about 1,900 minutes of CI places in that week.
- **A merge with no comparison.** Both real breaks of that week came from changes that shared files.
- **One CI run for several waiting Cards.** It is more code, and it helps only when many Cards wait at once.

## Consequences

- Two changes in different files can still break each other. Master is then red until a fix merges.
- While master is red, and while its newest commit has no CI result yet, each Card gets the second CI run.
- A newer merge cancels the CI run of the older one. So many merges in a row delay the next Deploy until one run ends.
- Gitea must merge a branch behind master: "Block merge if pull request is outdated" is off for master of such a repo. With
  it on, Gitea refuses the merge, and Conductor updates the branch as before.
