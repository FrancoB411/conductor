# A Command Whose Check Fails Tries to Pass It; Conductor Stops a Card Only for a Person's Decision

**Status:** accepted. The Owner decided the rule on Mon 2026-11-30 and approved the design on Wed 2026-12-02, in
[card 49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make](https://git.dendral.net/dendral/conductor/issues/49).
On Fri 2026-12-04 the Owner folded card 197 (MasterCurrent in Build) into card 49. The Engineer of card 49 chose the
order of MasterCurrent and the fingerprint of its fix, against the alternatives below. The Owner checks them at the
pull request review.

## Context

On the night of Mon 2026-11-30 the old harness refused four Card starts. The harness could fix each cause by itself: a
clone behind master, and a branch name that the harness made and its own script then refused. The Owner: "It should
help cards get through instead of being a bureaucrat. ... The commands on failed checks can actually try to pass the
checks."

Conductor had the same flaw. A Command that failed gave an error, and ObanUniqueJob ran it again up to 20 times with
the same error, with no comment and no stop. On Fri 2026-12-04 three Stops of cards 108 and 110 came from a pull
request behind master after another merge. On Sat 2026-12-05 card 222 stood still 3.5 hours: master moved after its
code review, Gitea refused the merge, and a person typed "merge master and push" into its Engineer's session.

## Decision

1. **A Command whose Check fails tries to make the Check pass.** It fixes the failure the best way: by the party that
   the design gives that fix to. The Owner: "tries to fix it ... the best way to do it ... it follows the design
   intent ... if ... the engineer is the best place to do that, you go to the engineer."
2. **Conductor stops a Card only for a decision that a person must make, and says that one decision.** A Check has no
   fix Command (`fix/0` gives nil) only when a person must decide.
3. **A stop cancels the Command's job.** The Command gives `{:cancel, reason}`, and Oban runs it no more. A failure
   that a later try can pass, such as Gitea that does not answer, stays an error that Oban tries again.
4. **The first use is the merge, and the Check MasterCurrent in Build.**
   - A branch behind master: the Command updates it from master and goes on (`UpdateBranch`, and `MergePullRequest`
     on Gitea's refusal).
   - A merge conflict goes to the Engineer: one line in its session with Gitea's reason, once for each newest commit.
   - A Card in no column of the Board, for a Command that needs the Card on the Board: Conductor puts that one Card
     in Draft with one comment, and the Owner's move into Build approves it. Conductor never sweeps the Board for
     Cards with no column. The Owner: "this is only for a card that is somehow active."
5. **MasterCurrent comes after CIGreen in BuildToReview.** The Card placed it after NoConflicts, before CI. After
   CIGreen, a red CI goes to the Engineer first, and an Engineer at work gets no merge commit on its branch between
   its pushes. The alternative, before CI, also updates each branch whose CI runs or failed, and real recorded pull
   requests of cards 66 and 108 were red and behind master at once.
6. **The fix of MasterCurrent is keyed by the newest commit of the pull request.** The Card's Part 2 named the master
   commit. An update gives a new commit, so the branch still gets one update for each master commit it lacks. The
   alternative, the master commit, types a second conflict line for the same commit each time master moves, which
   scenario 3 of the Card forbids.

## Consequences

The refusals that the audit of card 49 found, each marked by who fixes it:

| Refusal | Fix |
| :--- | :--- |
| Check `MovedIntoBuild` | A person decides: the Owner starts the Card. It stays a stop. |
| Check `CIGreen` | Known fix: the Engineer fixes a red CI (TellEngineer, then the Fresh Start). The step back is card 33. |
| `MergePullRequest`: a branch behind master | Known fix: Conductor updates the branch. Built by card 49. |
| `MergePullRequest`: a merge conflict | Known fix: the Engineer merges master and pushes. Built by card 49. |
| `MergePullRequest` and `MoveCard`: a Card in no column | A person decides: the Card goes to Draft for the Owner's move. Built by card 49. |
| `MergePullRequest`: no open pull request | Known fix: the Engineer opens one. The walk stops at PullRequestOpen first. The Command stops: built by card 307. |
| `MergePullRequest` and `UpdateBranch`: the pull request is merged | No fix: the goal is done, so the Command succeeds. Built by card 307. |
| `StartEngineer`: the Authorizer refuses | A person decides: the Owner grants the Role. A later Card. |
| `StartEngineer`: the settings file of the AI Coding Tool, `git clone`, `tmux new-session` | Known fix: Conductor tries again or repairs its folder. A later Card. |
| `MoveCard`: the Board has no column of that name | A person decides: the Owner names the column. A later Card. |
| `ObanUniqueJob`: 20 tries of the same error | A stop cancels its job. Built by card 49. |

- Each merge to master runs CI once more on each open Card whose CI is green (review Part 1, section 4). The Owner
  accepted that cost: the Stops cost more.
- A Card in Review whose branch falls behind master shows in Build until the update passes CI, as a new commit does.
