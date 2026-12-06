defmodule Conductor.Features.Conductor81Test do
  # Pending stubs of card 81: each AI session, when it starts, restarts, is cleared or is compacted, gets its context:
  # how to communicate, the guides, its tools and its task. No design yet: the design pass picks the mechanism. The
  # Card turns each stub into a Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-81.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/81
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 56): the Adapter writes the settings and the hooks of
  # each session, TechLead or Engineer; the SessionStart hook of the AI Coding Tool matches startup, resume, clear and
  # compact.
  # Build: a SessionStart hook in the settings that lib/conductor/adapters/ai_session/claude_code/settings.ex writes, which
  # loads the four parts in order: the communication style guide, the guides, the tool list and the newest dated
  # hand-off of the vault (the start hook of Dendral-Platform picks it by date, not by name sort).
  # Prove: given a vault with dated hand-offs and other files, when the hook runs for the clear matcher, then its
  # output holds the four parts in that order and the hand-off is the newest dated one.
  # Capacity: none. Laws: none.
  @tag card: 81
  pending "The TechLead gets its context after a /clear"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/81
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 56), as above: one hook for the compact and the
  # resume matchers too.
  # Build: the same hook, registered for each matcher of the AI Coding Tool: startup, resume, clear and compact.
  # Prove: given the settings of a session, when the test reads its SessionStart hooks, then the same hook runs for
  # each of the four matchers; end-to-end on the workstation (`mix test --only real_claude`), a compaction loads it.
  # Capacity: none. Laws: none.
  @tag card: 81
  pending "A compacted or restarted session gets the same context"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/81
  # Design: guides/architecture/modules.md#9-conductorprompts-libconductorpromptsex-files-in-privprompts (line 123):
  # one file for each prompt, and the prompts point to AGENTS.md; guides/architecture/card-lifecycle.md#the-fresh-start
  # (line 243): a restart gives the first prompt again.
  # Build: priv/prompts/engineer/first.md names the communication style guide, the design guides, the tool list and the
  # Card, and the Fresh Start sends the same prompt.
  # Prove: given a Card in Build, when Conductor starts or restarts the Engineer (the test Engineer records the prompt),
  # then the prompt holds the four parts.
  # Capacity: none. Laws: none.
  @tag card: 81
  pending "An Engineer starts with its context"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/81
  # Design: guides/architecture/tool-policy.md#1-the-rule (line 23): the tool is an allow rule of the same policy, and
  # no second list exists.
  # Build: the tool list that each session gets is filled from the Authorizer policy (lib/conductor/authorizer/tool_policy.ex),
  # one line for each tool with the job it does, as the use lines of the deny rules say it.
  # Prove: given the tool policy, when any session gets its tool list, then each tool has one line that names its job
  # and the set of tools equals the allow rules of the policy.
  # Capacity: none. Laws: none.
  @tag card: 81
  pending "The tool list comes from one place"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/81
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 56), as above; whether the AI Coding Tool runs a hook
  # when a subagent starts is the Card's audit gap.
  # Build: the subagent's brief, or a hook that the AI Coding Tool runs for a subagent, gives the communication style
  # guide and the tool list, and a check that each path the brief names exists.
  # Prove: given a TechLead that starts a subagent (a recorded brief), when the subagent starts, then its context holds
  # the communication style guide and its tool list, and each path of the brief exists.
  # Capacity: none. Laws: none.
  @tag card: 81
  pending "A subagent gets its context"
end
