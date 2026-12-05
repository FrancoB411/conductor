# A Newer Commit Stops a Deploy Between Its Steps

## Context

The check of Deploy reads master every 60 s, and skipped each newer commit while a Deploy ran
([0028](0028-blue-green-deploy.md)). On a day with many merges, each Deploy built a release that was old before it
went live, and the next merge waited for it. conductor#214 stops the old Deploy and deploys the newest commit, as CI
systems cancel an older run of a branch when a newer commit arrives. A Deploy runs OS commands (`git checkout`, `mix
release`, the migration) that the check cannot stop safely halfway: a killed `git checkout` can leave a lock file in
the worktree, and a killed migration leaves its work half done.

## Decision

1. **The Deploy stops at its next step.** The check keeps the newest master it read. The Deploy job asks it before
   each build step, before it starts the standby, and on each read of the smoke wait. The last read of the smoke wait
   comes before the hand-over. When master moved past the commit of the Deploy, the job stops there. A step that runs
   ends first.
2. **A stopped Deploy is no failure.** The check stops the standby, writes no `deploy-failed`, and decides again at
   once, so the Deploy of the newest commit starts with no wait of 60 s. It writes the build log of the free copy new.
3. **A migration that ran stays.** Each migration only adds ([Changing Code](../../guides/architecture/changing-code.md)),
   so the working copy keeps working on it, and the Deploy of the newer commit runs its own migrations.
4. **A hand-over that started ends.** The check asks the Lock to hand over, and runs until the Lock stops the work.
   A check in that time reads no master and starts no Deploy, because the free copy is now the copy that takes the
   lock. The new copy reads master at its first check, and deploys the newer commit.
5. **Master that moves back stops the Deploy too.** When master moves back to the commit that runs, the Deploy of the
   newer commit stops, and the check is idle. So an older commit never goes live after a newer one.

## Consequences

- The newest merge goes live after one build, not after the build of each merge before it.
- A long step, such as the build of the release, ends before the Deploy stops. A merge during it waits for that step
  only.
- The Deploy files keep their bounds: a stopped Deploy adds no file
  ([the stores of Deploy](../../guides/architecture/capacity.md#the-stores-of-deploy)).
