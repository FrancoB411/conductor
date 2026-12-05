defmodule Conductor.Features.Conductor117Test do
  # Pending stubs of card 117: when an Engineer session ends, Conductor records its exit and its token counts, even
  # after a crash. The Card turns each stub into a Cabbage test first, then builds until it passes (conductor#138). The
  # Card's plan names a shell wrapper; card 227 allows no new shell script, so the wrapper is Elixir (an escript or a
  # `mix` task of the release), or the Owner lists it.
  use Conductor.PendingFeature, file: "conductor-117.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/117
  # Design: guides/architecture/tool-policy.md#5-the-events (line 121), "The session's wrapper sends the exit and the
  # token counts"; guides/architecture/ui-and-operations.md#3-controls-and-token-tracking (line 34), the TokenCounter.
  # Build: a wrapper that the ClaudeCode Adapter starts around the AI Coding Tool in each tmux session
  # (lib/conductor/adapters/engineer/claude_code.ex), the hook route session_end of lib/conductor/inputs/api/hook_route.ex
  # for the Engineer Role, and a Fact of the Card (exit code, token counts, Clock time) that the StateKeeper records;
  # the token counts come from the session's transcript files (the Card's open question: the API reads them).
  # Prove: given a session that the Adapter started in its wrapper (a stand-in tool in the test), when the tool ends
  # with exit code 0, then the StateKeeper holds the end, exit code 0 and the token counts for the Card. Contract test:
  # a recorded transcript gives its input, output and cache-read tokens.
  # Capacity: one record for each session; the store states its bound and remover. Laws: none.
  @tag card: 117
  pending "A session that ends reports its exit and its tokens"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/117
  # Design: guides/architecture/tool-policy.md#5-the-events (line 121): a process that crashes sends no hook, so the
  # exit comes from the wrapper.
  # Build: the wrapper keeps the exit code of the tool, also for a signal, and sends it before it exits with that code.
  # Prove: given the same session, when the stand-in tool stops with a signal, then the StateKeeper holds the end with
  # the code of the signal and the token counts it used.
  # Capacity: as above. Laws: none.
  @tag card: 117
  pending "A session that crashes still reports"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/117
  # Design: guides/architecture/tool-policy.md#3-the-hook (line 80), "The hook waits 2 seconds at most": the wrapper
  # keeps the same limit and tries each address, as the hook does.
  # Build: the wrapper's send has a 2-second limit for each address and writes the unsent report to the log of the
  # session.
  # Prove: given an API that does not answer in 2 seconds (no listener on the port), when the stand-in tool ends, then
  # the wrapper ends in 3 seconds or less and the session log holds the unsent report.
  # Capacity: the session log keeps the bound of its store. Laws: none.
  @tag card: 117
  pending "A wrapper that the API does not answer gives up in time"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/117
  # Design: guides/architecture/security-and-policy.md#3-engineer-isolation-and-tokens (line 49), "An Engineer token
  # names one Card".
  # Build: the session_end route takes the Card from the token only, and the Authorizer refuses a report for another
  # Card.
  # Prove: given the Engineer token of Card A, when a wrapper sends the end of a session for Card B with it, then the
  # API answers 401 or 403 and the StateKeeper holds nothing for Card B.
  # Capacity: none. Laws: none.
  @tag card: 117
  pending "A session reports only for its own Card"
end
