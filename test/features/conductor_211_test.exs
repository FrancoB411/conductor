defmodule Conductor.Features.Conductor211Test do
  # Pending stubs of card 211: Conductor switches back to the old copy when the new copy crashes after it takes the
  # lock (RollBack). The Card turns each stub into a Cabbage test first, then builds until it passes (conductor#138).
  # The watch time is the Card's open question (5 minutes proposed).
  use Conductor.PendingFeature, file: "conductor-211.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/211
  # Design: guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback (line 65), step 4, and the
  # RollBack of the graph; guides/architecture/security-and-policy.md#4-the-lock (line 53): the kernel frees the lock.
  # Build: lib/conductor/runtime/deploy.ex and runtime/deploy/: after the hand-over, the old copy waits on the Lock for
  # the watch time (Poller.wait_until/2), and when the Lock frees it starts the old release again (bin/conductor) and
  # writes the bad commit to ~/conductor/deploy-failed.
  # Prove: given stand-in copies, as the Deploy tests do, when the new copy exits within the watch time, then a copy
  # holds the lock on the last good commit and deploy-failed names the bad commit; a copy that runs past the watch
  # time and exits later starts no RollBack.
  # Capacity: deploy-failed is one of the seven files of guides/architecture/capacity.md#the-stores-of-deploy. Laws: none.
  @tag card: 211
  pending "The new copy crashes after the hand-over"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/211
  # Design: guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback (line 65): Conductor "does
  # not try that commit again".
  # Build: the same Deploy read of master: a commit in deploy-failed starts no Deploy (the rule exists for a failed
  # build; the test proves it for a crashed copy too).
  # Prove: given a commit in deploy-failed, when the working copy reads master at that commit, then it starts no
  # Deploy and logs the reason once.
  # Capacity: none. Laws: none.
  @tag card: 211
  pending "A bad commit is not tried again"
end
