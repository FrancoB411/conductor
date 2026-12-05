defmodule Conductor.Features.Conductor226Test do
  # Pending stubs of card 226: a reply to the Owner never holds a session path or a secret pattern, because a hook
  # refuses it before it is sent. The Card turns each stub into a Cabbage test first, then builds until it passes
  # (conductor#138). The Owner approves the new design before Build. No new shell script: the hook is Elixir, or on
  # the Owner's allowed list (card 227).
  use Conductor.PendingFeature, file: "conductor-226.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/226
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 56): the Adapter writes each session's settings and
  # hooks; guides/architecture/modules.md#5-conductorcore-libconductorcore (line 83): the core helpers hold the secret
  # redaction, so the Card writes no second pattern list.
  # Build: one scan function in lib/conductor/core/helpers/, next to the secret redaction, that reads the patterns of
  # card 124's scanner plus the session path; a Stop hook that the Adapter writes into the TechLead and Engineer
  # settings (lib/conductor/adapters/engineer/claude_code/settings.ex) and that calls the scan through the API.
  # Prove: given each secret pattern of card 124 with a sample value, when the scan runs, then it matches and its
  # message holds the pattern name and never the value; a reply with no match is allowed. End-to-end on the
  # workstation (`mix test --only real_claude`): a fake token in a reply is refused.
  # Capacity: none. Laws: none.
  @tag card: 226
  pending "A reply with a secret pattern is refused"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/226
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 56); guides/architecture/security-and-policy.md#3-engineer-isolation-and-tokens
  # (line 39) for what a session must not show.
  # Build: a PostToolUse hook, written by the same Adapter, that runs the same scan on each tool output.
  # Prove: given a tool output that holds /home/dendral-session, when the hook runs, then its answer tells the session
  # not to show that path to the Owner, and names the pattern only.
  # Capacity: none. Laws: none.
  @tag card: 226
  pending "A tool output with a session path is flagged"
end
