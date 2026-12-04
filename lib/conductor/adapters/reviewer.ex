defmodule Conductor.Adapters.Reviewer do
  @moduledoc """
  Runs the code review of a Card's pull request with an AI Coding Tool (conductor#165; guides/architecture/modules.md,
  section 7). The ReviewCode Command calls it once for each commit.

  The prompt belongs to no tool (docs/decisions/0008-prompts-in-one-folder.md), so this module fills
  `priv/prompts/reviewer/code_review.md` with the Card, the commit, the closed checklist, the Card spec and the diff,
  and `priv/prompts/reviewer/ask.md` with the Card and the commit. The tool's module runs one bounded call with them:
  one turn, no tools, and a time limit, so the Reviewer reads only what the prompt holds.

  Each AI Coding Tool is one module that implements this behaviour, and the config names the one in use
  (`config :conductor, :reviewer`): `Conductor.Adapters.Reviewer.ClaudeCode` (`reviewer/claude_code.ex`). The tests
  name the test Reviewer (`test/support/fake_reviewer.ex`).
  """

  alias Conductor.Prompts

  @typedoc "A Card, named as `<repo>#<number>`."
  @type card :: String.t()

  @typedoc "The Reviewer's answer: its text, and the model that wrote it."
  @type answer :: %{text: String.t(), model: String.t()}

  @typedoc "What one review reads: the commit, the Card spec, the checklist as text, and the diff."
  @type inputs :: %{
          required(:commit) => String.t(),
          required(:spec) => String.t(),
          required(:checklist) => String.t(),
          required(:diff) => String.t(),
          optional(atom()) => term()
        }

  @doc """
  Runs one review of the Card's pull request: `prompt` holds everything the Reviewer reads, and `ask` is the one
  message that asks for the review. One turn, no tools, and a time limit.
  """
  @callback review(card(), prompt :: String.t(), ask :: String.t()) ::
              {:ok, answer()} | {:error, term()}

  @doc "Reviews the pull request of `card` with `inputs`: the answer, with the filled prompt that the Reviewer read."
  @spec review(card(), inputs()) ::
          {:ok, %{text: String.t(), model: String.t(), prompt: String.t()}} | {:error, term()}
  def review(card, inputs) do
    prompt =
      Prompts.fill("reviewer/code_review",
        card: card,
        commit: inputs.commit,
        spec: inputs.spec,
        checklist: inputs.checklist,
        diff: inputs.diff
      )

    ask = Prompts.fill("reviewer/ask", card: card, commit: inputs.commit)

    with {:ok, answer} <- reviewer().review(card, prompt, ask),
         do: {:ok, Map.put(answer, :prompt, prompt)}
  end

  defp reviewer, do: Application.fetch_env!(:conductor, :reviewer)
end
