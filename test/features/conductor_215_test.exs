defmodule Conductor.Features.Conductor215Test do
  # Pending stubs of card 215: Conductor starts by itself when the workstation boots, so no Card waits for a person to
  # run make start; its second part replaces priv/adapters/shell/rotate-log.sh. The Card turns each stub into a
  # Cabbage test first, then builds until it passes (conductor#138). The hook (a systemd user unit or wsl.conf) is the
  # Card's open question.
  use Conductor.PendingFeature, file: "conductor-215.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/215
  # Design: guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback (line 70), step 5, "The
  # start command starts no second copy"; ROADMAP.md lists the start at boot under "Not placed yet".
  # Build: the boot hook as a file in the repo (a systemd user unit with loginctl enable-linger, or the [boot] command
  # of /etc/wsl.conf) that calls make start from the run copy, with one hand step for the Owner to install it; the
  # app's own log through OTP's logger_std_h file handler with max_no_bytes and max_no_files, so rotate-log.sh goes.
  # Prove: a unit test reads the unit file: it calls make start from the run copy and names no secret; the smoke test
  # is the Owner's reboot, and the TechLead records the result on the Card. The shell allowed list of card 227 holds
  # no rotate-log.sh, and the log bound test still passes.
  # Capacity: the log keeps the bound of guides/architecture/capacity.md#the-stores-of-deploy; the journal of the unit
  # gets a size limit. Laws: none.
  @tag card: 215
  pending "The machine restarts"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/215
  # Design: guides/architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback (line 70), step 5.
  # Build: nothing new: make start names the copy that holds the Lock and starts nothing; the test proves it after a
  # boot start.
  # Prove: given a copy that holds the Lock (a stand-in copy, as the Deploy tests do), when make start runs, then it
  # names the running copy and starts no second copy.
  # Capacity: none. Laws: none.
  @tag card: 215
  pending "A person runs make start after the boot start"
end
