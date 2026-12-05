defmodule Conductor.Core.Facts.SessionEnd do
  @moduledoc """
  A Fact of a Card that the SessionEnd Sensor gives (conductor#117; guides/architecture/tool-policy.md, section 5): the
  end of one session of the Card's Engineer. The wrapper of the session sends it when the AI Coding Tool ends, also
  after a crash, and the StateKeeper records it. The EngineerState Sensor of conductor#121 reads it later.

  - `exit_code`: the exit code of the AI Coding Tool. A tool that a signal stopped gives 128 plus the number of the
    signal, as a shell gives it: 130 for INT, 137 for KILL, 143 for TERM.
  - `started_at`: the start of the session, in Unix seconds, as its wrapper sent it.
  - `ended_at`: the time of the end, in Unix seconds, from the Clock.
  - `tokens`: the tokens of the session, from its transcripts: `input` (the fresh input), `cache_write` (the input
    written to the cache), `output` and `cache_read`. Nil when the transcripts could not be read.
  """

  @type tokens :: %{
          input: non_neg_integer(),
          cache_write: non_neg_integer(),
          output: non_neg_integer(),
          cache_read: non_neg_integer()
        }

  @type t :: %__MODULE__{
          card: String.t(),
          exit_code: 0..255,
          started_at: integer(),
          ended_at: integer(),
          tokens: tokens() | nil
        }

  @enforce_keys [:card, :exit_code, :started_at, :ended_at]
  defstruct [:card, :exit_code, :started_at, :ended_at, :tokens]
end
