# The Old Copy Watches the New Copy and Takes the Lock Back (RollBack)

## Context

A new copy that crashed after it took the lock left no copy at work, until a person ran `make start`
([0028](0028-blue-green-deploy.md), "No RollBack yet"). Card 211 asks for RollBack: when the new copy exits within a
watch time after the hand-over, the old copy starts again on its last good commit, takes the lock, and writes the bad
commit to `deploy-failed`. The Card's plan named a start script of the old copy that waits on the lock after the old
copy exits, and starts the old release again. The TechLead decided the watch time: 5 minutes.

## Decision

1. **The old copy does not exit at the hand-over.** It stops its work, lets go of the lock, and watches the new copy
   for `watch_secs` (300 s) on the Poller of its Lock (`Conductor.Runtime.Deploy.Lock`).
2. **A free lock in the watch time is a crash.** After the new copy took the lock (its name and commit are in the lock
   file), or when its server process is gone, the old copy tries to take the lock. When it gets it, it stops what is
   left of the new copy, writes the new commit to `deploy-failed` with the step `after the hand-over`, and starts its
   work again. Its check of master then skips the bad commit, as for any failed Deploy.
3. **The watch time ends the old copy.** It exits as before. A later exit of the new copy starts no RollBack.
4. **The new copy deploys nothing in the watch time.** A Deploy builds in the free folder, which is the folder of the
   old copy that still runs from it, and starts a server on its port. So in a copy that a Deploy started, the Poller of
   the check of master runs first after the watch time. A timer of its own in the check was rejected: the timer scan
   allows no timer in Deploy that is not a poll loop or a wait in an action (guides/architecture/loop-and-state.md,
   section 6).

## Alternatives

- **The old copy exits, and a shell script outside it waits on the lock and starts the old release again** (the
  Card's plan). Rejected: it adds a second start path, in shell, beside the Lock. It needs a boot and a release start
  before the work comes back, and the `deploy-failed` text with the end of the build log would have to be written in
  shell, or by the restarted copy from a new setting. The old copy that still runs is already the process outside the
  new copy that the platform standard asks for: it restarts the work with no boot, in about one take of the lock
  (1 s), with the Lock code that the tests already prove.

## Consequences

- A new copy that crashes in its first 5 minutes costs about 1 s of work, and no person acts. The TechLead sees the
  bad commit on its to-do list, as for any failed Deploy.
- The old copy keeps its memory and its web port for 5 minutes after each Deploy. It does no work in that time.
- A new master commit goes live at most 5 minutes later than before, when it reaches master in the watch time of the
  last Deploy.
- A crash after the watch time still leaves no copy at work, as before this decision.
